#!/usr/bin/env bash
#
# Dev-Control Shared Library: Harness — minimal in-script harness for safe test operations on temporary branches, with automatic backup and restoration.
#
# Required globals when sourced (set by the caller):
#   DRY_RUN            — if true, show what would be done without executing
#   HARNESS_MODE       — if true, run in harness mode
#   HARNESS_OP         — operation to perform (drop, sign, dedu)
#   HARNESS_ARG        — argument for the operation
#   HARNESS_CLEANUP    — if true, cleanup temp branch after success
#   HARNESS_FORCE      — if true, proceed despite existing tmp branches
#   REPORT_DIR         — directory for harness reports
#   RESTORE_LIST_N     — number of commits to show in logs
#   TEMP_BACKUP        — path to backup bundle
#
# Required functions when sourced (from the parent or sibling libs):
#   drop_single_commit(), sign_mode(), deduplicate_mode(), backup_repo()
#   print_info(), print_success(), print_warning(), print_error()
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
# POST-OPERATION VERIFICATION
# ============================================================================

# Verify operation results after harness run
# Checks: commit absent from history, clean working tree, diff summary
harness_post_checks() {
    local target_hash="$1"
    local rf="$2"

    echo "Post-operation checks:" | tee -a "$rf"

    # 1) Commit absent? Use git rev-parse to detect short or full SHAs and refs
    if git rev-parse --quiet --verify "$target_hash" >/dev/null 2>&1; then
        echo "ERROR: Commit $target_hash still present in the history" | tee -a "$rf"
        # Also print the resolved full SHA for debugging
        full_sha=$(git rev-parse --verify "$target_hash" 2>/dev/null || true)
        echo "Found as: ${full_sha:-<none>}" | tee -a "$rf"
        return 1
    else
        echo "OK: Commit $target_hash absent from history" | tee -a "$rf"
    fi

    # 2) Clean working tree?
    git_collect_status_change_paths
    git_status_report_submodules
    if [[ ${#GIT_STATUS_STASHABLE_PATHS[@]} -gt 0 ]]; then
        echo "WARNING: Working tree not clean after operation" | tee -a "$rf"
        git status --porcelain | tee -a "$rf"
        return 1
    else
        echo "OK: Working tree clean" | tee -a "$rf"
    fi

    # 3) Diff summary vs origin/Main (if exists)
    if git rev-parse --verify origin/Main >/dev/null 2>&1; then
        echo "Diff summary (origin/Main..HEAD):" | tee -a "$rf"
        git diff --name-status origin/Main..HEAD | tee -a "$rf"
    else
        echo "origin/Main not found, skipping diff summary" | tee -a "$rf"
    fi

    return 0
}

# ============================================================================
# CLEANUP AND RESTORATION
# ============================================================================

# Cleanup after successful harness run
harness_finish_success() {
    local tmp_branch="$1"
    local rf="$2"

    echo "" | tee -a "$rf"
    echo "Harness completed successfully." | tee -a "$rf"
    echo "Report saved: $rf" | tee -a "$rf"

    if [[ "$HARNESS_CLEANUP" == "true" ]]; then
        git checkout - || true
        git branch -D "$tmp_branch" || true
        echo "Cleaned up temp branch $tmp_branch" | tee -a "$rf"
    else
        echo "Temp branch retained: $tmp_branch" | tee -a "$rf"
    fi
}

# Restore repository state from backup bundle
harness_restore_backup() {
    local bundle="$1"
    local rf="$2"
    echo "Restoring from backup bundle: $bundle" | tee -a "$rf"
    git bundle unbundle "$bundle" || true
    git_reset_hard_preserving_submodules origin/Main >/dev/null 2>&1 \
        || git_reset_hard_preserving_submodules HEAD >/dev/null 2>&1 || true
}

# ============================================================================
# MAIN HARNESS EXECUTION
# ============================================================================

# Main harness execution entry point
# Creates temp branch, runs operation, verifies results, handles cleanup
harness_run() {
    TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
    TMP_BRANCH="tmp/harness-${TIMESTAMP}"
    REPORT_FILE="$REPORT_DIR/report-${TIMESTAMP}.txt"

    echo "Harness report: $REPORT_FILE"

    echo "Operation: ${HARNESS_OP} ${HARNESS_ARG}" | tee "$REPORT_FILE"

    # Capture pre-op log snapshot (limit by RESTORE_LIST_N)
    PRE_LOG="$REPORT_DIR/pre-${TIMESTAMP}.log"
    git --no-pager log --oneline -n "${RESTORE_LIST_N}" >"$PRE_LOG"
    echo "Pre-op log (last ${RESTORE_LIST_N} commits):" | tee -a "$REPORT_FILE"
    sed 's/^/  /' "$PRE_LOG" | tee -a "$REPORT_FILE"

    # Bail if a previous tmp/remove attempt for this commit exists to avoid repetition
    if [[ "${HARNESS_FORCE:-false}" != "true" ]]; then
        if git for-each-ref --format='%(refname:short)' refs/heads | grep -q "^tmp/remove-${HARNESS_ARG}-"; then
            echo "ERROR: Found existing tmp/remove-${HARNESS_ARG}-* branches. Aborting to avoid repeated failed attempts." | tee -a "$REPORT_FILE"
            return 1
        fi
    else
        echo "WARNING: HARNESS_FORCE=true - proceeding despite existing tmp/remove branches" | tee -a "$REPORT_FILE"
    fi

    # Create temp branch
    git checkout -b "$TMP_BRANCH" | tee -a "$REPORT_FILE"
    echo "Created temp branch: $TMP_BRANCH" | tee -a "$REPORT_FILE"

    # Create local bundle backup
    BUNDLE="/tmp/harness-backup-${TIMESTAMP}.bundle"
    if ! BUNDLE=$(create_backup_bundle "$BUNDLE"); then
        echo "Backup bundle creation failed" | tee -a "$REPORT_FILE"
        return 1
    fi
    if [[ -z "$BUNDLE" || ! -f "$BUNDLE" ]]; then
        echo "Backup bundle path is unavailable" | tee -a "$REPORT_FILE"
        return 1
    fi
    echo "Backup bundle: $BUNDLE" | tee -a "$REPORT_FILE"

    # Honour global DRY_RUN
    PREV_DRY_RUN="$DRY_RUN"
    if [[ "$DRY_RUN" == "true" ]]; then
        echo "Running harness in DRY-RUN mode" | tee -a "$REPORT_FILE"
    fi

    case "$HARNESS_OP" in
        drop)
            echo "Running drop for commit: $HARNESS_ARG" | tee -a "$REPORT_FILE"
            # Capture exit code so we can differentiate conflict-stops and hard failures
            drop_single_commit "$HARNESS_ARG" 2>&1 | tee -a "$REPORT_FILE"
            rc=${PIPESTATUS[0]:-1}

            # If this was a dry-run and drop_single_commit printed the DRY-RUN marker, consider the dry-run simulated
            if [[ "$PREV_DRY_RUN" == "true" ]] && grep -q "DRY RUN: would drop commit" "$REPORT_FILE"; then
                echo "DRY-RUN: drop operation simulated (no changes applied)" | tee -a "$REPORT_FILE"
                # Capture post-op log snapshot
                POST_LOG="$REPORT_DIR/post-${TIMESTAMP}.log"
                git --no-pager log --oneline -n "${RESTORE_LIST_N}" >"$POST_LOG"
                echo "Post-op log (last ${RESTORE_LIST_N} commits):" | tee -a "$REPORT_FILE"
                sed 's/^/  /' "$POST_LOG" | tee -a "$REPORT_FILE"

                echo "DRY-RUN mode: skipping post-op verification checks (no changes were applied)" | tee -a "$REPORT_FILE"
                DRY_RUN="$PREV_DRY_RUN"
                return 0
            fi

            if [[ $rc -eq 0 ]]; then
                # Success
                :
            elif [[ $rc -eq 2 ]]; then
                echo "CONFLICT: Rebase stopped due to conflicts during drop; leaving temp branch for manual resolution" | tee -a "$REPORT_FILE"
                echo "Temp branch: $TMP_BRANCH" | tee -a "$REPORT_FILE"
                DRY_RUN="$PREV_DRY_RUN"
                return 1
            else
                echo "Drop failed" | tee -a "$REPORT_FILE"
                harness_restore_backup "$BUNDLE" "$REPORT_FILE"
                DRY_RUN="$PREV_DRY_RUN"
                return 1
            fi

            # Capture post-op log snapshot
            POST_LOG="$REPORT_DIR/post-${TIMESTAMP}.log"
            git --no-pager log --oneline -n "${RESTORE_LIST_N}" >"$POST_LOG"
            echo "Post-op log (last ${RESTORE_LIST_N} commits):" | tee -a "$REPORT_FILE"
            sed 's/^/  /' "$POST_LOG" | tee -a "$REPORT_FILE"

            if ! harness_post_checks "$HARNESS_ARG" "$REPORT_FILE"; then
                harness_restore_backup "$BUNDLE" "$REPORT_FILE"
                DRY_RUN="$PREV_DRY_RUN"
                return 1
            fi
            ;;
        sign)
            echo "Running sign for range: $HARNESS_ARG" | tee -a "$REPORT_FILE"
            # set RANGE for sign_mode and let sign_mode use DRY_RUN as appropriate
            OLD_RANGE="$RANGE"
            RANGE="$HARNESS_ARG"
            if ! sign_mode 2>&1 | tee -a "$REPORT_FILE"; then
                echo "Sign failed" | tee -a "$REPORT_FILE"
                harness_restore_backup "$BUNDLE" "$REPORT_FILE"
                RANGE="$OLD_RANGE"
                DRY_RUN="$PREV_DRY_RUN"
                return 1
            fi
            RANGE="$OLD_RANGE"
            ;;
        dedu)
            echo "Running dedup for range: $HARNESS_ARG" | tee -a "$REPORT_FILE"
            OLD_RANGE="$RANGE"
            RANGE="$HARNESS_ARG"
            # Suppress the interactive cleanup prompt while inside the harness
            OLD_NO_CLEANUP="${NO_CLEANUP:-false}"
            NO_CLEANUP=true
            # Capture the pre-op tree so we can prove the rewrite preserved content
            PRE_TREE=$(git rev-parse "HEAD^{tree}" 2>/dev/null || echo "")
            if ! deduplicate_mode 2>&1 | tee -a "$REPORT_FILE"; then
                echo "Dedup failed" | tee -a "$REPORT_FILE"
                harness_restore_backup "$BUNDLE" "$REPORT_FILE"
                RANGE="$OLD_RANGE"
                NO_CLEANUP="$OLD_NO_CLEANUP"
                DRY_RUN="$PREV_DRY_RUN"
                return 1
            fi
            RANGE="$OLD_RANGE"
            NO_CLEANUP="$OLD_NO_CLEANUP"
            # Content-preservation check ("changes between periods"): a real dedup run must leave the net working tree byte-identical.
            if [[ "$PREV_DRY_RUN" != "true" ]]; then
                POST_TREE=$(git rev-parse "HEAD^{tree}" 2>/dev/null || echo "")
                if [[ -n "$PRE_TREE" && "$PRE_TREE" != "$POST_TREE" ]]; then
                    echo "ERROR: dedup changed the working tree (pre ${PRE_TREE:0:12} != post ${POST_TREE:0:12})" | tee -a "$REPORT_FILE"
                    harness_restore_backup "$BUNDLE" "$REPORT_FILE"
                    DRY_RUN="$PREV_DRY_RUN"
                    return 1
                fi
                echo "OK: dedup preserved the working tree (tree ${POST_TREE:0:12})" | tee -a "$REPORT_FILE"
            fi
            ;;
        *)
            echo "Unknown harness operation: $HARNESS_OP" | tee -a "$REPORT_FILE"
            DRY_RUN="$PREV_DRY_RUN"
            return 1
            ;;
    esac

    DRY_RUN="$PREV_DRY_RUN"

    harness_finish_success "$TMP_BRANCH" "$REPORT_FILE"
    return 0
}
