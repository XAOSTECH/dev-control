#!/usr/bin/env bash
#
# Dev-Control Shared Library: Replace – repository-wide text replacement across commit history in a single rebase pass.
#
# Instead of hunting a string through an array of manual rebases (stop, amend, continue, conflict, amend, continue ...), this module:
#   1. Scans the selected range once and reports every commit/file that carries
#      the search text (the preliminary location ledger).
#   2. Drives ONE `git rebase --rebase-merges --exec` over the range. The exec
#      hook (`replace.sh --pass`) re-applies the replacement to each replayed
#      commit and amends it in place, preserving author identity and date.
#   3. On every conflict it accepts the incoming commit (theirs), re-runs the
#      replacement pass on the resolved tree, and continues – so one invocation
#      drives the whole history to completion rather than N separate rebases.
#   4. Records each handled commit/file to a ledger used for the final summary.
#
# The per-commit pass is invoked as a subprocess by `git rebase --exec` (the same self-executing pattern used by message.sh --clean-current), so the file is both sourced (library functions) and directly executable (--pass/--scan).
#
# Required from the caller when sourced (set by fix-history.sh):
#   - print.sh / colours.sh sourced (print_info/print_success/print_warning/
#     print_error/print_header, BOLD/CYAN/GREEN/YELLOW/NC)
#   - check_git_repo, confirm_changes            (fix-history.sh)
#   - backup_repo                                (lib/git/amend.sh)
#   - prompt_and_push_branch                     (lib/git/drop.sh)
#   - cleanup_tmp_and_backup_refs                (fix-history.sh)
#   - Globals: RANGE, DRY_RUN, SIGN_MODE, ASSUME_YES, NO_CLEANUP, AUTO_RESOLVE,
#     REPLACE_SEARCH, REPLACE_REPLACE, REPLACE_LITERAL
#   - File descriptor 3 (interactive prompts)
#
# Usage:
#   source "${SCRIPT_DIR}/lib/git/replace.sh"
#   replace_history_mode
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

# Absolute path to this module, captured at source time so the rebase exec hook can re-invoke it as a subprocess regardless of the caller's working directory.
REPLACE_MODULE_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"

# Dual-mode bootstrap. When executed directly (the rebase exec hook runs
# `bash replace.sh --pass`), enable strict mode and pull in the shared colour/print libs. When sourced by a master, skip this block – the parent owns those globals.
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
# REPLACEMENT PRIMITIVES
# ============================================================================

# Apply the replacement to a single file, writing the result to stdout.
# Literal mode uses awk with ENVIRON values (no regex, no escaping – safe for any metacharacters including . / & | \ ). Regex mode uses sed with a NUL-ish control-character delimiter so the pattern/replacement may contain / or |.
# Returns 0 and emits the transformed file on stdout.
replace_transform_file() {
    local search="$1" replace="$2" literal="$3" file="$4"

    if [[ "$literal" == "true" ]]; then
        RH_S="$search" RH_R="$replace" awk '
            BEGIN { s = ENVIRON["RH_S"]; r = ENVIRON["RH_R"]; slen = length(s) }
            {
                if (slen == 0) { print; next }
                out = ""; rest = $0
                while ((p = index(rest, s)) > 0) {
                    out = out substr(rest, 1, p - 1) r
                    rest = substr(rest, p + slen)
                }
                print out rest
            }
        ' "$file"
    else
        local d
        d=$'\001'
        sed -E "s${d}${search}${d}${replace}${d}g" "$file"
    fi
}

