#!/usr/bin/env bash
#
# Dev-Control Shared Library: Reconcile — working-tree hygiene orchestrator.
#
# Brings a messy repository back to a clean, pushable state by driving the existing tools in the correct order, rather than hand-fixing each symptom:
#
#   1. Submodules — run module-nesting (dc-modules) to (re)generate .gitmodules
#      for every nested repository, then register the gitlinks so an embedded
#      repo's files stop showing up as untracked clutter in its parent (and can
#      never be pushed into the wrong repo).
#   2. Templates — refresh a stale dc-init run non-interactively
#      (template-loading --defaults, selecting workflows + actions) so the
#      committed workflow/action files match the current templates.
#   3. Commit — commit stages 1 and 2 as separate, atomic commits (signed when a
#      signing key is configured), only for the stages that actually changed.
#   4. Push — publish the reconciled commits.
#   5. Stash — set aside anything still dirty (genuinely unrelated changes) so the
#      tree is clean; they are kept on the stash for the user to pop.
#
# A preview is always shown first. With --dry-run nothing is changed: the plan
# (including, via module-nesting's dry-run, the exact URLs each submodule would receive) is printed and the flow stops. Without --dry-run the plan is shown and confirmed (skipped with -y) before anything is applied.
#
# Required from the caller (fix-history.sh):
#   - colours.sh / print.sh sourced (print_info/print_success/print_warning/
#     print_error/print_header/print_step, BOLD/CYAN/GREEN/YELLOW/NC)
#   - Globals: DRY_RUN, ASSUME_YES, SCRIPT_DIR (the scripts/ directory)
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
    # shellcheck source=./message.sh
    source "$SCRIPT_DIR/lib/git/message.sh"
    # shellcheck source=./worktree.sh
    source "$SCRIPT_DIR/lib/git/worktree.sh"
fi

if ! declare -F clean_commit_message_file >/dev/null 2>&1; then
    module_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
    source "$module_dir/lib/git/message.sh"
fi

# Directories reconcile never treats as embedded-repo clutter.
_RECONCILE_SKIP_RE='/(\.git|node_modules|\.tmp|\.bak|\.cache|vendor|dist|build|\.venv|__pycache__)(/|$)'

