#!/usr/bin/env bash
#
# Dev-Control Shared Library: Git Worktree Utilities
# Functions for managing and synchronising git worktrees
#
# Usage:
#   source "${SCRIPT_DIR}/lib/git/worktree.sh"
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

# ============================================================================
# WORKTREE DISCOVERY
# ============================================================================

# Find worktree paths which have the given branch checked out
# Usage: find_worktree_paths_for_branch "branch-name"
# Returns: Newline-separated list of worktree paths
find_worktree_paths_for_branch() {
    local branch="$1"
    local out
    out=$(git worktree list --porcelain 2>/dev/null || true)
    local paths=()

    if [[ -z "$out" ]]; then
        echo ""
        return 0
    fi

    local path=""
    while IFS= read -r line; do
        if [[ "$line" == worktree* ]]; then
            path="${line#worktree }"
        elif [[ "$line" == branch* ]]; then
            local bref=${line#branch }
            # Normalise to refs/heads/<branch>
            if [[ "$bref" == "refs/heads/$branch" || "$bref" == "$branch" ]]; then
                paths+=("$path")
            fi
        fi
    done <<<"$out"

    # Print newline-separated paths
    (for p in "${paths[@]}"; do echo "$p"; done)
}

# List all worktree paths
# Usage: list_all_worktrees
# Returns: Newline-separated list of worktree paths
list_all_worktrees() {
    git worktree list --porcelain 2>/dev/null | grep '^worktree ' | cut -d' ' -f2-
}

# Get the branch name for a specific worktree path
# Usage: get_worktree_branch "/path/to/worktree"
# Returns: Branch name or empty if detached/not found
get_worktree_branch() {
    local worktree_path="$1"
    local out
    out=$(git worktree list --porcelain 2>/dev/null || true)

    local current_path="" in_target=false
    while IFS= read -r line; do
        if [[ "$line" == worktree* ]]; then
            current_path="${line#worktree }"
            if [[ "$current_path" == "$worktree_path" ]]; then
                in_target=true
            else
                in_target=false
            fi
        elif [[ "$in_target" == true && "$line" == branch* ]]; then
            local bref=${line#branch }
            # Strip refs/heads/ prefix if present
            echo "${bref#refs/heads/}"
            return 0
        fi
    done <<<"$out"

    echo ""
}

# ============================================================================
# WORKTREE SYNCHRONISATION
# ============================================================================

# Verify and synchronise the current branch with origin before a destructive
# history operation. Fetch failures are retried; when fetch is unavailable, exact
# remote verification via ls-remote prevents stale remote tracking refs from
# authorising a rewrite.
sync_history_remote() {
    if ! git remote get-url origin >/dev/null 2>&1; then
        print_warning "No origin remote; continuing with local history"
        return 0
    fi

    local branch
    branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
    if [[ -z "$branch" || "$branch" == "HEAD" ]]; then
        print_info "Detached HEAD; fetching origin refs without pulling"
        local detached_attempt detached_error=""
        for ((detached_attempt = 1; detached_attempt <= 3; detached_attempt++)); do
            detached_error=$(git fetch --prune --tags origin 2>&1) && return 0
            ((detached_attempt < 3)) && sleep 2
        done
        print_warning "Origin fetch failed: ${detached_error:-unknown network error}"
        return 1
    fi

    print_info "Synchronising $branch with origin/$branch"
    local fetch_attempt fetch_error="" fetch_succeeded=false
    for ((fetch_attempt = 1; fetch_attempt <= 3; fetch_attempt++)); do
        if fetch_error=$(git fetch --prune --tags origin 2>&1); then
            fetch_succeeded=true
            break
        fi
        ((fetch_attempt < 3)) && sleep 2
    done
    if [[ "$fetch_succeeded" != "true" ]]; then
        local remote_oid
        remote_oid=$(git ls-remote --heads origin "refs/heads/$branch" 2>/dev/null | awk 'NR==1 {print $1}')
        if [[ -n "$remote_oid" ]]; then
            git update-ref "refs/remotes/origin/$branch" "$remote_oid"
            print_warning "Fetch failed but exact origin/$branch verification succeeded"
        else
            print_warning "Origin fetch failed: ${fetch_error:-unknown network error}"
            print_warning "Refusing to rewrite stale history"
            return 1
        fi
    fi

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        print_info "DRY-RUN: synchronised origin/$branch; no pull or rewrite"
        return 0
    fi

    if ! git rev-parse --verify --quiet "refs/remotes/origin/$branch" >/dev/null; then
        print_warning "Origin has no tracking ref for $branch; continuing locally"
        return 0
    fi

    local remote_ahead local_ahead
    remote_ahead=$(git rev-list --count "HEAD..refs/remotes/origin/$branch" 2>/dev/null || echo 0)
    local_ahead=$(git rev-list --count "refs/remotes/origin/$branch..HEAD" 2>/dev/null || echo 0)

    if [[ "$remote_ahead" -gt 0 && "$local_ahead" -gt 0 ]]; then
        print_error "Branch $branch has diverged from origin/$branch"
        print_error "Remote: +$remote_ahead commit(s), local: +$local_ahead commit(s)"
        print_info "Resolve the divergence with git pull or a merge/rebase, then retry"
        return 1
    fi

    if [[ "$remote_ahead" -gt 0 ]]; then
        print_info "Pulling origin/$branch before history rewrite"
        if ! git pull --ff-only origin "$branch" >/dev/null 2>&1; then
            print_error "Fast-forward pull of origin/$branch failed"
            return 1
        fi
        print_success "Pulled origin/$branch"
    elif [[ "$local_ahead" -gt 0 ]]; then
        print_info "Local $branch is ahead of origin/$branch; preserving local commits"
    fi

    return 0
}

# Update worktrees which have the branch checked out to match origin/branch
# Usage: update_worktrees_to_remote "branch-name"
# Creates backup bundles before updating
update_worktrees_to_remote() {
    local branch="$1"
    local ts
    ts=$(date -u +%Y%m%dT%H%M%SZ)

    local paths
    paths=$(find_worktree_paths_for_branch "$branch")
    if [[ -z "$paths" ]]; then
        print_info "No worktrees found using branch: $branch"
        return 0
    fi

    print_info "Found worktrees using '$branch', updating them to origin/$branch"
    for p in $paths; do
        print_info "Updating worktree at: $p"
        # Make a bundle backup of the branch as it appears in the worktree
        local bundle="/tmp/git-fix-worktree-backup-${branch//\//-}-${ts}.bundle"
        git -C "$p" bundle create "$bundle" "refs/heads/$branch" || print_warning "Failed to create worktree bundle for $p"

        # Fetch origin
        git -C "$p" fetch origin || print_warning "Failed to fetch in $p"

        if ! git -C "$p" show-ref --verify --quiet "refs/remotes/origin/$branch"; then
            print_warning "origin/$branch not found; skipping update for $p"
            continue
        fi

        # Determine current branch in that worktree
        local curr_branch
        curr_branch=$(git -C "$p" symbolic-ref --quiet --short HEAD 2>/dev/null || true)

        if [[ "$curr_branch" == "$branch" ]]; then
            # Detach HEAD so we can safely update the branch ref even though it was checked out
            print_info "Branch $branch is currently checked out in $p; detaching HEAD, forcing update, and re-checking out"
            git -C "$p" checkout --detach HEAD || print_warning "Failed to detach HEAD in $p"

            # Force the branch to origin/<branch>
            git -C "$p" branch -f "$branch" "origin/$branch" || print_warning "Failed to force-update branch $branch in $p"

            # Re-checkout branch (now matches origin)
            git -C "$p" checkout "$branch" || print_warning "Failed to checkout $branch in $p"

            print_success "Safely updated checked-out branch $branch in worktree: $p (backup: $bundle)"
        else
            # Branch not checked out in this worktree: update local ref to match origin
            git -C "$p" update-ref "refs/heads/$branch" "refs/remotes/origin/$branch" || print_warning "Failed to update local ref for $branch in $p"
            print_success "Updated branch ref $branch in worktree: $p (backup: $bundle)"
        fi
    done
}

# Safely reset a worktree to match a specific ref
# Usage: reset_worktree_to_ref "/path/to/worktree" "ref"
# Creates backup bundle before resetting
reset_worktree_to_ref() {
    local worktree_path="$1"
    local target_ref="$2"
    local ts
    ts=$(date -u +%Y%m%dT%H%M%SZ)

    if [[ ! -d "$worktree_path" ]]; then
        print_error "Worktree path does not exist: $worktree_path"
        return 1
    fi

    local curr_branch
    curr_branch=$(git -C "$worktree_path" symbolic-ref --quiet --short HEAD 2>/dev/null || echo "HEAD")

    # Create backup
    local bundle="/tmp/git-fix-worktree-backup-${curr_branch//\//-}-${ts}.bundle"
    if git -C "$worktree_path" bundle create "$bundle" HEAD 2>/dev/null; then
        print_info "Created backup: $bundle"
    fi

    # Reset to target ref
    if git -C "$worktree_path" reset --hard "$target_ref"; then
        print_success "Reset worktree $worktree_path to $target_ref"
    else
        print_error "Failed to reset worktree to $target_ref"
        return 1
    fi
}
