#!/usr/bin/env bash
#
# Dev-Control Shared Library: Displace — remove a file from every commit in the range.
#
# Pattern matching:
#   basename  — matches any tracked path whose last component equals PATTERN.
#   exact path — strip the leading ./ and match the exact repo-relative path.
#
# The rebase-exec hook (`displace.sh --pass`) is invoked as a subprocess by
# `git rebase --exec`, so this file is both sourced (library) and directly
# executable (--pass entrypoint). The same dual-mode bootstrap used by replace.sh.
#
# Required globals when sourced (provided by fix-history.sh):
#   RANGE, DRY_RUN, SIGN_MODE, ASSUME_YES, NO_CLEANUP, AUTO_RESOLVE,
#   DISPLACE_PATTERN, DISPLACE_EXACT
#   plus print.sh / colours.sh, check_git_repo, confirm_changes,
#   backup_repo, prompt_and_push_branch, cleanup_tmp_and_backup_refs
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

DISPLACE_MODULE_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    set -euo pipefail
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
    DEV_CONTROL_DIR="$(dirname "$SCRIPT_DIR")"
    export DEV_CONTROL_DIR
    # shellcheck source=../colours.sh
    source "$SCRIPT_DIR/lib/colours.sh"
    # shellcheck source=../print.sh
    source "$SCRIPT_DIR/lib/print.sh"
fi

# ============================================================================
# MATCHING PRIMITIVE
# ============================================================================

# List every tracked file in the working tree matching the pattern.
# Reads DP_PATTERN / DP_EXACT from the environment (set by the orchestrator
# before the rebase so the exec hook subprocess picks them up).
_displace_matching_tracked() {
    local pattern="${DP_PATTERN:-}" exact="${DP_EXACT:-false}"
    [[ -z "$pattern" ]] && return
    if [[ "$exact" == "true" ]]; then
        git ls-files -- "$pattern" 2>/dev/null
    else
        git ls-files 2>/dev/null | grep -E "(^|/)${pattern}$" || true
    fi
}

# ============================================================================
# PER-COMMIT PASS (rebase --exec hook; runs as a subprocess)
# ============================================================================