# Echo the paths (relative to repo root) of nested git repositories that are NOT already registered as gitlinks — i.e. embedded-repo clutter to convert.
_reconcile_embedded_repos() {
    local root="$1" gitentry dir rel
    while IFS= read -r gitentry; do
        dir=$(dirname "$gitentry")
        rel=${dir#"$root"/}
        [[ "$rel" == "$dir" || -z "$rel" ]] && continue
        [[ "/$rel/" =~ $_RECONCILE_SKIP_RE ]] && continue
        # Already a proper submodule (gitlink recorded in the index)? Leave it.
        if git -C "$root" ls-files --stage -- "$rel" 2>/dev/null | grep -q '^160000'; then
            continue
        fi
        printf '%s\n' "$rel"
    done < <(find "$root" -mindepth 2 -maxdepth 6 -name .git 2>/dev/null | sort)
}

# Convert one embedded repo into a tracked gitlink in its parent root.
_reconcile_register_gitlink() {
    local root="$1" rel="$2"
    # Drop any regular-file tracking of the path first, then add the gitlink.
    git -C "$root" rm -r --cached --quiet -- "$rel" 2>/dev/null || true
    git -C "$root" add -- "$rel" 2>/dev/null || true
    # Move the nested .git into the superproject so it is a first-class submodule.
    git -C "$root" submodule absorbgitdirs -- "$rel" 2>/dev/null || true
}

# Commit a set of paths as one atomic commit, signing when a key is configured.
# Returns 0 if a commit was made, 1 if there was nothing staged, 2 on error.
_reconcile_commit() {
    local root="$1" subject="$2" body="$3"
    shift 3
    subject=$(clean_commit_message_text "$subject")
    body=$(clean_commit_message_text "$body")
    local p
    for p in "$@"; do
        git -C "$root" add -- "$p" 2>/dev/null || true
    done
    if git -C "$root" diff --cached --quiet; then
        return 1
    fi
    local sign_args=()
    [[ -n "$(git -C "$root" config user.signingkey 2>/dev/null)" ]] && sign_args+=(-S)
    if git -C "$root" commit "${sign_args[@]}" -m "$subject" -m "$body"; then
        print_success "Committed: $subject"
        return 0
    fi
    # Per project policy, a commit error is surfaced, not worked around.
    print_error "Commit failed: $subject"
    return 2
}

# Main entry point — invoked by fix-history.sh for `--reconcile` / `--tidy`.
reconcile_working_tree() {
    local root
    root=$(git rev-parse --show-toplevel 2>/dev/null) || {
        print_error "Not a git repository."
        return 1
    }

    print_header "Reconcile working tree"
    print_info "Repository: $root"

    # ---- Gather the plan -------------------------------------------------
    local -a embedded=()
    mapfile -t embedded < <(_reconcile_embedded_repos "$root")

    echo ""
    print_step "Plan"
    if [[ ${#embedded[@]} -gt 0 ]]; then
        print_info "1. Register ${#embedded[@]} embedded repo(s) as submodules (dc-modules):"
        local rel
        for rel in "${embedded[@]}"; do
            echo -e "     ${CYAN}•${NC} $rel"
        done
        print_info "   Resolved .gitmodules URLs (dc-modules dry-run):"
        bash "$SCRIPT_DIR/module-nesting.sh" "$root" --dry-run <<<"y" 2>/dev/null \
            | grep -E '\+ submodule|Would (create|update) \.gitmodules' \
            | sed 's/^/     /' || true
    else
        print_info "1. No embedded-repo clutter found — submodule registration skipped."
    fi
    print_info "2. Refresh stale dc-init templates (workflows + actions) via dc-init --defaults."
    print_info "3. Commit stages 1-2 atomically (signed when a key is configured)."
    print_info "4. Push the reconciled commits."
    print_info "5. Stash any remaining unrelated changes."

    if [[ "${DRY_RUN:-false}" == "true" ]]; then
        echo ""
        print_warning "DRY-RUN: no changes made. Re-run without --dry-run to apply."
        return 0
    fi

    if [[ "${ASSUME_YES:-false}" != "true" ]]; then
        echo ""
        local confirm=""
        read -rp "Proceed with reconcile? [Y/n]: " confirm || true
        if [[ "${confirm:-y}" =~ ^[Nn] ]]; then
            print_info "Cancelled."
            return 0
        fi
    fi

    local committed_any=false

    # ---- Stage 1: submodules --------------------------------------------
    if [[ ${#embedded[@]} -gt 0 ]]; then
        echo ""
        print_step "Stage 1 — registering submodules"
        bash "$SCRIPT_DIR/module-nesting.sh" "$root" <<<"y" \
            || print_warning "dc-modules reported an issue; continuing with gitlink registration."
        local rel
        for rel in "${embedded[@]}"; do
            print_info "Registering gitlink: $rel"
            _reconcile_register_gitlink "$root" "$rel"
        done
        local rc=0
        _reconcile_commit "$root" \
            "chore(submodules): register nested repositories as submodules" \
            "Convert embedded repositories into tracked gitlinks and update .gitmodules so their contents stay in their own repositories instead of being committed as clutter in the parent." \
            .gitmodules "${embedded[@]}" || rc=$?
        if [[ $rc -eq 0 ]]; then
            committed_any=true
        elif [[ $rc -eq 2 ]]; then
            return 1
        else
            print_info "Nothing to commit for submodule registration."
        fi
    fi

    # ---- Stage 2: refresh templates -------------------------------------
    echo ""
    print_step "Stage 2 — refreshing dc-init templates (workflows + actions)"
    if (cd "$root" && printf '2,3\n' | bash "$SCRIPT_DIR/template-loading.sh" --defaults); then
        print_success "Template refresh complete."
    else
        print_warning "Template refresh reported an error; review the output above."
    fi
    local rc=0
    _reconcile_commit "$root" \
        "chore(templates): refresh workflow and action templates" \
        "Re-apply the current dc-init workflow and action templates so the committed files match the latest versions." \
        .github/workflows .github/actions || rc=$?
    if [[ $rc -eq 0 ]]; then
        committed_any=true
    elif [[ $rc -eq 2 ]]; then
        return 1
    else
        print_info "Templates already up to date — nothing to commit."
    fi

    # ---- Stage 3/4: push -------------------------------------------------
    echo ""
    if [[ "$committed_any" == "true" ]]; then
        print_step "Stage 3 — pushing reconciled commits"
        if git -C "$root" push; then
            print_success "Pushed."
        else
            print_warning "Push failed — push manually once resolved (e.g. set an upstream)."
        fi
    else
        print_info "No reconcile commits were created — nothing to push."
    fi

    # ---- Stage 5: stash unrelated changes -------------------------------
    echo ""
    pushd "$root" >/dev/null 2>&1 || true
    git_collect_status_change_paths
    git_status_report_submodules
    popd >/dev/null 2>&1 || true
    if [[ ${#GIT_STATUS_STASHABLE_PATHS[@]} -gt 0 ]]; then
        print_step "Stage 4 — stashing unrelated changes"
        local stamp
        stamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
        if git -C "$root" stash push --include-untracked -m "reconcile: unrelated changes set aside $stamp" -- "${GIT_STATUS_STASHABLE_PATHS[@]}" >/dev/null 2>&1; then
            print_success "Unrelated changes stashed — restore with: git stash pop"
        else
            print_warning "Could not stash the remaining changes; review 'git status'."
        fi
    else
        print_success "Working tree clean — no unrelated changes to stash."
    fi

    echo ""
    print_success "Reconcile complete."
}
