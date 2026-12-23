#!/usr/bin/env bash
#
# Dev-Control Shared Library: Restore — list and restore from backup bundles and tags created by previous fix-history runs.
#
# Required from the caller:
#   - print.sh / colours.sh sourced (print_info/print_success/print_warning/
#     print_error/print_header)
#   - check_git_repo function
#   - Globals: DRY_RUN
#   - File descriptor 3 (interactive prompts)
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

# Dual-mode bootstrap. When executed directly (rather than sourced), enable strict mode and pull in the shared colour/print libs so the module's functions can be exercised standalone. When sourced by a master, skip this block — the parent owns those globals.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    set -euo pipefail
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
    DEV_CONTROL_DIR="$(dirname "$SCRIPT_DIR")"
    export DEV_CONTROL_DIR
    # shellcheck source=../colours.sh
    source "$SCRIPT_DIR/lib/colours.sh"
    # shellcheck source=../print.sh
    source "$SCRIPT_DIR/lib/print.sh"
    # shellcheck source=./worktree.sh
    source "$SCRIPT_DIR/lib/git/worktree.sh"
fi

# ============================================================================
# RESTORE — list/restore backup bundles, tags and tmp branches
# ============================================================================

resolve_backup_restore_ref() {
    local candidate="$1"
    RESTORE_RESOLVED_REF=""
    RESTORE_RESOLVED_KIND=""
    RESTORE_RESOLVED_TARGET=""

    [[ -n "$candidate" ]] || return 1

    if git remote get-url origin >/dev/null 2>&1; then
        git fetch --prune --tags origin >/dev/null 2>&1 || true
    fi

    local normalized="${candidate#origin/}"
    normalized="${normalized#refs/tags/}"
    normalized="${normalized#refs/heads/}"

    if git rev-parse --verify --quiet "${normalized}^{commit}" >/dev/null 2>&1; then
        RESTORE_RESOLVED_REF="$normalized"
        RESTORE_RESOLVED_KIND="tag-or-ref"
    else
        local tag_pattern
        local -a matching_tags=()
        if [[ "$normalized" == backup/* ]]; then
            mapfile -t matching_tags < <(git tag -l "$normalized" --sort=-creatordate)
        elif [[ "$normalized" =~ ^[0-9]{8}T[0-9]{6}Z$ ]]; then
            mapfile -t matching_tags < <(git tag -l "backup/*-${normalized}" --sort=-creatordate)
        else
            mapfile -t matching_tags < <(git tag -l "backup/*${normalized}" --sort=-creatordate)
        fi

        if [[ ${#matching_tags[@]} -gt 0 ]]; then
            RESTORE_RESOLVED_REF="${matching_tags[0]}"
            RESTORE_RESOLVED_KIND="tag"
        fi
    fi

    if [[ -z "$RESTORE_RESOLVED_REF" && "$normalized" != backup/* ]] \
        && git remote get-url origin >/dev/null 2>&1; then
        local remote_tag output
        output=$(git ls-remote --tags origin "refs/tags/backup/*${normalized}" "refs/tags/$normalized" 2>/dev/null || true)
        remote_tag=$(printf '%s\n' "$output" | awk '!/\^{}$/ && $2 != "" {sub(/^refs\/tags\//,"",$2); print $2; exit}')
        if [[ -n "$remote_tag" ]]; then
            git fetch origin "refs/tags/$remote_tag:refs/tags/$remote_tag" >/dev/null 2>&1 || true
            if git rev-parse --verify --quiet "refs/tags/$remote_tag^{commit}" >/dev/null 2>&1; then
                RESTORE_RESOLVED_REF="refs/tags/$remote_tag"
                RESTORE_RESOLVED_KIND="remote-tag"
            fi
        fi
    fi

    if [[ -z "$RESTORE_RESOLVED_REF" ]] \
        && git remote get-url origin >/dev/null 2>&1; then
        local remote_branch output
        output=$(git ls-remote --heads origin "refs/heads/$normalized" 2>/dev/null || true)
        remote_branch=$(printf '%s\n' "$output" | awk 'NR == 1 && $2 != "" {print $2; exit}')
        if [[ -n "$remote_branch" ]]; then
            git fetch origin "$remote_branch:$remote_branch" >/dev/null 2>&1 || true
            RESTORE_RESOLVED_REF="$remote_branch"
            RESTORE_RESOLVED_KIND="remote-branch"
        fi
    fi

    if [[ -z "$RESTORE_RESOLVED_REF" ]]; then
        return 1
    fi

    local ref_name="$RESTORE_RESOLVED_REF"
    ref_name="${ref_name#refs/tags/}"
    ref_name="${ref_name#refs/heads/}"
    ref_name="${ref_name#backup/}"

    if [[ -n "${RESTORE_TARGET:-}" ]]; then
        RESTORE_RESOLVED_TARGET="$RESTORE_TARGET"
    elif [[ "$RESTORE_RESOLVED_KIND" == "remote-branch" ]]; then
        RESTORE_RESOLVED_TARGET="$normalized"
    elif [[ "$ref_name" =~ ^(.+)-pre-(sign|restore)-[0-9]{8}T[0-9]{6}Z$ ]]; then
        RESTORE_RESOLVED_TARGET="${BASH_REMATCH[1]}"
    elif [[ "$ref_name" =~ ^(.+)-pre-sign-[0-9]{8}T[0-9]{6}Z$ ]]; then
        RESTORE_RESOLVED_TARGET="${BASH_REMATCH[1]}"
    fi

    return 0
}

# List available backup bundles, harness bundles and backup tags and tmp branches
list_restore_candidates() {
    echo "Available backup bundles (in /tmp):"
    ls -1 /tmp/git-fix-history-backup-* 2>/dev/null || true
    ls -1 /tmp/harness-backup-* 2>/dev/null || true
    echo ""
    echo "Available backup tags (backup/*):"
    git tag -l 'backup/*' || true
    echo ""
    echo "Remote tmp branches (origin/tmp/*):"
    git ls-remote --heads origin 'tmp/*' 2>/dev/null | awk '{print $2}' | sed 's#refs/heads/##' || true
}

# Create a restore branch from a bundle or remote branch/tag
restore_candidate() {
    local candidate="$1"

    if [[ -f "$candidate" ]]; then
        echo "Bundle selected: $candidate"
        git bundle list-heads "$candidate" || true
        # Defer to interactive chooser for exact ref selection
        list_backups_and_restore
        return 0
    fi

    if resolve_backup_restore_ref "$candidate"; then
        TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
        local_name="${RESTORE_RESOLVED_REF#refs/tags/}"
        local_name="${local_name#refs/heads/}"
        local_name="${local_name#backup/}"
        local_name="${local_name//\//-}"
        local_restore="restore/${local_name}-${TIMESTAMP}"
        git branch -f "$local_restore" "$RESTORE_RESOLVED_REF" || {
            print_error "Could not create restore branch from $RESTORE_RESOLVED_REF"
            return 1
        }
        git push -u origin "$local_restore" >/dev/null 2>&1 || print_warning "Failed to push restore branch"
        print_success "Created restore branch: $local_restore"
        return 0
    fi

    if git rev-parse --verify --quiet "$candidate" >/dev/null 2>&1; then
        TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
        local_restore="restore/${candidate}-${TIMESTAMP}"
        git branch -f "$local_restore" "$candidate"
        git push -u origin "$local_restore" || print_warning "Failed to push restore branch to origin"
        print_success "Created restore branch: $local_restore"
        return 0
    fi

    if git ls-remote --heads origin "refs/heads/${candidate}" >/dev/null 2>&1; then
        TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
        local_restore="restore/${candidate//\//_}-${TIMESTAMP}"
        git fetch origin "refs/heads/${candidate}:refs/heads/${local_restore}" || {
            print_error "Failed to fetch origin/${candidate}"
            return 1
        }
        git push -u origin "$local_restore" || print_warning "Failed to push restore branch to origin"
        print_success "Created restore branch: $local_restore"
        return 0
    fi

    print_error "Candidate not recognised or missing: $candidate"
    return 1
}

# Interactively list available backup bundles and tags and restore a selected ref
list_backups_and_restore() {
    print_header
    check_git_repo

    echo "Available backup bundles (local /tmp):"
    local bundles
    IFS=$'\n' read -d '' -r -a bundles < <(ls -1 /tmp/git-fix-history-backup-*.bundle /tmp/harness-backup-*.bundle 2>/dev/null || true)

    echo "Available backup tags (git):"
    local tags
    IFS=$'\n' read -d '' -r -a tags < <(git tag -l "backup/*" 2>/dev/null || true)

    local idx=0
    declare -a choices

    echo ""
    echo "Choose a backup to inspect/restore:"

    for b in "${bundles[@]}"; do
        idx=$((idx + 1))
        choices[$idx]="bundle:$b"
        echo "  $idx) bundle: $(basename "$b")"
    done

    for t in "${tags[@]}"; do
        idx=$((idx + 1))
        choices[$idx]="tag:$t"
        echo "  $idx) tag: $t"
    done

    if [[ ${#choices[@]} -eq 0 ]]; then
        print_error "No backup bundles or tags found."
        return 1
    fi

    echo ""
    read -u 3 -rp "Select number to restore (or 'q' to cancel): " sel
    if [[ "$sel" == "q" ]]; then
        print_info "Cancelled"
        return 0
    fi

    if ! [[ "$sel" =~ ^[0-9]+$ ]] || [[ -z "${choices[$sel]}" ]]; then
        print_error "Invalid selection"
        return 1
    fi

    IFS=':' read -r typ val <<<"${choices[$sel]}"

    TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)

    if [[ "$typ" == "bundle" ]]; then
        local bundle_file="$val"
        echo "Bundle selected: $bundle_file"
        echo "Contents:"
        git bundle list-heads "$bundle_file" || true

        read -u 3 -rp "Enter the ref to restore (e.g. refs/heads/devcontainer/minimal) or 'q' to cancel: " ref_choice
        if [[ "$ref_choice" == "q" ]]; then
            print_info "Cancelled"
            return 0
        fi

        local restore_branch="restore/$(echo "$ref_choice" | sed 's|refs/heads/||; s|/|_|g')-${TIMESTAMP}"
        print_info "Creating local restore branch: $restore_branch from bundle ref: $ref_choice"
        if [[ "$DRY_RUN" == "true" ]]; then
            print_info "DRY-RUN: would run: git fetch \"$bundle_file\" \"$ref_choice\":refs/heads/$restore_branch"
            print_info "DRY-RUN: would run: git push -u origin \"$restore_branch\""
        else
            git fetch "$bundle_file" "$ref_choice":"refs/heads/$restore_branch" || {
                print_error "Failed to fetch ref from bundle"
                return 1
            }
            git push -u origin "$restore_branch" || print_warning "Failed to push restore branch to origin; branch is local"
        fi

        read -u 3 -rp "Reset a target branch to this restore? (Enter branch name or leave empty to skip): " target_branch
        if [[ -n "$target_branch" ]]; then
            read -u 3 -rp "Confirm: reset branch '$target_branch' to '$restore_branch' and force-push? [y/N]: " confirm
            if [[ "$confirm" =~ ^[Yy] ]]; then
                TAG=backup/${target_branch}-pre-restore-${TIMESTAMP}
                if [[ "$DRY_RUN" == "true" ]]; then
                    print_info "DRY-RUN: would run: git tag -f \"$TAG\" refs/heads/$target_branch"
                    print_info "DRY-RUN: would run: git push origin \"refs/tags/$TAG\""
                    print_info "DRY-RUN: would run: git checkout \"$target_branch\" || git checkout -b \"$target_branch\""
                    print_info "DRY-RUN: would run: git reset --hard \"$restore_branch\""
                    print_info "DRY-RUN: would run: git push --force-with-lease origin \"$target_branch\""
                    print_success "DRY-RUN: Branch $target_branch would be reset to $restore_branch"
                else
                    git tag -f "$TAG" refs/heads/"$target_branch" 2>/dev/null || true
                    git push origin "refs/tags/$TAG" || true
                    git checkout "$target_branch" || git checkout -b "$target_branch"
                    git_reset_hard_preserving_submodules "$restore_branch"
                    if git push --force-with-lease origin "$target_branch"; then
                        if declare -F mark_fix_history_push_succeeded >/dev/null 2>&1; then
                            mark_fix_history_push_succeeded "$target_branch" "$TAG"
                        fi
                    fi
                    print_success "Branch $target_branch reset to $restore_branch and pushed"
                fi
            else
                print_info "Skipped resetting target branch"
            fi
        fi

        print_success "Restore branch created: $restore_branch"
        return 0
    else
        # tag restore
        local tag_name="$val"
        echo "Tag selected: $tag_name"
        local restore_branch="restore/${tag_name}-${TIMESTAMP}"
        if [[ "$DRY_RUN" == "true" ]]; then
            print_info "DRY-RUN: would run: git branch -f \"$restore_branch\" \"$tag_name\""
            print_info "DRY-RUN: would run: git push -u origin \"$restore_branch\""
        else
            git branch -f "$restore_branch" "$tag_name"
            git push -u origin "$restore_branch" || print_warning "Failed to push restore branch to origin"
        fi

        read -u 3 -rp "Reset a target branch to this tag? (Enter branch name or leave empty to skip): " target_branch
        if [[ -n "$target_branch" ]]; then
            read -u 3 -rp "Confirm: reset branch '$target_branch' to tag '$tag_name' and force-push? [y/N]: " confirm
            if [[ "$confirm" =~ ^[Yy] ]]; then
                TAG=backup/${target_branch}-pre-restore-${TIMESTAMP}
                if [[ "$DRY_RUN" == "true" ]]; then
                    print_info "DRY-RUN: would run: git tag -f \"$TAG\" refs/heads/$target_branch"
                    print_info "DRY-RUN: would run: git push origin \"refs/tags/$TAG\""
                    print_info "DRY-RUN: would run: git checkout \"$target_branch\" || git checkout -b \"$target_branch\""
                    print_info "DRY-RUN: would run: git reset --hard \"$tag_name\""
                    print_info "DRY-RUN: would run: git push --force-with-lease origin \"$target_branch\""
                    print_success "DRY-RUN: Branch $target_branch would be reset to $tag_name"
                else
                    git tag -f "$TAG" refs/heads/"$target_branch" 2>/dev/null || true
                    git push origin "refs/tags/$TAG" || true
                    git checkout "$target_branch" || git checkout -b "$target_branch"
                    git_reset_hard_preserving_submodules "$tag_name"
                    if git push --force-with-lease origin "$target_branch"; then
                        if declare -F mark_fix_history_push_succeeded >/dev/null 2>&1; then
                            mark_fix_history_push_succeeded "$target_branch" "$TAG"
                        fi
                    fi
                    print_success "Branch $target_branch reset to $tag_name and pushed"
                fi
            else
                print_info "Skipped resetting target branch"
            fi
        fi
        print_success "Restore branch created from tag: $restore_branch"
        return 0
    fi
}