displace_pass_cli() {
    local -a matched=()
    mapfile -t matched < <(_displace_matching_tracked)
    [[ ${#matched[@]} -eq 0 ]] && return 0

    local an ae ad
    an=$(git show -s --format=%an HEAD)
    ae=$(git show -s --format=%ae HEAD)
    ad=$(git show -s --format=%aI HEAD)

    for f in "${matched[@]}"; do
        git rm --cached -f -- "$f" >/dev/null 2>&1 || true
        rm -f -- "$f" 2>/dev/null || true
    done

    local -a commit_args=(--amend --no-edit --no-verify --allow-empty)
    [[ "${RH_SIGN:-false}" == "true" ]] && commit_args+=(-S)

    if ! GIT_AUTHOR_NAME="$an" GIT_AUTHOR_EMAIL="$ae" GIT_AUTHOR_DATE="$ad" \
        git commit "${commit_args[@]}" >/dev/null 2>&1; then
        echo "::displace-pass-error:: amend failed at $(git rev-parse --short HEAD 2>/dev/null)" >&2
        return 1
    fi

    if [[ -n "${RH_LEDGER:-}" ]]; then
        local new_head
        new_head=$(git rev-parse HEAD)
        for f in "${matched[@]}"; do
            printf '%s\t%s\n' "$new_head" "$f" >>"$RH_LEDGER"
        done
    fi
}

# ============================================================================
# PRELIMINARY SCAN
# ============================================================================

displace_scan_occurrences() {
    local pattern="${DISPLACE_PATTERN:-}" exact="${DISPLACE_EXACT:-false}"
    DISPLACE_SCAN_COMMITS=0
    DISPLACE_SCAN_FILES=0
    local -A seen_file=()

    while IFS= read -r commit; do
        [[ -z "$commit" ]] && continue
        local matches
        if [[ "$exact" == "true" ]]; then
            matches=$(git ls-tree --name-only -r "$commit" -- "$pattern" 2>/dev/null || true)
        else
            matches=$(git ls-tree --name-only -r "$commit" 2>/dev/null | grep -E "(^|/)${pattern}$" || true)
        fi
        [[ -z "$matches" ]] && continue
        DISPLACE_SCAN_COMMITS=$((DISPLACE_SCAN_COMMITS + 1))
        echo -e "  ${CYAN}${commit:0:9}${NC} ${YELLOW}$(git show -s --format=%s "$commit")${NC}"
        while IFS= read -r fpath; do
            echo -e "      • $fpath"
            if [[ -z "${seen_file[$fpath]:-}" ]]; then
                seen_file[$fpath]=1
                DISPLACE_SCAN_FILES=$((DISPLACE_SCAN_FILES + 1))
            fi
        done <<<"$matches"
    done < <(
        if [[ "${DISPLACE_ROOT:-false}" == "true" ]]; then
            git rev-list --reverse HEAD
        else
            git rev-list --reverse "${DISPLACE_BASE}..HEAD"
        fi
    )
}

# ============================================================================
# CONFLICT LOOP
# ============================================================================

# After a conflict: remove displaced files; accept incoming (theirs) for all
# others; then continue. Loops until the rebase finishes or is unrecoverable.
displace_drive_rebase() {
    local git_dir
    git_dir=$(git rev-parse --git-dir)
    local attempts=0 max_attempts commit_count

    if [[ "${DISPLACE_ROOT:-false}" == "true" ]]; then
        commit_count=$(git rev-list --count HEAD 2>/dev/null || echo 50)
    else
        commit_count=$(git rev-list --count "${DISPLACE_BASE}..HEAD" 2>/dev/null || echo 50)
    fi
    max_attempts=$((commit_count * 3 + 20))

    while [[ -d "$git_dir/rebase-merge" || -d "$git_dir/rebase-apply" ]]; do
        attempts=$((attempts + 1))
        ((attempts > max_attempts)) && {
            print_error "Too many conflict-resolution rounds; rebase left in progress"
            return 1
        }

        local conflicts
        conflicts=$(git diff --name-only --diff-filter=U 2>/dev/null || true)
        if [[ -n "$conflicts" ]]; then
            local pattern="${DISPLACE_PATTERN:-}" exact="${DISPLACE_EXACT:-false}"
            print_info "Conflict at $(git rev-parse --short REBASE_HEAD 2>/dev/null || echo '?') – removing displaced file(s)"
            while IFS= read -r file; do
                [[ -z "$file" ]] && continue
                local is_target=false
                if [[ "$exact" == "true" && "$file" == "$pattern" ]]; then
                    is_target=true
                elif [[ "$exact" != "true" ]] && echo "$file" | grep -qE "(^|/)${pattern}$"; then
                    is_target=true
                fi
                if [[ "$is_target" == "true" ]]; then
                    git rm --cached -f -- "$file" 2>/dev/null || true
                    rm -f -- "$file" 2>/dev/null || true
                else
                    git checkout --theirs -- "$file" 2>/dev/null && git add -- "$file" || true
                fi
            done <<<"$conflicts"
        fi

        if ! GIT_EDITOR=true GIT_SEQUENCE_EDITOR=true git rebase --continue >/dev/null 2>&1; then
            if [[ -z "$(git diff --name-only --diff-filter=U 2>/dev/null || true)" ]] \
                && { [[ -d "$git_dir/rebase-merge" ]] || [[ -d "$git_dir/rebase-apply" ]]; }; then
                print_error "Rebase could not continue and no conflicts remain"
                return 1
            fi
        fi
    done
    return 0
}

# ============================================================================
# ORCHESTRATOR
# ============================================================================

displace_history_mode() {
    print_header "Displace: remove file from repository history"
    check_git_repo

    if [[ -z "${DISPLACE_PATTERN:-}" ]]; then
        print_error "--displace requires a file pattern"
        exit 1
    fi

    local git_dir
    git_dir=$(git rev-parse --git-dir)
    if [[ -d "$git_dir/rebase-merge" || -d "$git_dir/rebase-apply" ]]; then
        print_error "A rebase is already in progress; resolve or abort it first"
        echo -e "  ${CYAN}git rebase --continue${NC}   or   ${CYAN}git rebase --abort${NC}"
        exit 1
    fi

    local root_commit
    root_commit=$(git rev-list --max-parents=0 HEAD | head -1)
    DISPLACE_BASE=$(git rev-parse --verify --quiet "${RANGE%%..*}^{commit}" 2>/dev/null || echo "")
    DISPLACE_ROOT=false
    if [[ -z "$DISPLACE_BASE" || "$DISPLACE_BASE" == "$root_commit" ]]; then
        DISPLACE_ROOT=true
    fi

    local match_label="basename"
    [[ "${DISPLACE_EXACT:-false}" == "true" ]] && match_label="exact path"

    echo ""
    echo -e "${BOLD}File${NC}  (${match_label}): ${CYAN}${DISPLACE_PATTERN}${NC}"
    if [[ "$DISPLACE_ROOT" == "true" ]]; then
        echo -e "${BOLD}Range${NC}            : entire history (including root)"
    else
        echo -e "${BOLD}Range${NC}            : ${DISPLACE_BASE:0:9}..HEAD"
    fi
    [[ "$SIGN_MODE" == "true" ]] && echo -e "${BOLD}Signing${NC}          : rewritten commits are re-signed"
    echo ""

    echo -e "${BOLD}Preliminary occurrences:${NC}"
    displace_scan_occurrences
    echo ""
    if [[ "${DISPLACE_SCAN_COMMITS:-0}" -eq 0 ]]; then
        print_info "File not found in the selected range – nothing to do"
        exit 0
    fi
    print_info "Found in ${CYAN}${DISPLACE_SCAN_COMMITS}${NC} commit(s), ${CYAN}${DISPLACE_SCAN_FILES}${NC} unique path(s)"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo ""
        print_info "${YELLOW}${BOLD}DRY RUN${NC} – no commits will be rewritten"
        echo -e "  Re-run without ${CYAN}--dry-run${NC} to remove the file in one rebase pass"
        exit 0
    fi

    if [[ "${HARNESS_MODE:-false}" == "true" ]]; then
        print_info "Harness mode: auto-confirming displace"
    elif ! confirm_changes; then
        print_info "Cancelled – no commits modified"
        exit 0
    fi

    if ! backup_repo; then
        print_error "Cannot continue without a verified backup"
        return 1
    fi

    local ledger
    ledger=$(mktemp)
    export DP_PATTERN="$DISPLACE_PATTERN"
    export DP_EXACT="${DISPLACE_EXACT:-false}"
    export RH_SIGN="false"
    [[ "$SIGN_MODE" == "true" ]] && export RH_SIGN="true"
    export RH_LEDGER="$ledger"

    print_info "Rewriting history in a single rebase pass..."
    local -a rebase_cmd=(git -c core.editor=true rebase --rebase-merges
        --exec "bash \"$DISPLACE_MODULE_PATH\" --pass")
    if [[ "$DISPLACE_ROOT" == "true" ]]; then
        rebase_cmd+=(--root)
    else
        rebase_cmd+=("$DISPLACE_BASE")
    fi

    local rebase_ok=true
    if ! GIT_SEQUENCE_EDITOR=true GIT_EDITOR=true "${rebase_cmd[@]}" >/dev/null 2>&1; then
        rebase_ok=false
    fi

    if [[ "$rebase_ok" != "true" ]]; then
        if ! displace_drive_rebase; then
            print_error "Displacement rebase stopped and could not auto-resolve"
            echo -e "  Inspect with ${CYAN}git status${NC}; recover with ${CYAN}git rebase --abort${NC} then restore the backup"
            rm -f "$ledger"
            unset DP_PATTERN DP_EXACT RH_SIGN RH_LEDGER
            return 1
        fi
    fi

    local amended_commits amended_files
    amended_commits=$(cut -f1 "$ledger" 2>/dev/null | sort -u | grep -c . || true)
    amended_files=$(cut -f2 "$ledger" 2>/dev/null | sort -u | grep -c . || true)
    rm -f "$ledger"
    unset DP_PATTERN DP_EXACT RH_SIGN RH_LEDGER

    print_success "Displaced ${CYAN}${amended_commits}${NC} commit(s), ${CYAN}${amended_files}${NC} unique path(s) in one pass"
    echo ""
    echo -e "${BOLD}Resulting history:${NC}"
    git --no-pager log --format="%h %aI %s" -n 10 2>/dev/null || git --no-pager log --oneline -10
    echo ""

    if [[ "${REPLACE_NO_PUSH:-false}" == "true" ]]; then
        print_info "REPLACE_NO_PUSH set – leaving the push to the caller"
    else
        prompt_and_push_branch || print_warning "Automatic push failed or was cancelled"
    fi

    if [[ "${NO_CLEANUP:-false}" != "true" ]]; then
        echo ""
        cleanup_tmp_and_backup_refs 2>/dev/null || true
    fi
}

# ============================================================================
# DIRECT-EXECUTION ENTRYPOINT (rebase exec hook)
# ============================================================================

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-}" in
        --pass) displace_pass_cli ;;
        *)
            echo "Usage: displace.sh --pass   (invoked by git rebase --exec)" >&2; exit 2
            ;;
    esac
fi
