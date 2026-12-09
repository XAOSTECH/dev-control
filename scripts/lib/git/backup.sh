#!/usr/bin/env bash
#
# Dev-Control Shared Library: Git Backup Utilities
# Functions for creating and managing git backup bundles
#
# Usage:
#   source "${SCRIPT_DIR}/lib/git/backup.sh"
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
fi

# Ensure print functions are available (source print.sh before this)
# shellcheck disable=SC2034

check_backup_reachable_integrity() {
    if ! git cat-file -e 'HEAD^{commit}' >/dev/null 2>&1; then
        echo "HEAD commit is missing or unreadable" >&2
        return 1
    fi

    local ancestry_output
    if ! ancestry_output=$(git rev-list --parents HEAD 2>&1); then
        printf 'HEAD ancestry traversal failed\n%s\n' "$ancestry_output" >&2
        return 1
    fi

    local graph_output
    if ! graph_output=$(git log --graph --decorate --oneline -20 HEAD 2>&1); then
        printf 'HEAD graph traversal failed\n%s\n' "$graph_output" >&2
        return 1
    fi

    local ref_output
    if ! ref_output=$(git for-each-ref --sort=-committerdate --format='%(refname)' 2>&1); then
        printf 'ref enumeration failed\n%s\n' "$ref_output" >&2
        return 1
    fi

    local reachable_output
    if ! reachable_output=$(git rev-list --objects --missing=print HEAD 2>&1); then
        printf '%s\n' "$reachable_output" >&2
        return 1
    fi
    if grep -q '^?' <<<"$reachable_output"; then
        printf '%s\n' "$reachable_output" | grep '^?' | sed 's/^?/missing reachable object: /' >&2
        return 1
    fi

    if ! git read-tree --dry-run HEAD >/dev/null 2>&1; then
        echo "HEAD tree is missing or unreadable" >&2
        return 1
    fi
    return 0
}