# Replace across the current worktree's tracked files that carry the search text. Emits the relative path of every changed file on stdout (one per line);
# returns 0 if at least one file changed, 1 otherwise.
# Config comes from the RH_* environment so the rebase exec hook can call it.
replace_apply_worktree() {
    local search="${RH_SEARCH:-}" replace="${RH_REPLACE:-}" literal="${RH_LITERAL:-true}"
    [[ -z "$search" ]] && return 1

    local -a grep_flags=(-l -I)
    if [[ "$literal" == "true" ]]; then
        grep_flags+=(-F)
    else
        grep_flags+=(-E)
    fi

    local -a candidates=()
    mapfile -t candidates < <(git grep "${grep_flags[@]}" -e "$search" 2>/dev/null || true)
    [[ ${#candidates[@]} -eq 0 ]] && return 1

    local changed=1 file tmp
    for file in "${candidates[@]}"; do
        [[ -f "$file" ]] || continue
        tmp=$(mktemp) || continue
        if ! replace_transform_file "$search" "$replace" "$literal" "$file" >"$tmp"; then
            rm -f "$tmp"
            continue
        fi
        if cmp -s "$file" "$tmp"; then
            rm -f "$tmp"
            continue
        fi
        # Preserve the original file mode when swapping in the rewritten copy.
        cat "$tmp" >"$file"
        rm -f "$tmp"
        git add -- "$file"
        printf '%s\n' "$file"
        changed=0
    done
    return "$changed"
}

# ============================================================================
# PER-COMMIT PASS (rebase --exec hook; runs as a subprocess)
# ============================================================================

# Re-apply the replacement to the just-replayed commit and amend it in place, preserving the author identity/date (the committer naturally refreshes, as in any rebase). Records handled commit/file pairs to RH_LEDGER. Always exits 0 unless the amend itself fails, so the rebase is never aborted by a clean pass.
replace_pass_cli() {
    local changed
    changed=$(replace_apply_worktree) || true
    [[ -z "$changed" ]] && return 0

    local an ae ad
    an=$(git show -s --format=%an HEAD)
    ae=$(git show -s --format=%ae HEAD)
    ad=$(git show -s --format=%aI HEAD)

    local -a commit_args=(--amend --no-edit --no-verify)
    [[ "${RH_SIGN:-false}" == "true" ]] && commit_args+=(-S)

    if ! GIT_AUTHOR_NAME="$an" GIT_AUTHOR_EMAIL="$ae" GIT_AUTHOR_DATE="$ad" \
        git commit "${commit_args[@]}" >/dev/null 2>&1; then
        echo "::replace-pass-error:: amend failed at $(git rev-parse --short HEAD 2>/dev/null)" >&2
        return 1
    fi

    if [[ -n "${RH_LEDGER:-}" ]]; then
        local new_head
        new_head=$(git rev-parse HEAD)
        while IFS= read -r file; do
            [[ -z "$file" ]] && continue
            printf '%s\t%s\n' "$new_head" "$file" >>"$RH_LEDGER"
        done <<<"$changed"
    fi
    return 0
}

# ============================================================================
# PRELIMINARY SEARCH – location ledger
# ============================================================================

# List the commits that will be rewritten (oldest first). Honours REPLACE_ROOT
# (set by the orchestrator when the range reaches the root commit).
replace_commits_in_range() {
    if [[ "${REPLACE_ROOT:-false}" == "true" ]]; then
        git rev-list --reverse --no-merges HEAD
    else
        git rev-list --reverse --no-merges "${REPLACE_BASE}..HEAD"
    fi
}

# Scan every in-range commit for the search text and print a per-commit report.
# Sets REPLACE_SCAN_COMMITS / REPLACE_SCAN_FILES to the distinct counts found.
replace_scan_occurrences() {
    local search="$REPLACE_SEARCH" literal="$REPLACE_LITERAL"
    local -a grep_flags=(-l -I)
    if [[ "$literal" == "true" ]]; then grep_flags+=(-F); else grep_flags+=(-E); fi

    REPLACE_SCAN_COMMITS=0
    REPLACE_SCAN_FILES=0
    local commit files file_count
    local -A seen_file=()

    while IFS= read -r commit; do
        [[ -z "$commit" ]] && continue
        files=$(git grep "${grep_flags[@]}" -e "$search" "$commit" 2>/dev/null || true)
        [[ -z "$files" ]] && continue
        file_count=$(printf '%s\n' "$files" | grep -c . || true)
        REPLACE_SCAN_COMMITS=$((REPLACE_SCAN_COMMITS + 1))
        echo -e "  ${CYAN}${commit:0:9}${NC} ${YELLOW}$(git show -s --format=%s "$commit")${NC}"
        while IFS= read -r entry; do
            # `git grep <rev>` prefixes matches with "<rev>:"; strip it for display.
            local path="${entry#"$commit":}"
            echo -e "      • $path"
            if [[ -z "${seen_file[$path]:-}" ]]; then
                seen_file[$path]=1
                REPLACE_SCAN_FILES=$((REPLACE_SCAN_FILES + 1))
            fi
        done <<<"$files"
    done < <(replace_commits_in_range)
}

# ============================================================================
# CONFLICT LOOP – accept incoming (theirs) then re-run the replacement pass
# ============================================================================

# Drive the rebase to completion. After a conflict, stage the incoming version of every conflicted path (theirs), then continue; the pending exec re-applies the replacement to the resolved tree. Loops until the rebase finishes or an unrecoverable state is reached.
replace_drive_rebase() {
    local git_dir
    git_dir=$(git rev-parse --git-dir)
    local attempts=0 max_attempts commit_count
    commit_count=$(replace_commits_in_range | grep -c . || true)
    [[ "$commit_count" =~ ^[0-9]+$ ]] || commit_count=50
    max_attempts=$((commit_count * 3 + 20))

    while [[ -d "$git_dir/rebase-merge" || -d "$git_dir/rebase-apply" ]]; do
        attempts=$((attempts + 1))
        if ((attempts > max_attempts)); then
            print_error "Too many conflict-resolution rounds; rebase left in progress"
            return 1
        fi

        local conflicts
        conflicts=$(git diff --name-only --diff-filter=U 2>/dev/null || true)
        if [[ -n "$conflicts" ]]; then
            print_info "Conflict at $(git rev-parse --short REBASE_HEAD 2>/dev/null || echo '?') – accepting incoming (theirs) then re-replacing"
            local file
            while IFS= read -r file; do
                [[ -z "$file" ]] && continue
                if git checkout --theirs -- "$file" 2>/dev/null; then
                    git add -- "$file"
                elif [[ -e "$file" ]]; then
                    git add -- "$file"
                else
                    git rm --quiet -- "$file" 2>/dev/null || true
                fi
            done <<<"$conflicts"
        fi

        if ! GIT_EDITOR=true GIT_SEQUENCE_EDITOR=true git rebase --continue >/dev/null 2>&1; then
            # Either a fresh conflict (loop re-checks) or a stalled continue.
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

replace_history_mode() {
    if [[ "${EXCISE_MODE:-false}" == "true" ]]; then
        print_header "Excise: remove repository-wide text matches across history"
    else
        print_header "Replace: repository-wide text replacement across history"
    fi
    check_git_repo

    if [[ -z "${REPLACE_SEARCH:-}" ]]; then
        if [[ "${EXCISE_MODE:-false}" == "true" ]]; then
            print_error "--excise requires a search string"
        else
            print_error "--replace requires a search string"
        fi
        exit 1
    fi

    local git_dir
    git_dir=$(git rev-parse --git-dir)
    if [[ -d "$git_dir/rebase-merge" || -d "$git_dir/rebase-apply" ]]; then
        print_error "A rebase is already in progress; resolve or abort it first"
        echo -e "  ${CYAN}git rebase --continue${NC}   or   ${CYAN}git rebase --abort${NC}"
        exit 1
    fi

    # Resolve the rebase base from the normalised RANGE (<base>..HEAD). When the base is the repository root, rewrite everything including root via --root.
    local root_commit
    root_commit=$(git rev-list --max-parents=0 HEAD | head -1)
    REPLACE_BASE=$(git rev-parse --verify --quiet "${RANGE%%..*}^{commit}" 2>/dev/null || echo "")
    REPLACE_ROOT=false
    if [[ -z "$REPLACE_BASE" || "$REPLACE_BASE" == "$root_commit" ]]; then
        REPLACE_ROOT=true
    fi

    local literal_label="literal"
    [[ "$REPLACE_LITERAL" != "true" ]] && literal_label="regex"

    echo ""
    echo -e "${BOLD}Search${NC}  (${literal_label}): ${CYAN}${REPLACE_SEARCH}${NC}"
    if [[ "${EXCISE_MODE:-false}" == "true" ]]; then
        echo -e "${BOLD}Replacement${NC}      : ${CYAN}<empty>${NC}"
    else
        echo -e "${BOLD}Replace${NC}          : ${CYAN}${REPLACE_REPLACE}${NC}"
    fi
    if [[ "$REPLACE_ROOT" == "true" ]]; then
        echo -e "${BOLD}Range${NC}            : entire history (including root)"
    else
        echo -e "${BOLD}Range${NC}            : ${REPLACE_BASE:0:9}..HEAD"
    fi
    [[ "$SIGN_MODE" == "true" ]] && echo -e "${BOLD}Signing${NC}          : rewritten commits are re-signed"
    echo ""

    echo -e "${BOLD}Preliminary occurrences:${NC}"
    replace_scan_occurrences
    echo ""
    if [[ "${REPLACE_SCAN_COMMITS:-0}" -eq 0 ]]; then
        print_info "No occurrences of the search text in the selected range – nothing to do"
        exit 0
    fi
    print_info "Found in ${CYAN}${REPLACE_SCAN_COMMITS}${NC} commit(s) across ${CYAN}${REPLACE_SCAN_FILES}${NC} file(s)"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo ""
        print_info "${YELLOW}${BOLD}DRY RUN${NC} – no commits will be rewritten"
        echo -e "  Re-run without ${CYAN}--dry-run${NC} to apply the change in one rebase pass"
        exit 0
    fi

    if [[ "${HARNESS_MODE:-false}" == "true" ]]; then
        print_info "Harness mode: auto-confirming replace"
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
    export RH_SEARCH="$REPLACE_SEARCH"
    export RH_REPLACE="$REPLACE_REPLACE"
    export RH_LITERAL="$REPLACE_LITERAL"
    export RH_LEDGER="$ledger"
    export RH_SIGN="false"
    [[ "$SIGN_MODE" == "true" ]] && export RH_SIGN="true"

    print_info "Rewriting history in a single rebase pass..."
    local -a rebase_cmd=(git -c core.editor=true rebase --rebase-merges
        --exec "bash \"$REPLACE_MODULE_PATH\" --pass")
    if [[ "$REPLACE_ROOT" == "true" ]]; then
        rebase_cmd+=(--root)
    else
        rebase_cmd+=("$REPLACE_BASE")
    fi

    local rebase_ok=true
    if ! GIT_SEQUENCE_EDITOR=true GIT_EDITOR=true "${rebase_cmd[@]}" >/dev/null 2>&1; then
        rebase_ok=false
    fi

    if [[ "$rebase_ok" != "true" ]]; then
        if ! replace_drive_rebase; then
            print_error "Replacement rebase stopped and could not auto-resolve"
            echo -e "  Inspect with ${CYAN}git status${NC}; recover with ${CYAN}git rebase --abort${NC} then restore the backup bundle"
            rm -f "$ledger"
            return 1
        fi
    fi

    local amended_commits amended_files
    amended_commits=$(cut -f1 "$ledger" 2>/dev/null | sort -u | grep -c . || true)
    amended_files=$(cut -f2 "$ledger" 2>/dev/null | sort -u | grep -c . || true)
    rm -f "$ledger"
    unset RH_SEARCH RH_REPLACE RH_LITERAL RH_LEDGER RH_SIGN

    # Verify no occurrence survived in the rewritten range.
    local -a verify_flags=(-l -I)
    if [[ "$REPLACE_LITERAL" == "true" ]]; then verify_flags+=(-F); else verify_flags+=(-E); fi
    local leftover=0 commit
    while IFS= read -r commit; do
        [[ -z "$commit" ]] && continue
        if git grep "${verify_flags[@]}" -e "$REPLACE_SEARCH" "$commit" >/dev/null 2>&1; then
            leftover=$((leftover + 1))
        fi
    done < <(replace_commits_in_range)

    if [[ "${EXCISE_MODE:-false}" == "true" ]]; then
        print_success "Excised across ${CYAN}${amended_commits}${NC} commit(s), ${CYAN}${amended_files}${NC} file(s) in one pass"
    else
        print_success "Replaced across ${CYAN}${amended_commits}${NC} commit(s), ${CYAN}${amended_files}${NC} file(s) in one pass"
    fi
    if [[ "$leftover" -gt 0 ]]; then
        print_warning "${leftover} commit(s) still contain the search text (likely merge-only content); review manually"
    fi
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
# DIRECT-EXECUTION ENTRYPOINT (rebase exec hook + standalone scan)
# ============================================================================

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    case "${1:-}" in
        --pass)
            replace_pass_cli
            ;;
        *)
            echo "Usage: replace.sh --pass   (invoked by git rebase --exec)" >&2
            exit 2
            ;;
    esac
fi