check_backup_broken_refs() {
    local git_dir git_common
    git_dir=$(git rev-parse --absolute-git-dir 2>/dev/null || git rev-parse --git-dir 2>/dev/null)
    git_common=$(git rev-parse --git-common-dir 2>/dev/null || echo "$git_dir")
    if [[ "$git_common" != /* ]]; then
        git_common="$(git rev-parse --show-toplevel 2>/dev/null)/$git_common"
    fi

    local ref_file sha relative_ref
    if [[ -d "$git_common/refs" ]]; then
        while IFS= read -r ref_file; do
            [[ -f "$ref_file" ]] || continue
            sha=$(sed -n '1p' "$ref_file" 2>/dev/null)
            if [[ "$sha" =~ ^[0-9a-fA-F]{40}$ ]] && ! git cat-file -e "$sha^{object}" >/dev/null 2>&1; then
                relative_ref="${ref_file#"$git_common"/}"
                printf 'broken ref: %s -> %s\n' "$relative_ref" "$sha"
            fi
        done < <(find "$git_common/refs" -type f -print 2>/dev/null)
    fi

    if [[ -f "$git_common/packed-refs" ]]; then
        local packed_sha packed_ref
        while IFS=' ' read -r packed_sha packed_ref; do
            [[ "$packed_sha" =~ ^[0-9a-fA-F]{40}$ ]] || continue
            [[ -n "$packed_ref" ]] || continue
            if ! git cat-file -e "$packed_sha^{object}" >/dev/null 2>&1; then
                printf 'broken packed ref: %s -> %s\n' "$packed_ref" "$packed_sha"
            fi
        done < <(sed '/^#/d;/^\^/d;/^[[:space:]]*$/d' "$git_common/packed-refs")
    fi
}

check_backup_object_integrity() {
    local integrity_output broken_refs
    broken_refs=$(check_backup_broken_refs 2>&1 || true)
    integrity_output=$(check_backup_reachable_integrity 2>&1 || true)
    if [[ -n "$broken_refs" ]]; then
        integrity_output="broken refs detected"$'\n'"$broken_refs"$'\n'"$integrity_output"
    fi

    if [[ -n "$integrity_output" ]]; then
        print_error "Repository object integrity check failed; refusing to create a backup or rewrite history" >&2
        printf '%s\n' "$integrity_output" | sed -n '1,8p' >&2

        if [[ "${DRY_RUN:-false}" == "true" ]]; then
            print_error "Dry-run mode will not repair the repository object database" >&2
            return 1
        fi

        if [[ "${ASSUME_YES:-false}" != "true" && "${FORCE_REPAIR:-false}" != "true" ]]; then
            local repair_confirm=""
            if [[ -t 3 ]] 2>/dev/null; then
                read -r -t 30 -u 3 -p "Quarantine corrupt git objects and re-fetch from origin? [y/N]: " repair_confirm 2>/dev/null || repair_confirm=""
            elif [[ -t 0 ]]; then
                read -r -t 30 -p "Quarantine corrupt git objects and re-fetch from origin? [y/N]: " repair_confirm || repair_confirm=""
            else
                print_error "No interactive terminal available; re-run with -y or --force-repair to approve object repair" >&2
                return 1
            fi
            if [[ ! "$repair_confirm" =~ ^[Yy] ]]; then
                print_error "Repository object repair cancelled" >&2
                print_error "Repair or restore the repository object database, then retry" >&2
                return 1
            fi
        else
            print_warning "Auto-confirm/force mode approved repository object repair" >&2
        fi

        print_info "Starting repository object repair" >&2
        if ! repair_git_object_database; then
            print_error "Repository object repair failed; refusing to continue" >&2
            return 1
        fi

        integrity_output=$(check_backup_reachable_integrity 2>&1 || true)
        if [[ -n "$integrity_output" ]]; then
            print_error "Repository still fails reachable-object checks after object repair" >&2
            printf '%s\n' "$integrity_output" | sed -n '1,20p' >&2
            return 1
        fi
        print_success "Repository object integrity restored" >&2
    fi
    return 0
}

# Quarantine corrupt packs and loose objects, then re-fetch reachable history
# from origin. This is intentionally not a destructive gc/prune pass.
repair_git_object_database() {
    if ! git remote get-url origin >/dev/null 2>&1; then
        print_error "Cannot repair without an origin remote" >&2
        return 1
    fi

    print_info "Repair 1/5: preserve ref and object-cache snapshot" >&2

    local git_dir
    git_dir=$(git rev-parse --absolute-git-dir 2>/dev/null || git rev-parse --git-dir 2>/dev/null)
    [[ -n "$git_dir" ]] || {
        print_error "Could not resolve .git directory" >&2
        return 1
    }

    local timestamp quarantine
    timestamp=$(date -u +%Y%m%dT%H%M%SZ)
    quarantine="$git_dir/dc-fix-corrupt-objects-$timestamp"
    mkdir -p "$quarantine/packs" "$quarantine/loose" "$quarantine/refs" || {
        print_error "Could not create object quarantine directory: $quarantine" >&2
        return 1
    }

    local git_common
    git_common=$(git rev-parse --git-common-dir 2>/dev/null || echo "$git_dir")
    if [[ "$git_common" != /* ]]; then
        git_common="$(git rev-parse --show-toplevel 2>/dev/null)/$git_common"
    fi

    local head_ref=""
    head_ref=$(git symbolic-ref --quiet --short HEAD 2>/dev/null || true)
    local head_sha=""
    head_sha=$(git rev-parse HEAD 2>/dev/null || true)
    if [[ -n "$head_sha" ]] && ! git cat-file -e "$head_sha^{object}" >/dev/null 2>&1; then
        if [[ -f "$git_dir/HEAD" ]]; then
            cp -a "$git_dir/HEAD" "$quarantine/refs/broken-HEAD" 2>/dev/null || true
        fi
    fi
    mkdir -p "$quarantine/refs"

    if [[ -d "$git_common/refs" ]]; then
        cp -a "$git_common/refs" "$quarantine/refs/loose-refs" 2>/dev/null || true
    fi
    if [[ -f "$git_common/packed-refs" ]]; then
        cp -a "$git_common/packed-refs" "$quarantine/refs/packed-refs" 2>/dev/null || true
    fi

    print_info "Repair 2/5: quarantine broken refs and object-cache files" >&2

    local quarantine_ref_count=0
    local ref_file relative_ref sha
    if [[ -d "$git_common/refs" ]]; then
        while IFS= read -r ref_file; do
            [[ -f "$ref_file" ]] || continue
            sha=$(sed -n '1p' "$ref_file" 2>/dev/null)
            if [[ "$sha" =~ ^[0-9a-fA-F]{40}$ ]] && ! git cat-file -e "$sha^{object}" >/dev/null 2>&1; then
                relative_ref="${ref_file#"$git_common"/}"
                mkdir -p "$quarantine/refs/broken/$(dirname "$relative_ref")"
                mv "$ref_file" "$quarantine/refs/broken/$relative_ref" || {
                    print_error "Could not quarantine broken ref $relative_ref" >&2
                    return 1
                }
                ((quarantine_ref_count++)) || true
            fi
        done < <(find "$git_common/refs" -type f -print 2>/dev/null)
    fi

    if [[ -f "$git_common/packed-refs" ]]; then
        local packed_broken=false
        while IFS=' ' read -r packed_sha packed_ref; do
            [[ "$packed_sha" =~ ^[0-9a-fA-F]{40}$ ]] || continue
            [[ -n "$packed_ref" ]] || continue
            if ! git cat-file -e "$packed_sha^{object}" >/dev/null 2>&1; then
                packed_broken=true
                break
            fi
        done < <(sed '/^#/d;/^\^/d;/^[[:space:]]*$/d' "$git_common/packed-refs")
        if [[ "$packed_broken" == "true" ]]; then
            mv "$git_common/packed-refs" "$quarantine/refs/broken-packed-refs" || {
                print_error "Could not quarantine corrupt packed-refs" >&2
                return 1
            }
            ((quarantine_ref_count++)) || true
        fi
    fi

    if [[ $quarantine_ref_count -gt 0 ]]; then
        print_warning "Quarantined $quarantine_ref_count broken ref(s)" >&2
    fi

    local quarantined=0

    # Commit-graph and MIDX files are caches, not source objects. If they point
    # at quarantined packs they can block fetch/refetch even after valid objects
    # have been restored. Move them aside with the quarantine.
    local cache
    for cache in \
        "$git_dir/objects/info/commit-graph" \
        "$git_dir/objects/pack/multi-pack-index"; do
        if [[ -f "$cache" ]]; then
            mkdir -p "$quarantine/caches/"
            mv "$cache" "$quarantine/caches/" || {
                print_error "Could not quarantine object cache $cache" >&2
                return 1
            }
            ((quarantined++)) || true
        fi
    done
    if [[ -d "$git_dir/objects/info/commit-graphs" ]]; then
        mv "$git_dir/objects/info/commit-graphs" "$quarantine/caches/commit-graphs" || {
            print_error "Could not quarantine commit-graph cache" >&2
            return 1
        }
        ((quarantined++)) || true
    fi
    shopt -s nullglob
    local midx
    for midx in "$git_dir"/objects/pack/multi-pack-index-*; do
        if [[ -f "$midx" ]]; then
            mv "$midx" "$quarantine/caches/" || {
                print_error "Could not quarantine MIDX cache $midx" >&2
                shopt -u nullglob
                return 1
            }
            ((quarantined++)) || true
        fi
    done
    shopt -u nullglob

    print_info "Repair 3/5: quarantine corrupt packs and loose objects" >&2

    shopt -s nullglob
    local pack
    for pack in "$git_dir"/objects/pack/*.pack; do
        [[ -f "$pack" ]] || continue
        if ! git verify-pack -v "$pack" >/dev/null 2>&1; then
            for ext in pack idx rev bitmap mtimes keep promisor; do
                local candidate="${pack%.pack}.${ext}"
                if [[ -f "$candidate" ]]; then
                    mv "$candidate" "$quarantine/packs/" || {
                        print_error "Could not quarantine $candidate" >&2
                        shopt -u nullglob
                        return 1
                    }
                    ((quarantined++)) || true
                fi
            done
        fi
    done
    shopt -u nullglob

    local fsck_output=""
    fsck_output=$(git fsck --full --no-reflogs --no-dangling --no-progress 2>&1 || true)
    local sha
    while IFS= read -r sha; do
        [[ "$sha" =~ ^[0-9a-fA-F]{40}$ ]] || continue
        local loose="$git_dir/objects/${sha:0:2}/${sha:2}"
        if [[ -f "$loose" ]]; then
            mkdir -p "$quarantine/loose/${sha:0:2}"
            mv "$loose" "$quarantine/loose/${sha:0:2}/" || {
                print_error "Could not quarantine loose object $sha" >&2
                return 1
            }
            ((quarantined++)) || true
        fi
    done < <(
        printf '%s\n' "$fsck_output" \
            | sed -nE 's/.*(loose object|unable to unpack) ([0-9a-fA-F]{40}).*/\2/p'
    )

    local loose_dir loose
    shopt -s nullglob
    for loose_dir in "$git_dir"/objects/[0-9a-f][0-9a-f]; do
        [[ -d "$loose_dir" ]] || continue
        for loose in "$loose_dir"/*; do
            [[ -f "$loose" ]] || continue
            sha="$(basename "$loose_dir")$(basename "$loose")"
            if ! git cat-file -t "$sha" >/dev/null 2>&1; then
                mkdir -p "$quarantine/loose/$(basename "$loose_dir")"
                mv "$loose" "$quarantine/loose/$(basename "$loose_dir")/" || {
                    print_error "Could not quarantine loose object $sha" >&2
                    shopt -u nullglob
                    return 1
                }
                ((quarantined++)) || true
            fi
        done
    done
    shopt -u nullglob

    print_warning "Quarantined $quarantined corrupt pack/loose object file(s) under $quarantine" >&2

    print_info "Repair 4/5: re-fetch refs and objects from origin" >&2
    if ! git fetch --prune --force --refetch --tags origin \
        '+refs/heads/*:refs/remotes/origin/*' \
        '+refs/tags/*:refs/tags/*'; then
        print_warning "Git fetch --refetch was not accepted; retrying standard forced fetch" >&2
        if ! git fetch --prune --force --tags origin \
            '+refs/heads/*:refs/remotes/origin/*' \
            '+refs/tags/*:refs/tags/*'; then
            print_error "Origin re-fetch failed" >&2
            return 1
        fi
    fi

    print_info "Repair 5/5: restore usable local refs and rebuild object caches" >&2

    # Restore matching local branches from their repaired remote-tracking refs.
    local remote_ref branch sha
    while IFS= read -r remote_ref; do
        [[ "$remote_ref" == refs/remotes/origin/* ]] || continue
        branch="${remote_ref#refs/remotes/origin/}"
        sha=$(git rev-parse "$remote_ref" 2>/dev/null || true)
        [[ "$sha" =~ ^[0-9a-fA-F]{40}$ ]] || continue
        if git show-ref --verify --quiet "refs/heads/$branch" \
            || [[ "$(git symbolic-ref --quiet --short HEAD 2>/dev/null || true)" == "$branch" ]]; then
            if ! git cat-file -e "refs/heads/$branch" 2>/dev/null; then
                git update-ref "refs/heads/$branch" "$sha" 2>/dev/null || true
            fi
        fi
    done < <(git for-each-ref --format='%(refname)' refs/remotes/origin)

    if ! git rev-parse HEAD >/dev/null 2>&1; then
        local restored_head=false
        if [[ -n "$head_ref" ]]; then
            if git show-ref --verify --quiet "refs/remotes/origin/$head_ref"; then
                local restore_sha
                restore_sha=$(git rev-parse "refs/remotes/origin/$head_ref")
                git update-ref "refs/heads/$head_ref" "$restore_sha" 2>/dev/null || true
                git symbolic-ref HEAD "refs/heads/$head_ref" 2>/dev/null && restored_head=true
            fi
        fi
        if [[ "$restored_head" != "true" ]]; then
            for branch in main Main master Master; do
                if git show-ref --verify --quiet "refs/remotes/origin/$branch"; then
                    local restore_sha
                    restore_sha=$(git rev-parse "refs/remotes/origin/$branch")
                    git update-ref "refs/heads/$branch" "$restore_sha" 2>/dev/null || true
                    git symbolic-ref HEAD "refs/heads/$branch" 2>/dev/null && restored_head=true
                    break
                fi
            done
        fi
        if [[ "$restored_head" != "true" ]]; then
            local origin_sha
            origin_sha=$(git for-each-ref --sort=-committerdate --format='%(objectname)' refs/remotes/origin | head -1)
            if [[ "$origin_sha" =~ ^[0-9a-fA-F]{40}$ ]]; then
                git checkout --detach "$origin_sha" >/dev/null 2>&1 || true
            fi
        fi
    fi

    git repack -a -d >/dev/null 2>&1 || print_warning "Object repack skipped or incomplete" >&2
    git prune-packed >/dev/null 2>&1 || true

    print_success "Object repair fetch completed; quarantined files retained under $quarantine" >&2
    return 0
}

# ============================================================================
# BUNDLE CREATION
# ============================================================================

# Create a backup bundle of the entire repository
# Usage: create_backup_bundle [output_path]
# Returns: Path to created bundle
create_backup_bundle() {
    local output="${1:-/tmp/git-backup-$(date -u +%Y%m%dT%H%M%SZ).bundle}"

    print_info "Checking git object integrity..." >&2
    if ! check_backup_object_integrity; then
        return 1
    fi

    print_info "Creating backup bundle..." >&2
    rm -f "$output"
    if git bundle create "$output" --all; then
        if ! git bundle verify "$output" >/dev/null 2>&1; then
            print_error "Created backup bundle failed verification" >&2
            rm -f "$output"
            return 1
        fi
        print_success "Backup saved: $output" >&2
        printf '%s\n' "$output"
        return 0
    else
        print_error "Failed to create backup bundle" >&2
        rm -f "$output"
        return 1
    fi
}

# Create a backup bundle of a specific branch
# Usage: create_branch_bundle "branch-name" [output_path]
# Returns: Path to created bundle
create_branch_bundle() {
    local branch="$1"
    local ts
    ts=$(date -u +%Y%m%dT%H%M%SZ)
    local output="${2:-/tmp/git-branch-backup-${branch//\//-}-${ts}.bundle}"

    print_info "Checking git object integrity..." >&2
    if ! check_backup_object_integrity; then
        return 1
    fi

    print_info "Creating backup bundle for branch: $branch" >&2
    rm -f "$output"
    if git bundle create "$output" "refs/heads/$branch"; then
        if ! git bundle verify "$output" >/dev/null 2>&1; then
            print_error "Created branch backup bundle failed verification" >&2
            rm -f "$output"
            return 1
        fi
        print_success "Branch backup saved: $output" >&2
        printf '%s\n' "$output"
        return 0
    else
        print_error "Failed to create branch bundle" >&2
        rm -f "$output"
        return 1
    fi
}

# Create a backup bundle of a specific ref (tag, branch, or commit)
# Usage: create_ref_bundle "ref" [output_path]
# Returns: Path to created bundle
create_ref_bundle() {
    local ref="$1"
    local ts
    ts=$(date -u +%Y%m%dT%H%M%SZ)
    local safe_name="${ref//\//-}"
    local output="${2:-/tmp/git-ref-backup-${safe_name}-${ts}.bundle}"

    print_info "Checking git object integrity..." >&2
    if ! check_backup_object_integrity; then
        return 1
    fi

    print_info "Creating backup bundle for ref: $ref" >&2
    rm -f "$output"
    if git bundle create "$output" "$ref"; then
        if ! git bundle verify "$output" >/dev/null 2>&1; then
            print_error "Created ref backup bundle failed verification" >&2
            rm -f "$output"
            return 1
        fi
        print_success "Ref backup saved: $output" >&2
        printf '%s\n' "$output"
        return 0
    else
        print_error "Failed to create ref bundle" >&2
        rm -f "$output"
        return 1
    fi
}

# ============================================================================
# BUNDLE DISCOVERY
# ============================================================================

# List available backup bundles in /tmp
# Usage: list_backup_bundles [pattern]
# Returns: Newline-separated list of bundle paths
list_backup_bundles() {
    local pattern="${1:-git-*backup*.bundle}"
    ls -1 /tmp/"${pattern}" 2>/dev/null || true
}

# List bundle contents (refs it contains)
# Usage: show_bundle_contents "bundle_path"
show_bundle_contents() {
    local bundle="$1"

    if [[ ! -f "$bundle" ]]; then
        print_error "Bundle not found: $bundle"
        return 1
    fi

    print_info "Bundle contents: $bundle"
    git bundle list-heads "$bundle"
}

# Verify a bundle is valid and complete
# Usage: verify_bundle "bundle_path"
verify_bundle() {
    local bundle="$1"

    if [[ ! -f "$bundle" ]]; then
        print_error "Bundle not found: $bundle"
        return 1
    fi

    if git bundle verify "$bundle" 2>/dev/null; then
        print_success "Bundle is valid: $bundle"
        return 0
    else
        print_warning "Bundle may be incomplete or corrupt: $bundle"
        return 1
    fi
}

# ============================================================================
# BUNDLE RESTORATION
# ============================================================================

# Restore refs from a bundle (unbundle)
# Usage: unbundle "bundle_path"
unbundle() {
    local bundle="$1"

    if [[ ! -f "$bundle" ]]; then
        print_error "Bundle not found: $bundle"
        return 1
    fi

    print_info "Restoring from bundle: $bundle"
    if git bundle unbundle "$bundle"; then
        print_success "Bundle restored successfully"
        return 0
    else
        print_error "Failed to restore bundle"
        return 1
    fi
}

# Create a branch from a bundle ref
# Usage: create_branch_from_bundle "bundle_path" "ref_in_bundle" "new_branch_name"
create_branch_from_bundle() {
    local bundle="$1"
    local ref="$2"
    local new_branch="$3"

    if [[ ! -f "$bundle" ]]; then
        print_error "Bundle not found: $bundle"
        return 1
    fi

    print_info "Fetching $ref from bundle to create branch $new_branch"
    if git fetch "$bundle" "$ref:refs/heads/$new_branch"; then
        print_success "Created branch: $new_branch"
        return 0
    else
        print_error "Failed to create branch from bundle"
        return 1
    fi
}

# ============================================================================
# BACKUP TAG MANAGEMENT
# ============================================================================

# Create a backup tag for the current state of a branch
# Usage: create_backup_tag "branch_name" [prefix] [ref]
#   ref — optional explicit ref or SHA to tag; defaults to refs/heads/<branch>
# Returns: Tag name created
create_backup_tag() {
    local branch="$1"
    local prefix="${2:-backup}"
    local ref="${3:-}"
    local ts
    ts=$(date -u +%Y%m%dT%H%M%SZ)
    local tag_name="${prefix}/${branch//\//-}-${ts}"

    print_info "Creating backup tag: $tag_name" >&2
    local _target="${ref:-refs/heads/${branch}}"
    if git tag -f "$tag_name" "$_target" 2>/dev/null; then
        print_success "Created tag: $tag_name" >&2
        printf '%s\n' "$tag_name"
        return 0
    else
        print_error "Failed to create backup tag"
        return 1
    fi
}

# List all backup tags
# Usage: list_backup_tags [prefix]
list_backup_tags() {
    local prefix="${1:-backup}"
    git tag -l "${prefix}/*" 2>/dev/null || true
}

# Push backup tag to remote
# Usage: push_backup_tag "tag_name" [remote]
push_backup_tag() {
    local tag="$1"
    local remote="${2:-origin}"

    print_info "Pushing backup tag: $tag"
    if git push "$remote" "refs/tags/$tag"; then
        print_success "Pushed tag: $tag"
        return 0
    else
        print_warning "Failed to push backup tag"
        return 1
    fi
}
