#!/usr/bin/env bash
#
# Dev-Control History Fixer
# Interactive git commit history rewriting tool
#
# Allows you to:
#   - View original commit history with dates
#   - Reorder commits
#   - Edit commit messages
#   - Change commit dates (author and committer)
#   - Re-sign commits and apply deterministic (atomic) preservation
#   - Run safe harnesses that create backup bundles for inspection
#   - Cleanup temporary backup tags/branches and harness artifacts
#   - Verify changes before applying (supports --dry-run)
#   - Sweep duplicate commit-message lines, paragraphs and provenance across rewriting operations
#
# Usage examples:
#   ./scripts/fix-history.sh                    # Interactive mode (edit last 10 commits)
#   ./scripts/fix-history.sh --range HEAD=20 --dry-run   # Preview changes without applying
#   ./scripts/fix-history.sh --sign --range HEAD=all -v  # Re-sign a branch (requires GPG)
#   PRESERVE_TOPOLOGY=TRUE UPDATE_WORKTREES=true NO_EDIT_MODE=true AUTO_FIX_REBASE=true RECONSTRUCT_AUTO=true dc-fix --sign --range HEAD=all -v
#
# Cleaning and harness helpers:
#   ./scripts/fix-history.sh --only-cleanup      # Only cleanup tmp/backup tags and branches
#   ./scripts/fix-history.sh --cleanup ...       # Explicitly offer cleanup at end of run
#   ./scripts/fix-history.sh --no-cleanup ...    # Skip cleanup prompt (the default)
#
# Environment variables can be used in place of flags when applicable (examples: PRESERVE_TOPOLOGY, UPDATE_WORKTREES, NO_EDIT_MODE, AUTO_FIX_REBASE, RECONSTRUCT_AUTO)
# For advanced non-interactive runs consider setting env vars and using --sign / --atomic-preserve flags.
#
# Run `./scripts/fix-history.sh --help` for the full option list.
#

set -e

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_CONTROL_DIR="$(dirname "$SCRIPT_DIR")"

# Source shared libraries
source "$SCRIPT_DIR/lib/colours.sh"
source "$SCRIPT_DIR/lib/print.sh"
source "$SCRIPT_DIR/lib/git/backup.sh"
source "$SCRIPT_DIR/lib/git/cleanup.sh"
source "$SCRIPT_DIR/lib/git/worktree.sh"
source "$SCRIPT_DIR/lib/git/dates.sh"
source "$SCRIPT_DIR/lib/git/topology.sh"
source "$SCRIPT_DIR/lib/git/harness.sh"
source "$SCRIPT_DIR/lib/git/rewrite.sh"
source "$SCRIPT_DIR/lib/git/reconstruct.sh"
source "$SCRIPT_DIR/lib/git/amend.sh"
source "$SCRIPT_DIR/lib/git/sign.sh"
source "$SCRIPT_DIR/lib/git/message.sh"
source "$SCRIPT_DIR/lib/git/drop.sh"
source "$SCRIPT_DIR/lib/git/restore.sh"
source "$SCRIPT_DIR/lib/git/blossom.sh"
source "$SCRIPT_DIR/lib/git/dedu.sh"
source "$SCRIPT_DIR/lib/git/combine.sh"
source "$SCRIPT_DIR/lib/git/batch-restore.sh"
source "$SCRIPT_DIR/lib/git/reconcile.sh"
source "$SCRIPT_DIR/lib/git/replace.sh"
source "$SCRIPT_DIR/lib/git/displace.sh"

# Configuration
RANGE="HEAD=10"
INTERACTIVE=true
DRY_RUN=false
FULL_FIX_MODE=false
RECONCILE_MODE=false
FULL_FIX_DEPTH=20
ASSUME_YES=false
FORCE_REPAIR=false
BATCH_MODE=false
FIX_HISTORY_STASH_RESTORE_ON_EXIT=false
FIX_HISTORY_STASH_SHA=""
FIX_HISTORY_PUSH_SUCCEEDED=false
FIX_HISTORY_PUSH_BRANCH=""
FIX_HISTORY_BACKUP_TAG=""
FIX_HISTORY_PRE_PUSH_HEAD=""
BATCH_ONLINE=true
BATCH_REFRESH_CACHE=false
DIAGNOSE_MODE=false
DIAGNOSE_FIX=false
STASH_NUM=""
STASH_MODE=false
AMEND_MODE=false
AMEND_COMMIT=""
# Blossom mode: surgical amend of a non-tip commit via interactive rebase, preserving later commits.  Optional COMMIT may be supplied via --blossom <commit>;
# if omitted, the user is prompted.
BLOSSOM_MODE=false
BLOSSOM_COMMIT=""
NO_EDIT_MODE=false
NO_CLEANUP=true
CLEANUP_ONLY=false
SIGN_MODE=false
TIMED_SIGN_MODE=false # Space out PR signing by minute boundaries
RESIGN_MODE=false     # Force re-sign even if already signed
AUTO_SIGN_MODE=false  # Auto-sign: detect unsigned commits, confirm, then auto-configure flags
REAUTHOR_MODE=false
REAUTHOR_TARGET=""
DEDUP_MODE=false
DEDUP_TIMES="${DEDUP_TIMES:-1}" # dedup repeat/nest multiplier: >=2 (e.g. --dedu x2) enables nested resolution; env-overridable
CLEAN_COMMITS_MODE=false
COMBINE_MODE=false
COMBINE_A=""
COMBINE_B=""
DROP_COMMIT=""
DROP_COMMITS=()
# Auto-resolve strategy: empty|ours|theirs
# Can be set via environment (AUTO_RESOLVE=ours|theirs|OURS|THEIRS) or via --auto-resolve <mode|=mode>
AUTO_RESOLVE="${AUTO_RESOLVE:-}"
AUTO_RESOLVE="${AUTO_RESOLVE,,}" # normalise to lowercase
# Reconstruction options
RECONSTRUCT_AUTO=false                                          # if true, try multiple auto-resolve strategies automatically
ALLOW_OVERRIDE_SAME_BRANCH=${ALLOW_OVERRIDE_SAME_BRANCH:-false} # if true, auto-confirm destructive override of original branch when safe
UPDATE_WORKTREES=${UPDATE_WORKTREES:-false}                     # if true, attempt to update checked-out worktrees for target branch after pushing
# Atomic preserve mode: perform deterministic commit-tree recreation + sign + date set in a single pass
ATOMIC_PRESERVE=${ATOMIC_PRESERVE:-false}                             # set via --atomic-preserve to enable atomic/deterministic preserve
PRESERVE_SUPERSEDED_COMMITTER=${PRESERVE_SUPERSEDED_COMMITTER:-false} # add original committer as Co-authored-by when host verification changes the committer

# Restore options
RESTORE_MODE=false
RESTORE_ARG=""
RESTORE_LIST_N=10
RESTORE_AUTO=false

# Replace options: repository-wide text replacement across commit history.
REPLACE_MODE=false
EXCISE_MODE=false
REPLACE_SEARCH=""
REPLACE_REPLACE=""
REPLACE_LITERAL=true # literal substring by default; --regex switches to sed -E
# Tracks whether the user supplied an explicit --range so replace can default to the whole history when none was given.
RANGE_EXPLICIT=false

# Displace options: remove a file from every commit in history.
DISPLACE_MODE=false
DISPLACE_PATTERN=""
DISPLACE_EXACT=false # true when DISPLACE_PATTERN is a repo-root-relative exact path (./…)

# Reconstruction metadata (populated when fallback runs)
LAST_RECONSTRUCT_BRANCH=""
LAST_RECONSTRUCT_REPORT=""
LAST_RECONSTRUCT_FAILING_COMMIT=""
RECONSTRUCTION_COMPLETED="false"

TEMP_COMMITS="/tmp/git-fix-history-commits.txt"
TEMP_OPERATIONS="/tmp/git-fix-history-operations.txt"
TEMP_STASH_PATCH="/tmp/git-fix-history-stash.patch"
TEMP_ALL_DATES="/tmp/git-fix-history-all-dates.txt"
TEMP_BACKUP="/tmp/git-fix-history-backup-$(date +%s).bundle"

# Parse a simple --auto-resolve argument early so users can pass it anywhere on the command line
# Accepts: --auto-resolve <ours|theirs>  OR  --auto-resolve=<ours|theirs>  (case-insensitive)
ARGS=("$@")
for ((i = 0; i < ${#ARGS[@]}; i++)); do
    _arg="${ARGS[$i]}"
    if [[ "$_arg" == "--auto-resolve" ]]; then
        if [[ $((i + 1)) -lt ${#ARGS[@]} ]]; then
            AUTO_RESOLVE="${ARGS[$((i + 1))],,}"
            if [[ "$AUTO_RESOLVE" != "ours" && "$AUTO_RESOLVE" != "theirs" ]]; then
                echo "[WARNING] Invalid value for --auto-resolve: $AUTO_RESOLVE (allowed: ours|theirs). Ignoring." >&2
                AUTO_RESOLVE=""
            else
                echo "[INFO] Auto-resolve strategy set to: $AUTO_RESOLVE" >&2
            fi
        fi
    elif [[ "$_arg" == --auto-resolve=* ]]; then
        AUTO_RESOLVE="${_arg#--auto-resolve=}"
        AUTO_RESOLVE="${AUTO_RESOLVE,,}"
        if [[ "$AUTO_RESOLVE" != "ours" && "$AUTO_RESOLVE" != "theirs" ]]; then
            echo "[WARNING] Invalid value for --auto-resolve: $AUTO_RESOLVE (allowed: ours|theirs). Ignoring." >&2
            AUTO_RESOLVE=""
        else
            echo "[INFO] Auto-resolve strategy set to: $AUTO_RESOLVE" >&2
        fi
    fi
done

# Harness configuration (minimal test harness integrated into script)
HARNESS_MODE=false
HARNESS_OP=""
HARNESS_ARG=""
HARNESS_CLEANUP=true
REPORT_DIR="/tmp/history-harness-reports"
RESTORE_MODE=false

mkdir -p "$REPORT_DIR"

# File descriptor for interactive prompts (uses /dev/tty if available)
if [[ -t 0 ]]; then
    # Try to open /dev/tty for interactive input
    if [[ -r /dev/tty ]]; then
        exec 3</dev/tty
    else
        # Fallback to stdin
        exec 3<&0
    fi
else
    exec 3<&0
fi

# ============================================================================
# HELPER FUNCTIONS
# ============================================================================

normalize_history_range() {
    local raw="$RANGE"

    if [[ "$raw" =~ ^HEAD~([0-9]+)$ ]]; then
        RANGE="${raw}..HEAD"
        print_info "Normalised relative RANGE to: $RANGE"
        return 0
    fi

    if [[ "$raw" =~ ^HEAD=([0-9]+)$ ]]; then
        RANGE="HEAD~${BASH_REMATCH[1]}..HEAD"
        print_info "Normalised count RANGE to: $RANGE"
        return 0
    fi

    if [[ "$raw" =~ ^HEAD=([0-9a-fA-F]{7,40})$ ]]; then
        raw="${BASH_REMATCH[1]}"
    elif [[ "$raw" =~ ^([0-9a-fA-F]{7,40})\.\.([^[:space:]]+)$ ]]; then
        # Preserve explicit revision ranges; only repair ambiguous plain SHA forms.
        return 0
    fi

    if [[ "$raw" =~ ^[0-9a-fA-F]{7,40}$ ]]; then
        local resolved
        resolved=$(git rev-parse --verify "${raw}^{commit}" 2>/dev/null || true)
        if [[ -z "$resolved" ]]; then
            print_error "Range SHA does not resolve to a commit: $raw"
            exit 1
        fi

        local parent
        parent=$(git rev-parse --verify "${resolved}^" 2>/dev/null || true)
        if [[ -n "$parent" ]]; then
            RANGE="${resolved}^..HEAD"
        else
            RANGE="${resolved}"
        fi
        print_info "Normalised inclusive SHA RANGE to: $RANGE"
    fi
}

# ============================================================================
# CLI ARGUMENT PARSING
# ============================================================================

show_help() {
    cat <<'EOF'
Dev-Control History Fixer - Interactive commit history rewriting

Usage: fix-history.sh [OPTIONS]

Options:
  -r, --range RANGE          Specify commit range (default: HEAD=10)
                             Examples: HEAD=5, main..HEAD, abc123..def456
  -a, --amend COMMIT         Secretly amend a commit (not latest) with date preservation
                             Recreates history as if nothing happened
                             Example: --amend HEAD=2 (amend 2nd to last commit)
      --blossom [COMMIT]     Surgical amend of a non-tip commit, preserving later commits
                             Drives `git rebase -i <commit>^` with auto-edit setup, offers
                             interactive sub-actions (edit message, sed/regex file replace,
                             arbitrary shell), cleans stale CHERRY_PICK_HEAD, runs
                             `git commit --amend` then `git rebase --continue`, and finally
                             prompts for `git push --force-with-lease`.  On any failure,
                             offers `git rebase --abort` to return to the pre-rebase HEAD.
                             Example: --blossom abc1234
  --sign                     Re-sign commits in the selected range (requires GPG)
                             Rewrites history to apply signatures and preserves dates
                             Automatically force-pushes to remote after signing (atomic)
    --co, --co-author        Add the superseded committer as Co-authored-by when a
                              host-verified committer replaces it. Default: disabled.
    --resign                 Force re-sign commits even if already signed (use with --sign)
    --auto-sign              Detect unverified commits and auto-configure secure signing
                              (Automatically sets: --sign, PRESERVE_TOPOLOGY, AUTO_RESOLVE=ours, NO_EDIT_MODE)
                              Prompts for confirmation before proceeding
    --reauthor <commit|range>  Reset author to current git user for a commit or range
                               If a single commit is provided, rewrites from that commit to HEAD
  --full-fix, -ff [N]        Dedup then GPG-sign the last N commits (default 20). Prompts for N
                              unless supplied on the command line. Use -y to skip all prompts.
  --reconcile, --tidy        Reconcile a messy working tree back to a clean, pushable state:
                            register embedded-repo clutter as submodules (dc-modules), refresh
                              stale dc-init templates (workflows + actions), commit those stages
                              atomically, push, then stash any unrelated leftovers. Honours
                              --dry-run (preview the plan, including resolved submodule URLs) and
                              -y (skip the confirmation prompt).
  -y, --yes                  Auto-confirm all rewrite prompts (non-interactive / batch-safe).
  --force, --force-repair    Repair a corrupt git object database after confirmation
                             is bypassed; equivalent to -y for object-database recovery.
  -b, --batch                Run the specified operation on every git repo found under the current
                             directory. Implies -y. Supported operations:
                               --full-fix [N]     dedup + GPG-sign in every repo
                               --only-cleanup     sweep temp/backup/workflow branches from every repo
                               --diagnose [--fix] scan every repo for orphaned tags
                               --restore          equivalent to --batch-restore
                             When no operation is given, --full-fix is assumed.
  --atomic-preserve          Deterministic preserve: recreate commits (including merges) with
                             `git commit-tree`, immediately sign and set author/committer dates (atomic)
  --drop COMMIT [COMMIT…]   Drop (remove) one or more non-root commits from history.
                             Multiple commits are ordered newest-first and dropped
                             sequentially. Examples: --drop 181cab0
                                                     --drop 181cab0 a61b084
  --dedu, --deduplicate     Squash consecutive commits that share an identical
                             subject line into the first commit of each run.
                             (--dedup is accepted as an alias.)
                             Every dedup reconstruction, sign recreation and
                             commit combine also runs the shared idempotent
                             commit-message cleaner for repeated subject/body
                             lines and repeated PR/workflow provenance.
                             Preserves the first commit's author date/name/email,
                             refreshes the committer date, and discards the later
                             duplicates' changes (resets to the first commit's tree).
                             Honours --range, --dry-run, --sign and --no-cleanup.
  --dedu xN                 Nest check: add a multiplier (e.g. x2 / x3, or a bare
                             integer) to also resolve NON-adjacent "abba abba"
                             duplicates. Groups every occurrence of a subject
                             across the range onto its LAST occurrence (tip-safe),
                             loops up to N rounds stopping early once converged,
                             and verifies the net working tree is unchanged
                             (restoring on any mismatch). Bare --dedu is unchanged.
  --cc, --clean-commits      Clean commit messages in the selected range without
                             squashing commits or changing commit count. Removes
                             duplicate adjacent lines, repeated paragraphs,
                             repeated provenance and repeated trailers. Preserves
                             commit topology, identities and dates. Honours
                             --range, --dry-run, -y and --no-cleanup.
  --combine A B             Fuse two subsequent (adjacent) commits into one and
                             surgically rebuild the rest of history. The pair
                             collapses to a single commit using the newer commit's
                             tree (both changes) and a joined message, preserving
                             the older commit's author/committer dates and identity;
                             later commits are recreated verbatim. Commits need not
                             be duplicates. Honours --dry-run, --sign, --no-cleanup.
                             Example: --combine abc1234 def5678

  --replace SEARCH REPLACE  Replace text across every commit in the range in a
                             single rebase pass, instead of hunting the string
                             through an array of manual rebases. Scans the range
                             first and reports every commit/file carrying SEARCH,
                             then drives one `git rebase --rebase-merges --exec`
                             that re-applies the replacement to each replayed
                             commit and amends it (author identity/date preserved).
                             On every conflict it accepts the incoming commit
                             (theirs), re-replaces the resolved tree and continues,
                             so one invocation finishes the whole history. SEARCH is
                             a literal substring by default; add --regex to treat it
                             as a sed -E pattern. Defaults to the entire history when
                             no --range is given. Honours --range, --dry-run, --sign,
                             -y and --no-cleanup.
                             Example: --replace "old.example.com" "new.example.com"
                                      --replace 'v[0-9]+\.[0-9]+' 'vX.Y' --regex --range HEAD=20
  --excise SEARCH          Remove every literal or regex SEARCH match across
                             the selected history. This is the same history-wide
                             replacement engine with an empty replacement; SEARCH
                             is literal by default and --regex enables sed -E.
                             Example: --excise "secret-token"
                                      --excise 'v[0-9]+\.[0-9]+' --regex --range HEAD=20
  --displace PATTERN       Remove a file matching PATTERN from every commit in
                             the range. PATTERN is matched as a basename at any
                             depth (e.g. secret.key). Prefix with ./ to match an
                             exact repo-root-relative path (e.g. ./config/creds.json).
                             Defaults to the entire history when no --range is given.
                             Honours --range, --dry-run, --sign, -y and --no-cleanup.
                             Example: --displace secret.key
                                      --displace ./config/credentials.json --sign

  --harness-drop <commit>    Run a minimal harness that drops a commit in a temporary branch,
                             creates a backup bundle and performs post-checks (safe wrapper)
  --harness-sign <range>     Run a minimal harness that re-signs commits in a range (requires GPG)
                             (Honours global ${CYAN}--dry-run${NC} flag)
  --harness-dedu <range>     Run a minimal harness that deduplicates commits in a range on a
                             temporary branch, backs up a bundle, and verifies the working tree
                             is byte-identical before/after (Honours global ${CYAN}--dry-run${NC} flag)
  --harness-no-cleanup       Keep temporary branch after running the harness for inspection
  --no-cleanup               Skip cleanup prompt at end of operation; do not offer to delete tmp/backup refs
  --cleanup                  Explicitly offer cleanup prompt at end of operation (disabled by default)
  --only-cleanup             Only cleanup tmp/backup tags and branches (no other operations).
                             Supports --batch to sweep all sub-repos at once; uses a single
                             consolidated confirmation (auto-confirmed with -y / --batch).
  --cleanup-merged           Also offer to cleanup merged branches (safe to delete)
  --auto-resolve <mode>      Auto-resolve conflicts during automated rebase/drop. Modes: ${CYAN}ours${NC}, ${CYAN}theirs${NC}
                             If provided, conflicting files will be auto-added (checkout --ours/--theirs)
                             before running ${CYAN}git rebase --continue${NC}.
  --reconstruct-auto         Automatically retry reconstruction with common strategies (ours/theirs) on failure
  --allow-override           Skip confirmation when replacing the original branch with a tmp branch
  --update-worktrees         When replacing a branch, detect and safely update any local worktrees that have
                             the branch checked out (creates a bundle backup first)
  --restore                  List backup bundles and tags and interactively restore a chosen ref to a branch
                             (Creates a restore branch and optionally resets the target branch) ${CYAN}(Honours global --dry-run flag)${NC}
  --restore-auto             Non-interactively restore from the most recent backup (no prompt)
  --restore-n N              Show only the N most recent backup candidates in the restore list
  --batch-restore [FILE]     Restore all repos recorded in today's tracker file (or FILE if given);
                             equivalent to --restore --batch. Prints the tracker path after --full-fix --batch.
  --diagnose [--fix]         Scan for orphaned release tags or lost commits after a history rewrite.
                             --fix auto-restores from backup when all orphans are resolvable.
                             Supports --batch to scan every sub-repo.
  --offline                  Include local-only repos (no remote) in --batch/--full-fix/--diagnose
  --online                   (default) Skip local-only repos in batch operations
  --refresh-cache            Force rescan of sub-repos for --batch (ignores today's cached list)
  --no-edit                  Skip interactive edit prompts during rebase (non-interactive signing)

  -d, --dry-run              Show what would be changed without applying
  -s, --stash NUM            Apply specific files from stash to a commit
                             Example: --stash 0 (applies stash@{0} interactively)
  -h, --help                 Show this help message
  -v, --verbose              Enable verbose output

Examples:
  ./scripts/fix-history.sh                           # Fix last 10 commits interactively
  ./scripts/fix-history.sh --range HEAD=20           # Work with last 20 commits
  ./scripts/fix-history.sh --dry-run                 # Preview changes without applying
  ./scripts/fix-history.sh --harness-drop a61b084 --dry-run
  ./scripts/fix-history.sh --harness-sign HEAD=5..HEAD
  ./scripts/fix-history.sh --stash 0                 # Apply stash@{0} to commits
  ./scripts/fix-history.sh --amend HEAD=2            # Secretly amend 2nd to last commit
  ./scripts/fix-history.sh --blossom abc1234         # Surgical amend of non-tip commit (preserves later commits)
  ./scripts/fix-history.sh --blossom                 # Same, but prompts for the target commit
  ./scripts/fix-history.sh --range main..HEAD        # Fix commits between main and HEAD
  ./scripts/fix-history.sh --cc --range HEAD=20     # Clean duplicate text in commit messages only
  ./scripts/fix-history.sh --replace "old.example.com" "new.example.com"   # Replace text across all history
  ./scripts/fix-history.sh --excise "secret-token"                         # Remove text across all history
  ./scripts/fix-history.sh --displace secret.key                           # Remove file from all history
  ./scripts/fix-history.sh --replace "foo" "bar" --range HEAD=20 --sign    # Replace in the last 20 commits and re-sign
  ./scripts/fix-history.sh --full-fix                # Dedup + GPG-sign last 20 commits
  ./scripts/fix-history.sh --full-fix 30 -y          # Same for 30 commits, no prompts (batch-safe)
  ./scripts/fix-history.sh -ff --batch               # Dedup + sign last 20 commits in every sub-repo
  ./scripts/fix-history.sh -ff 10 --batch            # Same, 10 commits per repo
  ./scripts/fix-history.sh --only-cleanup --batch     # Sweep temp/backup/workflow branches from every sub-repo
  ./scripts/fix-history.sh --diagnose --batch        # Scan all sub-repos for orphaned tags
  ./scripts/fix-history.sh --diagnose --fix          # Scan and auto-restore resolvable orphans
  ./scripts/fix-history.sh --batch-restore           # Restore all repos from today's tracker
  ./scripts/fix-history.sh --restore-auto            # Auto-restore from most recent backup
  ./scripts/fix-history.sh --reauthor HEAD~3..HEAD   # Reset author on last 3 commits to current git user

EOF
}

parse_args() {
    # rename is a self-contained subcommand — delegate to rename.sh and replace process
    if [[ "${1:-}" == "rename" ]]; then
        shift
        exec bash "$SCRIPT_DIR/lib/git/rename.sh" "$@"
    fi

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -r | --range)
                RANGE="$2"
                RANGE_EXPLICIT=true
                shift 2
                ;;
            -a | --amend)
                AMEND_MODE=true
                AMEND_COMMIT="$2"
                shift 2
                ;;
            --blossom)
                BLOSSOM_MODE=true
                # Optional positional argument; if next token is not a flag, take it
                if [[ -n "$2" && "$2" != -* ]]; then
                    BLOSSOM_COMMIT="$2"
                    shift 2
                else
                    BLOSSOM_COMMIT=""
                    shift
                fi
                ;;
            -d | --dry-run)
                DRY_RUN=true
                shift
                ;;
            -y | --yes)
                ASSUME_YES=true
                shift
                ;;
            --force | --force-repair)
                FORCE_REPAIR=true
                shift
                ;;
            -s | --stash)
                STASH_NUM="$2"
                STASH_MODE=true
                shift 2
                ;;
            --no-edit)
                NO_EDIT_MODE=true
                shift
                ;;
            --no-cleanup)
                NO_CLEANUP=true
                shift
                ;;
            --cleanup)
                NO_CLEANUP=false
                shift
                ;;
            --only-cleanup)
                CLEANUP_ONLY=true
                NO_CLEANUP=false
                shift
                ;;
            --cleanup-merged)
                CLEANUP_MERGED=true
                shift
                ;;
            --sign)
                SIGN_MODE=true
                shift
                ;;
            --preserve-superseded-committer | --co | --co-author)
                PRESERVE_SUPERSEDED_COMMITTER=true
                shift
                ;;
            --auto-sign)
                AUTO_SIGN_MODE=true
                shift
                ;;
            --resign)
                RESIGN_MODE=true
                SIGN_MODE=true
                shift
                ;;
            --full-fix | -ff)
                FULL_FIX_MODE=true
                if [[ -n "${2:-}" && "${2:-}" =~ ^[0-9]+$ ]]; then
                    FULL_FIX_DEPTH="$2"
                    shift 2
                else
                    shift
                fi
                ;;
            --reconcile | --tidy)
                RECONCILE_MODE=true
                shift
                ;;
            --batch | -b)
                BATCH_MODE=true
                ASSUME_YES=true
                shift
                ;;
            --refresh-cache)
                BATCH_REFRESH_CACHE=true
                shift
                ;;
            --batch-restore)
                # Alias for --restore --batch; optionally takes a tracker file path.
                RESTORE_MODE=true
                BATCH_MODE=true
                if [[ -n "${2:-}" && "${2:-}" != -* ]]; then
                    RESTORE_ARG="$2"
                    shift 2
                else
                    shift
                fi
                ;;
            --diagnose)
                DIAGNOSE_MODE=true
                shift
                ;;
            --fix)
                DIAGNOSE_FIX=true
                shift
                ;;
            --offline)
                BATCH_ONLINE=false
                shift
                ;;
            --online)
                BATCH_ONLINE=true
                shift
                ;;
            --reauthor)
                REAUTHOR_MODE=true
                REAUTHOR_TARGET="$2"
                shift 2
                ;;
            --timed-sign)
                SIGN_MODE=true
                TIMED_SIGN_MODE=true
                export TIMED_SIGN_MODE
                shift
                ;;
            --dedu | --dedup | --deduplicate)
                DEDUP_MODE=true
                # Optional nest multiplier: xN / N (e.g. x2) => up to N dedup rounds with non-adjacent (nested) duplicate resolution.
                # Bare --dedu stays consecutive-only (back-compatible).
                if [[ -n "${2:-}" && "$2" =~ ^[xX]?([0-9]+)$ ]]; then
                    DEDUP_TIMES="${BASH_REMATCH[1]}"
                    shift 2
                else
                    shift
                fi
                ;;
            --cc | --clean-commits)
                CLEAN_COMMITS_MODE=true
                shift
                ;;
            --combine)
                COMBINE_MODE=true
                COMBINE_A="${2:-}"
                COMBINE_B="${3:-}"
                if [[ $# -ge 3 ]]; then shift 3; elif [[ $# -ge 2 ]]; then shift 2; else shift; fi
                ;;
            --replace)
                # Repository-wide replacement across history: --replace <search> <replace>
                REPLACE_MODE=true
                EXCISE_MODE=false
                REPLACE_SEARCH="${2-}"
                REPLACE_REPLACE="${3-}"
                if [[ $# -ge 3 ]]; then shift 3; elif [[ $# -ge 2 ]]; then shift 2; else shift; fi
                ;;
            --excise)
                # Repository-wide excision: the existing replacement engine with an empty replacement.
                REPLACE_MODE=true
                EXCISE_MODE=true
                REPLACE_SEARCH="${2-}"
                REPLACE_REPLACE=""
                if [[ -n "${2:-}" && "${2:-}" != -* ]]; then shift 2; else shift; fi
                ;;
            --displace)
                # Remove a file from every commit in the range.
                # Basename match by default; ./ prefix selects exact repo-root-relative path.
                DISPLACE_MODE=true
                if [[ -z "${2:-}" || "${2:-}" == -* ]]; then
                    print_error "--displace requires a file pattern or path"; exit 1
                fi
                DISPLACE_PATTERN="${2}"
                if [[ "$DISPLACE_PATTERN" == ./* ]]; then
                    DISPLACE_EXACT=true
                    DISPLACE_PATTERN="${DISPLACE_PATTERN#./}"
                fi
                shift 2
                ;;
            --regex)
                # Modifier for --replace or --excise: treat the search as a sed -E regex.
                REPLACE_LITERAL=false
                shift
                ;;
            --drop)
                # Accept one or more commits: --drop <A> [B ...]
                # Reset first: parse_args runs twice (entry + main), so += would accumulate.
                DROP_COMMITS=()
                shift
                while [[ $# -gt 0 && "$1" != -* ]]; do
                    DROP_COMMITS+=("$1")
                    shift
                done
                DROP_COMMIT="${DROP_COMMITS[0]:-}"
                ;;
            --harness-drop)
                HARNESS_MODE=true
                HARNESS_OP="drop"
                HARNESS_ARG="$2"
                shift 2
                ;;
            --harness-sign)
                HARNESS_MODE=true
                HARNESS_OP="sign"
                HARNESS_ARG="$2"
                shift 2
                ;;
            --harness-dedu)
                HARNESS_MODE=true
                HARNESS_OP="dedu"
                HARNESS_ARG="$2"
                shift 2
                ;;

            --auto-resolve)
                AUTO_RESOLVE="${2,,}"
                if [[ "$AUTO_RESOLVE" != "ours" && "$AUTO_RESOLVE" != "theirs" ]]; then
                    print_error "Invalid value for --auto-resolve: $2 (allowed: ours|theirs)"
                    exit 1
                fi
                shift 2
                ;;
            --auto-resolve=*)
                AUTO_RESOLVE="${1#--auto-resolve=}"
                AUTO_RESOLVE="${AUTO_RESOLVE,,}"
                if [[ "$AUTO_RESOLVE" != "ours" && "$AUTO_RESOLVE" != "theirs" ]]; then
                    print_error "Invalid value for --auto-resolve: ${1#--auto-resolve=} (allowed: ours|theirs)"
                    exit 1
                fi
                shift
                ;;

            --restore)
                RESTORE_MODE=true
                # Optional argument: if the next token is not another flag, treat it as RESTORE_ARG
                if [[ -n "$2" && "$2" != -* ]]; then
                    RESTORE_ARG="$2"
                    shift 2
                else
                    RESTORE_ARG=""
                    shift
                fi
                ;;

            --restore-n)
                RESTORE_LIST_N="$2"
                shift 2
                ;;

            --restore-auto)
                RESTORE_MODE=true
                RESTORE_AUTO=true
                shift
                ;;

            --harness-no-cleanup)
                HARNESS_CLEANUP=false
                shift
                ;;

            --reconstruct-auto)
                RECONSTRUCT_AUTO=true
                shift
                ;;

            --allow-override)
                ALLOW_OVERRIDE_SAME_BRANCH=true
                shift
                ;;

            --atomic-preserve)
                ATOMIC_PRESERVE=true
                shift
                ;;

            --update-worktrees)
                UPDATE_WORKTREES=true
                shift
                ;;

            --restore)
                RESTORE_MODE=true
                shift
                ;;

            -v | --verbose)
                DEBUG=true
                shift
                ;;
            -h | --help)
                show_help
                exit 0
                ;;
            *)
                print_error "Unknown option: $1"
                echo "Use --help for usage information"
                exit 1
                ;;
        esac
    done
}

# ============================================================================
# STASH HANDLING
# ============================================================================

list_stash_files() {
    local stash_num="$1"
    local stash_ref="stash@{$stash_num}"

    if ! git stash list | grep -q "$stash_ref"; then
        print_error "Stash $stash_ref does not exist"
        exit 1
    fi

    print_info "Files in $stash_ref:"
    git stash show -p "$stash_ref" | grep -E "^diff --git" | sed 's|diff --git a/||; s| b/.*||' | sort -u
}

select_stash_files() {
    local stash_num="$1"
    local stash_ref="stash@{$stash_num}"
    local files_list="/tmp/git-fix-history-stash-files.txt"

    print_info "Extracting file list from $stash_ref..."
    git stash show -p "$stash_ref" | grep -E "^diff --git" | sed 's|diff --git a/||; s| b/.*||' | sort -u >"$files_list"

    local file_count
    file_count=$(wc -l <"$files_list")

    echo ""
    echo -e "${BOLD}Files in stash:${NC}"
    echo ""

    local idx=0
    while IFS= read -r file; do
        idx=$((idx + 1))
        echo -e "  ${CYAN}$idx)${NC} $file"
    done <"$files_list"

    echo ""
    echo -e "${BOLD}Select files to apply (comma-separated numbers or 'all'):${NC}"
    echo -e "  Example: ${CYAN}1,3,5${NC} or ${CYAN}all${NC}"
    read -rp "> " file_selection

    local selected_files="/tmp/git-fix-history-selected-files.txt"
    >"$selected_files"

    if [[ "$file_selection" == "all" ]]; then
        cp "$files_list" "$selected_files"
    else
        # Parse selected indices
        local IFS=','
        for selection in $file_selection; do
            selection=$(echo "$selection" | xargs) # trim whitespace
            if [[ "$selection" =~ ^[0-9]+$ ]]; then
                sed -n "${selection}p" "$files_list" >>"$selected_files"
            fi
        done
    fi

    print_info "Creating patch with selected files..."

    # Create patch with only selected files
    >"$TEMP_STASH_PATCH"
    while IFS= read -r file; do
        git diff "$stash_ref^..$stash_ref" -- "$file" >>"$TEMP_STASH_PATCH"
    done <"$selected_files"

    local selected_count
    selected_count=$(wc -l <"$selected_files")
    print_success "Selected $selected_count file(s) for patching"
}

# ============================================================================
# GIT CHECKS
# ============================================================================

check_git_repo() {
    local skip_uncommitted_check="${1:-false}"

    if ! git rev-parse --git-dir >/dev/null 2>&1; then
        print_error "Not a git repository."
        exit 1
    fi

    # Skip uncommitted changes check if requested (e.g., for cleanup-only mode)
    if [[ "$skip_uncommitted_check" == "true" ]]; then
        return 0
    fi

    git_collect_status_change_paths
    git_capture_submodule_state
    if [[ ${#GIT_STATUS_SUBMODULE_PATHS[@]} -gt 0 ]]; then
        git_status_report_submodules
    fi

    if [[ ${#GIT_STATUS_STASHABLE_PATHS[@]} -gt 0 ]]; then
        if [[ "${ASSUME_YES:-false}" == "true" ]]; then
            # If a pre-stash from _full_fix_single is already in place, don't double-stash.
            if git stash list 2>/dev/null | grep -q 'Pre-fix-history stash'; then
                print_info "Pre-existing fix-history stash detected; leaving it in place"
            else
                local _stash_err
                local _stash_count_before _stash_count_after
                _stash_count_before=$(git stash list --format='%H' 2>/dev/null | wc -l | tr -d ' ')
                if _stash_err=$(git stash push --include-untracked -m "Pre-fix-history stash" --quiet -- "${GIT_STATUS_STASHABLE_PATHS[@]}" 2>&1); then
                    _stash_count_after=$(git stash list --format='%H' 2>/dev/null | wc -l | tr -d ' ')
                    if [[ "$_stash_count_after" -gt "$_stash_count_before" ]]; then
                        FIX_HISTORY_STASH_SHA=$(git rev-parse -q refs/stash 2>/dev/null || true)
                        FIX_HISTORY_STASH_RESTORE_ON_EXIT=true
                        print_info "Auto-stashed uncommitted changes"
                    fi
                else
                    print_warning "Stash failed: ${_stash_err##*error: }"
                    print_error "Refusing to rewrite history while stashable changes cannot be protected"
                    exit 1
                fi
            fi
        else
            print_warning "Working tree has uncommitted changes."
            echo ""
            echo "Options:"
            echo -e "  ${CYAN}1)${NC} Stash changes (save temporarily)"
            echo -e "  ${CYAN}2)${NC} Commit changes now"
            echo -e "  ${CYAN}3)${NC} Exit and handle manually"
            echo ""
            read -rp "Choice [1]: " cleanup_choice

            case "${cleanup_choice:-1}" in
                1)
                    print_info "Stashing changes..."
                    local _stash_count_before _stash_count_after
                    _stash_count_before=$(git stash list --format='%H' 2>/dev/null | wc -l | tr -d ' ')
                    if git stash push --include-untracked -m "Pre-fix-history stash" -- "${GIT_STATUS_STASHABLE_PATHS[@]}"; then
                        _stash_count_after=$(git stash list --format='%H' 2>/dev/null | wc -l | tr -d ' ')
                        if [[ "$_stash_count_after" -gt "$_stash_count_before" ]]; then
                            FIX_HISTORY_STASH_SHA=$(git rev-parse -q refs/stash 2>/dev/null || true)
                            FIX_HISTORY_STASH_RESTORE_ON_EXIT=true
                            print_success "Changes stashed"
                        else
                            print_warning "No stash entry was created"
                            exit 1
                        fi
                    else
                        print_warning "Stash failed; continuing would risk losing changes"
                        exit 1
                    fi
                    ;;
                2)
                    print_info "Committing changes..."
                    local submodule_path
                    for submodule_path in "${GIT_STATUS_SUBMODULE_PATHS[@]}"; do
                        git reset -q HEAD -- "$submodule_path" 2>/dev/null || true
                    done
                    git add -- "${GIT_STATUS_STASHABLE_PATHS[@]}"
                    read -rp "Commit message: " commit_msg
                    git commit -m "${commit_msg:-Uncommitted changes before history fix}"
                    print_success "Changes committed"
                    ;;
                3)
                    print_info "Exiting. Run again when ready."
                    exit 0
                    ;;
                *)
                    print_error "Invalid choice"
                    exit 1
                    ;;
            esac
        fi
    fi

    if [[ "$skip_uncommitted_check" != "true" ]] && ! sync_history_remote; then
        print_error "History operation stopped because the current branch could not be synchronised safely"
        exit 1
    fi
}

# ============================================================================
# COMMIT HISTORY EXTRACTION
# ============================================================================

extract_commits() {
    local range="$1"
    local output_file="$2"

    print_info "Extracting commits from range: ${CYAN}$range${NC}"

    # Get commits in reverse order (oldest first)
    git log --format="%h|%ai|%an|%ae|%s" "$range" | tac >"$output_file"

    local commit_count
    commit_count=$(wc -l <"$output_file")
    print_info "Found ${CYAN}$commit_count${NC} commits"

    if [[ $commit_count -eq 0 ]]; then
        print_error "No commits found in range: $range"
        exit 1
    fi
}

display_commit_history() {
    local input_file="$1"

    echo -e "${BOLD}Current Commit History:${NC}\n"
    echo -e "  ${CYAN}#${NC}  ${CYAN}Hash${NC}      ${CYAN}Author${NC}          ${CYAN}Date${NC}                 ${CYAN}Subject${NC}"
    echo -e "  ${CYAN}──────────────────────────────────────────────────────────────────${NC}"

    local idx=0
    while IFS='|' read -r hash datetime author email subject; do
        idx=$((idx + 1))
        # Format: Date Time (remove seconds)
        datetime_short="${datetime% *}"
        author_short="${author:0:10}"
        subject_short="${subject:0:35}"
        printf "  ${CYAN}%2d${NC}  %7s  %-12s  %19s  %s\n" "$idx" "$hash" "$author_short" "$datetime_short" "$subject_short"
    done <"$input_file"
    echo ""
}

# ============================================================================
# INTERACTIVE EDITING
# ============================================================================

show_edit_menu() {
    echo -e "${BOLD}Editing Options:${NC}"
    echo -e "  ${CYAN}1)${NC} Edit commit message"
    echo -e "  ${CYAN}2)${NC} Change author date"
    echo -e "  ${CYAN}3)${NC} Change committer date"
    echo -e "  ${CYAN}4)${NC} Change both dates"
    echo -e "  ${CYAN}5)${NC} View full details"
    echo -e "  ${CYAN}6)${NC} Done with this commit"
    echo ""
}

edit_commit_message() {
    local current_subject="$1"

    echo -e "Current: ${CYAN}$current_subject${NC}"
    echo ""
    echo "New subject (or press Enter to keep):"
    read -rp "> " new_subject

    if [[ -n "$new_subject" ]]; then
        clean_commit_message_text "$new_subject"
    else
        echo "$current_subject"
    fi
}

edit_commit_date() {
    local current_date="$1"
    local date_type="$2"

    echo -e "Current $date_type: ${CYAN}$current_date${NC}"
    echo -e "Format: ${CYAN}YYYY-MM-DD HH:MM:SS +ZZZZ${NC}"
    echo "Example: 2025-12-17 14:30:00 +0100"
    echo ""
    echo "New $date_type (or press Enter to keep):"
    read -rp "> " new_date

    if [[ -n "$new_date" ]]; then
        # Validate date format
        if ! date -d "$new_date" &>/dev/null && ! date -jf "%Y-%m-%d %H:%M:%S %z" "$new_date" &>/dev/null; then
            print_warning "Invalid date format. Keeping original."
            echo "$current_date"
        else
            echo "$new_date"
        fi
    else
        echo "$current_date"
    fi
}

edit_single_commit() {
    local idx="$1"
    local hash="$2"
    local datetime="$3"
    local author="$4"
    local email="$5"
    local subject="$6"

    echo ""
    echo -e "${BOLD}${BLUE}╔════════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BOLD}${BLUE}║${NC}  Editing Commit ${CYAN}#$idx${NC}: ${CYAN}${hash:0:7}${NC}                                   ${BOLD}${BLUE}║${NC}"
    echo -e "${BOLD}${BLUE}╚════════════════════════════════════════════════════════════╝${NC}\n"

    echo -e "  ${CYAN}Hash:${NC}     $hash"
    echo -e "  ${CYAN}Author:${NC}   $author <$email>"
    echo -e "  ${CYAN}Date:${NC}     $datetime"
    echo -e "  ${CYAN}Subject:${NC}  $subject"
    echo ""

    local new_subject="$subject"
    local new_datetime="$datetime"

    local continue_editing=true
    while [[ "$continue_editing" == "true" ]]; do
        show_edit_menu
        read -rp "Choice [6]: " edit_choice

        case "${edit_choice:-6}" in
            1)
                new_subject=$(edit_commit_message "$new_subject")
                echo -e "${GREEN}✓${NC} Updated subject"
                ;;
            2)
                # Extract author date only (first datetime in git format)
                author_date="${datetime%% *}"
                author_time="${datetime#* }"
                new_author_datetime=$(edit_commit_date "$datetime" "author date")
                # Keep committer date as is for now
                new_datetime="$new_author_datetime"
                echo -e "${GREEN}✓${NC} Updated author date"
                ;;
            3)
                new_datetime=$(edit_commit_date "$datetime" "committer date")
                echo -e "${GREEN}✓${NC} Updated committer date"
                ;;
            4)
                new_datetime=$(edit_commit_date "$datetime" "both dates")
                echo -e "${GREEN}✓${NC} Updated dates"
                ;;
            5)
                echo -e "\n${BOLD}Full Commit Details:${NC}"
                echo -e "  Hash:           $hash"
                echo -e "  Author:         $author <$email>"
                echo -e "  DateTime:       $datetime"
                echo -e "  Subject:        $subject"
                echo ""
                ;;
            6)
                continue_editing=false
                ;;
            *)
                print_warning "Invalid choice"
                ;;
        esac
    done

    # Return modified values
    echo "$hash|$new_datetime|$author|$email|$new_subject"
}

# ============================================================================
# INTERACTIVE WORKFLOW
# ============================================================================

interactive_edit_mode() {
    local input_file="$1"
    local output_file="$2"

    >"$output_file"

    local idx=0
    while IFS='|' read -r hash datetime author email subject; do
        idx=$((idx + 1))

        display_commit_history "$input_file"
        echo -e "${BOLD}Edit this commit? [y/N]:${NC}"
        # Use /dev/tty (fd 3) for interactive prompts so loop stdin isn't consumed
        if read -u 3 -rp "  Commit #$idx (${hash:0:7}): " should_edit; then
            :
        else
            # Fallback to standard input
            read -rp "  Commit #$idx (${hash:0:7}): " should_edit
        fi

        if [[ "$should_edit" =~ ^[Yy] ]]; then
            local result
            result=$(edit_single_commit "$idx" "$hash" "$datetime" "$author" "$email" "$subject")
            echo "$result" >>"$output_file"
        else
            echo "$hash|$datetime|$author|$email|$subject" >>"$output_file"
        fi
    done <"$input_file"
}

# ============================================================================
# PREVIEW AND CONFIRMATION
# ============================================================================

show_changes_preview() {
    local original_file="$1"
    local modified_file="$2"

    echo -e "\n${BOLD}${YELLOW}Changes Summary:${NC}\n"

    local idx=0
    while IFS='|' read -r orig_hash orig_datetime orig_author orig_email orig_subject; do
        idx=$((idx + 1))
        read -r new_data < <(sed -n "${idx}p" "$modified_file")
        IFS='|' read -r new_hash new_datetime new_author new_email new_subject <<<"$new_data"

        if [[ "$orig_datetime" != "$new_datetime" ]] || [[ "$orig_subject" != "$new_subject" ]]; then
            echo -e "  ${CYAN}Commit #$idx${NC} (${orig_hash:0:7}):"

            if [[ "$orig_datetime" != "$new_datetime" ]]; then
                echo -e "    Date: ${RED}$orig_datetime${NC} → ${GREEN}$new_datetime${NC}"
            fi

            if [[ "$orig_subject" != "$new_subject" ]]; then
                echo -e "    Msg:  ${RED}${orig_subject:0:40}...${NC}"
                echo -e "       → ${GREEN}${new_subject:0:40}...${NC}"
            fi
            echo ""
        fi
    done <"$original_file"
}

confirm_changes() {
    [[ "${ASSUME_YES:-false}" == "true" ]] && return 0
    echo -e "${BOLD}${YELLOW}⚠️  WARNING: This operation will rewrite commit history!${NC}"
    echo ""
    echo -e "  This will modify:"
    echo -e "    • Commit messages"
    echo -e "    • Author and committer dates"
    echo ""
    echo -e "  After applying, will automatically:"
    echo -e "    ${CYAN}git push --force-with-lease${NC}"
    echo ""
    # Use interactive FD 3 when available to avoid reading from piped stdin
    if read -u 3 -rp "Continue? [y/N]: " confirm; then
        :
    else
        read -rp "Continue? [y/N]: " confirm
    fi
    [[ "$confirm" =~ ^[Yy] ]]
}

# ============================================================================
# COMMIT REWRITING
# ============================================================================

apply_changes() {
    local modified_file="$1"

    if [[ "$DRY_RUN" == "true" ]]; then
        echo ""
        print_info "${YELLOW}${BOLD}DRY RUN${NC} - Preview mode only. No commits will be rewritten."
        echo -e "  To apply these changes, run: ${CYAN}fix-history.sh --range $RANGE${NC}"
        echo ""
        return 0
    fi

    print_info "Applying changes..."

    # Get the base commit (oldest one to be rewritten + 1)
    local base_commit
    base_commit=$(git rev-list --max-parents=0 HEAD)

    local idx=0
    while IFS='|' read -r hash datetime author email subject; do
        idx=$((idx + 1))

        # Filter for this specific commit and update it
        git filter-branch --env-filter '
            if [ $GIT_COMMIT = '"\"$hash\""' ]; then
                export GIT_AUTHOR_DATE='"\"$datetime\""'
                export GIT_COMMITTER_DATE='"\"$datetime\""'
            fi
        ' --force -- --all 2>/dev/null || true

        print_debug "Updated commit $idx/$idx"
    done <"$modified_file"

    print_success "Changes applied!"
    print_info "To push to remote, run: ${CYAN}git push --force-with-lease${NC}"
}

# ============================================================================
# SUMMARY
# ============================================================================

show_summary() {
    print_header_success "History Fixed!"
    echo -e "${BOLD}Next Steps:${NC}"
    echo -e "  1. Review changes: ${CYAN}git log --oneline -10${NC}"
    echo -e "  2. Push to remote: ${CYAN}git push --force-with-lease${NC}"
    echo ""
}

# ============================================================================
# CLEANUP
# ============================================================================

cleanup() {
    rm -f "$TEMP_COMMITS" "$TEMP_OPERATIONS"
    if [[ "${FIX_HISTORY_STASH_RESTORE_ON_EXIT:-false}" == "true" ]]; then
        local current_stash_sha
        current_stash_sha=$(git rev-parse -q refs/stash 2>/dev/null || true)
        if [[ -n "${FIX_HISTORY_STASH_SHA:-}" && "$current_stash_sha" == "$FIX_HISTORY_STASH_SHA" ]]; then
            if ! git stash pop --quiet 2>/dev/null; then
                print_warning "Restoring pre-fix stash failed; run 'git stash pop' manually"
            else
                FIX_HISTORY_STASH_RESTORE_ON_EXIT=false
                FIX_HISTORY_STASH_SHA=""
                FIX_HISTORY_PUSH_SUCCEEDED=false
                FIX_HISTORY_PUSH_BRANCH=""
                FIX_HISTORY_BACKUP_TAG=""
                FIX_HISTORY_PRE_PUSH_HEAD=""
            fi
        else
            print_warning "Pre-fix stash chain changed; refusing to pop an unrelated stash"
        fi
    fi
}

rollback_on_cancel() {
    if [[ "${FIX_HISTORY_PUSH_SUCCEEDED:-false}" == "true" ]]; then
        print_error "Script interrupted after a successful force-push - automatic rollback disabled"
        local _restore_branch="${FIX_HISTORY_PUSH_BRANCH:-$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo main)}"
        local _restore_tag="${FIX_HISTORY_BACKUP_TAG:-}"
        if [[ -n "$_restore_tag" ]]; then
            print_info "One-shot restore command:"
            echo "  git fetch origin \"refs/tags/${_restore_tag}\" && git reset --hard \"refs/tags/${_restore_tag}\" && git push --force-with-lease origin \"${_restore_branch}\""
        elif [[ -n "${FIX_HISTORY_PRE_PUSH_HEAD:-}" ]]; then
            print_info "One-shot restore command:"
            echo "  git reset --hard \"${FIX_HISTORY_PRE_PUSH_HEAD}\" && git push --force-with-lease origin \"${_restore_branch}\""
        elif [[ -n "${TEMP_BACKUP:-}" && -f "$TEMP_BACKUP" ]]; then
            print_info "Restore this operation from its bundle with:"
            echo "  dc-fix --restore \"${TEMP_BACKUP}\""
        fi
        exit 130
    fi

    print_error "Script interrupted - rolling back to backup..."
    FIX_HISTORY_STASH_RESTORE_ON_EXIT=false

    if [[ -n "${TEMP_BACKUP:-}" && -f "$TEMP_BACKUP" ]]; then
        print_info "Restoring from backup: $TEMP_BACKUP"
        git bundle unbundle "$TEMP_BACKUP" || true
        local _cur_branch
        _cur_branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "main")
        git_reset_hard_preserving_submodules "origin/${_cur_branch}" 2>/dev/null \
            || git_reset_hard_preserving_submodules HEAD >/dev/null 2>&1 || true
        print_success "Rolled back to pre-operation state"
    else
        print_warning "No operation backup was created; object quarantine and ref repair changes may remain"
    fi

    exit 1
}

trap cleanup EXIT
trap rollback_on_cancel INT TERM

# ============================================================================
# AMEND MODE - CAPTURE ALL DATES, AMEND ONE COMMIT, RECREATE HISTORY
# ============================================================================
# Date capture functions moved to lib/git/dates.sh:
#   capture_all_dates(), capture_dates_for_range()
# Amend functions moved to lib/git/amend.sh:
#   backup_repo(), amend_single_commit(), amend_mode()
# Date-restore + reconstruction moved to lib/git/reconstruct.sh:
#   recreate_history_with_dates(), try_reconstruct_with_strategies(),
#   show_reconstruction_state(), prompt_override_same_branch(),
#   reconstruct_history_without_commit()

# ---------------------------------------------------------------------------
# Note: sign_preserved_topology_branch() and atomic_preserve_range_to_branch()
# moved to lib/git/topology.sh

# apply_dates_from_preserve_map() moved to lib/git/dates.sh

# ---------------------------------------------------------------------------
# Drop a single commit (non-last) from history using rebase -i
# ---------------------------------------------------------------------------

# Conflict resolution functions moved to lib/git/rewrite.sh:
#   auto_add_conflicted_files(), auto_resolve_all_conflicts()

# Drop / push moved to lib/git/drop.sh:
#   prompt_and_push_branch(), drop_single_commit()

# ---------------------------------------------------------------------------
# Harness functions moved to lib/git/harness.sh:
#   harness_post_checks(), harness_finish_success(), harness_restore_backup(), harness_run()
# ---------------------------------------------------------------------------

# Restore moved to lib/git/restore.sh:
#   list_restore_candidates(), restore_candidate(), list_backups_and_restore()

# harness_run() moved to lib/git/harness.sh
# blossom_mode() and helpers moved to lib/git/blossom.sh

# Cleanup function: removes tmp and backup branches/tags at end of run
cleanup_tmp_and_backup_refs() {
    # Delegate to shared library (uses fd 3 for input)
    cleanup_tmp_backup_refs 3

    # Cleanup merged branches if flag is set
    if [[ "$CLEANUP_MERGED" == "true" ]]; then
        cleanup_merged_branches_interactive 3
    fi
}

# Scan all sub-repos, show consolidated ref list, confirm once, then delete.
# Called when BATCH_MODE=true && CLEANUP_ONLY=true.
run_batch_cleanup() {
    _ensure_filter_config

    local -a repos=()
    while IFS= read -r gitdir; do
        local _r
        _r=$(dirname "$gitdir")
        _repo_filter "$_r" "$BATCH_ONLINE" || continue
        repos+=("$_r")
    done < <(find . -name .git -not -path './.git' \
        -not -path '*/node_modules/*' -not -path '*/.bak/*' \
        -not -path '*/vendor/*' \
        -not -path '*/test-repo/*' | sort)

    if [[ ${#repos[@]} -eq 0 ]]; then
        print_warning "--batch --only-cleanup: no sub-repos found under $(pwd)"
        return 0
    fi

    print_info "Scanning ${#repos[@]} repo(s) for temporary and backup refs..."
    echo ""

    # First pass: collect refs into temp files so we can show a summary before confirming.
    local tmp_dir
    tmp_dir=$(mktemp -d)
    local total_refs=0

    for _repo in "${repos[@]}"; do
        pushd "$_repo" >/dev/null || continue
        local lt lb rt rb
        lt=$(get_tmp_backup_tags)
        lb=$(get_tmp_backup_branches)
        rt=$(get_remote_tmp_backup_tags)
        rb=$(get_remote_tmp_backup_branches)
        local n=$(($(count_lines "$lt") + $(count_lines "$lb") + $(count_lines "$rt") + $(count_lines "$rb")))
        if [[ $n -gt 0 ]]; then
            local key
            key=$(printf '%s' "$_repo" | md5sum | cut -c1-16)
            printf '%s' "$lt" >"$tmp_dir/${key}.lt"
            printf '%s' "$lb" >"$tmp_dir/${key}.lb"
            printf '%s' "$rt" >"$tmp_dir/${key}.rt"
            printf '%s' "$rb" >"$tmp_dir/${key}.rb"
            printf '%s' "$_repo" >"$tmp_dir/${key}.path"
            total_refs=$((total_refs + n))
            print_info "  $_repo (${n} ref(s))"
            [[ -n "$lt" ]] && echo "$lt" | sed 's/^/    local tag:     /'
            [[ -n "$lb" ]] && echo "$lb" | sed 's/^/    local branch:  /'
            [[ -n "$rt" ]] && echo "$rt" | sed 's/^/    remote tag:    /'
            [[ -n "$rb" ]] && echo "$rb" | sed 's/^/    remote branch: /'
        fi
        popd >/dev/null || true
    done

    if [[ $total_refs -eq 0 ]]; then
        print_success "No temporary or backup refs found across ${#repos[@]} repo(s)"
        rm -rf "$tmp_dir"
        return 0
    fi

    echo ""
    local do_delete=false
    if [[ "${ASSUME_YES:-false}" == "true" ]]; then
        do_delete=true
        print_info "Auto-confirming deletion of ${total_refs} ref(s) (--yes / --batch)"
    else
        if read -u 3 -rp "Delete all ${total_refs} ref(s) across ${#repos[@]} repo(s)? [y/N]: " _bk 2>/dev/null \
            || read -rp "Delete all ${total_refs} ref(s) across ${#repos[@]} repo(s)? [y/N]: " _bk; then
            [[ "$_bk" =~ ^[Yy] ]] && do_delete=true
        fi
    fi

    if [[ "$do_delete" == "false" ]]; then
        print_info "Cancelled"
        rm -rf "$tmp_dir"
        return 0
    fi

    local cleaned_repos=0
    for key_path in "$tmp_dir"/*.path; do
        [[ -f "$key_path" ]] || continue
        local base="${key_path%.path}"
        base="${base##*/}"
        local repo_path
        repo_path=$(cat "$key_path")
        pushd "$repo_path" >/dev/null || continue
        delete_local_tags "$(cat "$tmp_dir/${base}.lt" 2>/dev/null || true)"
        delete_local_branches "$(cat "$tmp_dir/${base}.lb" 2>/dev/null || true)"
        delete_remote_tags "$(cat "$tmp_dir/${base}.rt" 2>/dev/null || true)"
        delete_remote_branches "$(cat "$tmp_dir/${base}.rb" 2>/dev/null || true)"
        print_success "  Cleaned: $repo_path"
        ((cleaned_repos++)) || true
        popd >/dev/null || true
    done

    rm -rf "$tmp_dir"
    echo ""
    print_success "Batch cleanup: ${total_refs} ref(s) deleted across ${cleaned_repos} repo(s)"
}

# Dedup then sign N commits from HEAD in one shot.
full_fix_mode() {
    local depth="$FULL_FIX_DEPTH"
    # Honour --range HEAD=N / HEAD~N when used alongside --full-fix.
    if [[ "$RANGE" =~ ^HEAD~([0-9]+)(\.\. HEAD)?$ || "$RANGE" =~ ^HEAD~([0-9]+)$ ]]; then
        depth="${BASH_REMATCH[1]}"
    fi

    if [[ "$BATCH_MODE" == "true" ]]; then
        # Cache the filtered repo list so repeated test runs skip the slow find+filter pass.
        local _cache_file
        _cache_file="$(_batch_tracker_dir)/repo-cache-$(printf '%s' "$(pwd)" | md5sum | cut -c1-8).txt"
        local _today
        _today=$(date +%Y%m%d)
        local -a repos=()
        if [[ "$BATCH_REFRESH_CACHE" != "true" && -f "$_cache_file" ]] \
            && grep -q "^# scan-date ${_today}" "$_cache_file" 2>/dev/null; then
            print_info "Using cached repo list (--refresh-cache to rescan)"
            while IFS= read -r _line; do
                [[ "$_line" == \#* || -z "$_line" ]] && continue
                repos+=("$_line")
            done <"$_cache_file"
        else
            local -a _all=()
            while IFS= read -r gitdir; do
                _all+=("$(dirname "$gitdir")")
            done < <(find . -name .git -not -path './.git' \
                -not -path '*/node_modules/*' -not -path '*/.bak/*' \
                -not -path '*/vendor/*' \
                -not -path '*/test-repo/*' | sort)
            _ensure_filter_config
            for _r in "${_all[@]}"; do
                _repo_filter "$_r" "$BATCH_ONLINE" || continue
                repos+=("$_r")
            done
            {
                echo "# scan-date ${_today} dir=$(pwd)"
                printf '%s\n' "${repos[@]}"
            } >"$_cache_file"
        fi

        if [[ ${#repos[@]} -eq 0 ]]; then
            print_warning "--batch: no sub-repos found under $(pwd)"
            return 0
        fi

        print_info "Batch full-fix: ${#repos[@]} repo(s), depth ${depth}"
        # Always show this prompt — even with -y, so the user knows all confirmations are suppressed.
        echo -e "${BOLD}${YELLOW}⚠️  Batch full-fix will dedup + GPG-sign in ${#repos[@]} repositories.${NC}"
        if [[ "$ASSUME_YES" == "true" ]]; then
            echo -e "   ${BOLD}-y is active: every confirmation in every repo will be auto-confirmed.${NC}"
            read -rp "   Press Enter to proceed or Ctrl+C to abort: " _
        else
            read -rp "Proceed with all repos? [Y/n]: " _batchok
            [[ ! "${_batchok:-y}" =~ ^[Nn] ]] || {
                print_info "Batch cancelled"
                return 0
            }
            ASSUME_YES=true
        fi
        # Initialise batch tracker; first run of the day creates it, later runs only append new repos.
        local _tracker
        _tracker=$(batch_restore_tracker_path)
        # Stamp the batch root directory once so diagnose/restore can resolve relative paths.
        grep -q '^# BATCH_DIR=' "$_tracker" 2>/dev/null || echo "# BATCH_DIR=$(pwd)" >>"$_tracker"
        print_info "Batch tracker (restore with: dc-fix --batch-restore '$_tracker')"
        local _orig_dir="$PWD"
        for _repo in "${repos[@]}"; do
            local _orig_branch _orig_commit
            _orig_branch=$(git -C "$_repo" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
            _orig_commit=$(git -C "$_repo" rev-parse HEAD 2>/dev/null || echo "")
            print_info "Repo: $_repo"
            pushd "$_repo" >/dev/null || {
                print_warning "Cannot enter $_repo"
                continue
            }
            _full_fix_single "$depth"
            popd >/dev/null || true
            local _btag
            _btag=$(git -C "$_repo" tag -l 'backup/*' --sort=-creatordate 2>/dev/null | head -1 || echo "")
            batch_restore_record "$_tracker" "$_repo" "$_orig_branch" "$_orig_commit" "$_btag"
        done
        cd "$_orig_dir" || true
        echo -e "\n${BOLD}Batch restore: ${CYAN}dc-fix --batch-restore '$_tracker'${NC}"
        return 0
    fi

    print_header "Dev-Control Full Fix"
    check_git_repo
    _full_fix_single "$depth"
}

# Re-anchor release/latest tags orphaned by a sign run.
# Safe discriminator: sign preserves author dates; a squash-dropped commit's subject match in the new history will have a different date (>60s off), so we skip those and only re-anchor genuine sign-orphaned tags.
_reanchor_after_sign() {
    local repo="${1:-.}"
    local -a rel_tags
    mapfile -t rel_tags < <(git -C "$repo" tag -l 'v*' 'latest' 2>/dev/null | sort -V)
    local anchored=0
    for _tag in "${rel_tags[@]}"; do
        local _tc
        _tc=$(git -C "$repo" rev-parse "${_tag}^{}" 2>/dev/null || echo "")
        [[ -z "$_tc" ]] && continue
        if git -C "$repo" merge-base --is-ancestor "$_tc" HEAD 2>/dev/null; then continue; fi
        local _eq
        _eq=$(find_equivalent_commit "$_tc" "$repo")
        [[ -z "$_eq" ]] && continue
        local _ot _nt _d
        _ot=$(git -C "$repo" log -1 --format="%at" "$_tc" 2>/dev/null || echo "0")
        _nt=$(git -C "$repo" log -1 --format="%at" "$_eq" 2>/dev/null || echo "1")
        _d=$((_ot - _nt))
        ((_d < 0)) && _d=$((-_d))
        ((_d > 60)) && continue
        local _em
        _em=$(git -C "$repo" log -1 --format="%s" "$_eq" 2>/dev/null)
        print_info "  Re-anchoring $_tag \u2192 ${_eq:0:8} ($_em)"
        git -C "$repo" tag -d "$_tag" 2>/dev/null || true
        git -C "$repo" -c gpg.program=gpg tag -s "$_tag" \
            -m "Re-anchored to rewritten history" "$_eq" 2>/dev/null \
            || git -C "$repo" tag -f "$_tag" "$_eq"
        git -C "$repo" push --force origin "refs/tags/$_tag" 2>/dev/null \
            || print_warning "  Push failed for $_tag"
        ((anchored++)) || true
    done
    ((anchored > 0)) && print_info "  Re-anchored $anchored release tag(s)" || true
}

# Run one dedup+sign cycle in the current repo (called from full_fix_mode).
_full_fix_single() {
    local depth="${1:-$FULL_FIX_DEPTH}"

    # Reset per-repo globals that sign.sh sets — prevent bleed-through between batch iterations.
    PRESERVE_TOPOLOGY=false
    SIGNATURES_ALREADY_APPLIED=""
    ORIGINAL_BRANCH=""

    # Skip detached-HEAD checkouts (build deps checked out by CMake etc.).
    local _cur_branch
    _cur_branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
    if [[ "$_cur_branch" == "HEAD" ]]; then
        print_info "Detached HEAD — skipping"
        return 0
    fi

    # Pre-stash once here so neither dedup nor sign double-stash.
    # If stash fails (e.g. symlink-path issue like .bak/) skip the repo cleanly.
    # Use `if !` to prevent set -e from firing on stash failure.
    local _ff_stashed=false _stash_err _stash_sha=""
    local _stash_count_before
    _stash_count_before=$(git stash list --format='%H' 2>/dev/null | wc -l | tr -d ' ')
    git_collect_status_change_paths
    git_status_report_submodules
    if [[ ${#GIT_STATUS_STASHABLE_PATHS[@]} -gt 0 ]]; then
        if ! _stash_err=$(git stash push --include-untracked -m "Pre-fix-history stash" -- "${GIT_STATUS_STASHABLE_PATHS[@]}" 2>&1); then
            print_warning "$(basename "$PWD"): stash failed (${_stash_err##*error: }) — skipping repo"
            return 0
        fi
        local _stash_count_after
        _stash_count_after=$(git stash list --format='%H' 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$_stash_count_after" -le "$_stash_count_before" ]]; then
            print_warning "$(basename "$PWD"): stash entry was not created — skipping repo"
            return 0
        fi
        _stash_sha=$(git rev-parse -q refs/stash 2>/dev/null || true)
        _ff_stashed=true
        print_info "Stashed uncommitted changes"
    fi

    # Clamp depth: HEAD~N fails when N >= first-parent chain length.
    local _total
    _total=$(git rev-list --count --first-parent HEAD 2>/dev/null || echo 0)
    local _max_depth=$((_total > 0 ? _total - 1 : 0))
    [[ "$_max_depth" -lt "$depth" ]] && depth="$_max_depth"
    if [[ "$depth" -eq 0 ]]; then
        print_info "Repo has 0 or 1 commit — skipping"
        if [[ "$_ff_stashed" == "true" ]]; then
            local _current_stash_sha
            _current_stash_sha=$(git rev-parse -q refs/stash 2>/dev/null || true)
            if [[ -n "$_stash_sha" && "$_current_stash_sha" == "$_stash_sha" ]]; then
                git stash pop --quiet 2>/dev/null || print_warning "Stash pop failed in $(basename "$PWD") — run: git stash pop"
            else
                print_warning "Stash chain changed in $(basename "$PWD") — refusing to pop another stash"
            fi
        fi
        return 0
    fi

    # Clear shared dates file so stale data from a previous repo can't bleed in.
    >"$TEMP_ALL_DATES" 2>/dev/null || true

    if [[ "$ASSUME_YES" != "true" ]] && [[ -t 0 ]]; then
        if read -u 3 -rp "Commits from HEAD to process [${depth}]: " _d 2>/dev/null; then :; else read -rp "Commits from HEAD to process [${depth}]: " _d; fi
        [[ -n "$_d" && "$_d" =~ ^[0-9]+$ ]] && depth="$_d"
    fi

    RANGE="HEAD~${depth}..HEAD"
    print_info "Range: last ${depth} commits"

    # Single up-front confirmation; ASSUME_YES=true prevents sub-mode re-prompts.
    if [[ "$ASSUME_YES" != "true" ]]; then
        echo -e "${BOLD}${YELLOW}⚠️  Full-fix will dedup then GPG-sign the last ${depth} commits.${NC}"
        if read -u 3 -rp "Continue? [y/N]: " _fc 2>/dev/null; then :; else read -rp "Continue? [y/N]: " _fc; fi
        [[ "$_fc" =~ ^[Yy] ]] || {
            print_info "Cancelled"
            return 0
        }
        ASSUME_YES=true
    fi

    # Step 1: dedup — subshell so its exit calls do not abort full_fix.
    # Conservative: only squash chore:/chore( subjects, never user commits.
    print_step "1/2 Deduplicating..."
    DEDUP_MODE=true
    DEDUP_CONSERVATIVE=true
    # Nest mode collapses non-adjacent chore duplicates too; conservative filter keeps user commits safe.
    local _save_times="$DEDUP_TIMES"
    DEDUP_TIMES=5
    (deduplicate_mode) || true
    DEDUP_MODE=false
    DEDUP_CONSERVATIVE=false
    DEDUP_TIMES="$_save_times"

    # Dedup may have shrunk history; re-clamp depth so the sign range stays valid.
    # Otherwise HEAD~${depth}..HEAD can fall off the root, git log errors, the unsigned count reads 0 and the sign step is silently skipped.
    _total=$(git rev-list --count --first-parent HEAD 2>/dev/null || echo 0)
    _max_depth=$((_total > 0 ? _total - 1 : 0))
    [[ "$depth" -gt "$_max_depth" ]] && depth="$_max_depth"
    RANGE="HEAD~${depth}..HEAD"

    # Step 2: sign — only when unsigned commits exist (idempotent)
    local _unsigned
    _unsigned=$(git log --format="%G?" "$RANGE" 2>/dev/null | grep -c '^[NE]$' 2>/dev/null || true)
    if [[ "${_unsigned:-0}" -eq 0 ]]; then
        print_info "2/2 All commits already signed — skipping sign step"
    else
        print_step "2/2 Signing ${_unsigned} unsigned commit(s)..."
        SIGN_MODE=true
        sign_mode || true
        SIGN_MODE=false
    fi

    # Step 3: re-anchor release tags orphaned by signing (skips squash-dropped tags via date check)
    _reanchor_after_sign "."

    # Pop pre-stash (do this after all operations, even on skip paths above).
    if [[ "$_ff_stashed" == "true" ]]; then
        local _current_stash_sha
        _current_stash_sha=$(git rev-parse -q refs/stash 2>/dev/null || true)
        if [[ -n "$_stash_sha" && "$_current_stash_sha" == "$_stash_sha" ]]; then
            if ! git stash pop --quiet 2>/dev/null; then
                print_warning "Stash pop failed in $(basename "$PWD") — run: git stash pop"
            fi
        else
            print_warning "Stash chain changed in $(basename "$PWD") — refusing to pop another stash"
        fi
    fi
}

clean_commits_mode() {
    print_header "Clean Commit Messages"
    check_git_repo

    normalize_history_range
    if [[ -z "$RANGE" ]]; then
        print_error "No commit range selected"
        return 1
    fi

    local -a commits=()
    if [[ "$RANGE" == "--root" ]]; then
        mapfile -t commits < <(git rev-list --reverse HEAD)
    else
        mapfile -t commits < <(git rev-list --reverse "$RANGE")
    fi
    if [[ ${#commits[@]} -eq 0 ]]; then
        print_info "No commits found in range: $RANGE"
        return 0
    fi

    local range_tip
    if [[ "$RANGE" == "--root" ]]; then
        range_tip=$(git rev-parse HEAD)
    else
        range_tip=$(git rev-list -1 "$RANGE" 2>/dev/null || true)
    fi
    if [[ -n "$range_tip" && "$range_tip" != "$(git rev-parse HEAD)" ]]; then
        print_error "--cc/--clean-commits requires a range ending at HEAD; got range tip ${range_tip:0:7}"
        return 1
    fi

    git_collect_status_change_paths
    git_status_report_submodules
    if [[ ${#GIT_STATUS_STASHABLE_PATHS[@]} -gt 0 ]]; then
        print_error "Working tree has stashable changes; clean or stash them before cleaning commit messages"
        return 1
    fi

    local -a changed_commits=()
    local c original cleaned
    for c in "${commits[@]}"; do
        original=$(git show -s --format=%B "$c")
        cleaned=$(clean_commit_message_text "$original")
        if [[ "$cleaned" != "$original" ]]; then
            changed_commits+=("$c")
        fi
    done

    if [[ ${#changed_commits[@]} -eq 0 ]]; then
        print_success "No duplicate commit message lines found in range: $RANGE"
        return 0
    fi

    echo -e "${BOLD}Commit-message cleanup preview:${NC}"
    for c in "${changed_commits[@]}"; do
        echo -e "  ${CYAN}${c:0:7}${NC} $(git show -s --format=%s "$c")"
    done
    echo ""
    print_info "Changed commits: ${CYAN}${#changed_commits[@]}${NC}; commit count and topology will be preserved"

    if [[ "$DRY_RUN" == "true" ]]; then
        print_info "${YELLOW}${BOLD}DRY RUN${NC} - no commits will be rewritten"
        return 0
    fi

    if [[ "${HARNESS_MODE:-false}" == "true" ]]; then
        print_info "Harness mode: auto-confirming commit-message cleanup"
    elif ! confirm_changes; then
        print_info "Cancelled - no commits modified"
        return 0
    fi

    if ! backup_repo; then
        print_error "Cannot continue without a verified backup"
        return 1
    fi

    local original_branch
    original_branch=$(git rev-parse --abbrev-ref HEAD)
    local old_tip
    old_tip=$(git rev-parse HEAD)
    local oldest="${commits[0]}"
    local base
    base=$(git rev-parse --verify --quiet "${oldest}^" 2>/dev/null || true)

    declare -A sha_map
    local new_tip="" new_parent="$base"
    for c in "${commits[@]}"; do
        local tree author_name author_email author_date committer_name committer_email committer_date original_message cleaned_message
        tree=$(git rev-parse "${c}^{tree}")
        author_name=$(git show -s --format='%an' "$c")
        author_email=$(git show -s --format='%ae' "$c")
        author_date=$(git show -s --format='%aI' "$c")
        committer_name=$(git show -s --format='%cn' "$c")
        committer_email=$(git show -s --format='%ce' "$c")
        committer_date=$(git show -s --format='%cI' "$c")
        original_message=$(git show -s --format=%B "$c")
        cleaned_message=$(clean_commit_message_text "$original_message")

        local parent_line p parent_changed=false
        local -a parent_args=()
        parent_line=$(git rev-list --parents -n 1 "$c")
        read -r -a parent_words <<<"$parent_line"
        for p in "${parent_words[@]:1}"; do
            if [[ -n "${sha_map[$p]:-}" ]]; then
                parent_args+=("-p" "${sha_map[$p]}")
                [[ "${sha_map[$p]}" != "$p" ]] && parent_changed=true
            else
                parent_args+=("-p" "$p")
            fi
        done

        if [[ "$cleaned_message" == "$original_message" && "$parent_changed" == "false" ]]; then
            sha_map["$c"]="$c"
            new_tip="$c"
            continue
        fi

        local message_file
        message_file=$(mktemp)
        printf '%s\n' "$cleaned_message" >"$message_file"
        local new_sha
        new_sha=$(
            GIT_AUTHOR_NAME="$author_name" GIT_AUTHOR_EMAIL="$author_email" GIT_AUTHOR_DATE="$author_date" \
                GIT_COMMITTER_NAME="$committer_name" GIT_COMMITTER_EMAIL="$committer_email" GIT_COMMITTER_DATE="$committer_date" \
                git commit-tree -F "$message_file" "${parent_args[@]}" "$tree"
        ) || {
            rm -f "$message_file"
            print_error "Failed to recreate commit ${c:0:7}"
            git_reset_hard_preserving_submodules "$old_tip" >/dev/null 2>&1 || true
            return 1
        }
        rm -f "$message_file"
        sha_map["$c"]="$new_sha"
        new_tip="$new_sha"
        new_parent="$new_sha"
    done

    if [[ -z "$new_tip" ]]; then
        print_error "Commit-message cleanup produced no new tip"
        return 1
    fi

    if ! git update-ref "refs/heads/$original_branch" "$new_tip" "$old_tip"; then
        print_error "Could not update $original_branch to the cleaned history"
        return 1
    fi
    git_reset_hard_preserving_submodules "$new_tip"

    print_success "Cleaned commit messages in ${#changed_commits[@]} commit(s); commit count and topology preserved"

    if git remote get-url origin >/dev/null 2>&1; then
        if prompt_and_push_branch "$original_branch"; then
            print_success "Cleaned history push completed"
        else
            print_warning "Cleaned history remains local; push it manually"
        fi
    else
        print_info "No origin remote configured; cleaned history remains local"
    fi

    if [[ "${NO_CLEANUP:-false}" != "true" ]]; then
        cleanup_tmp_and_backup_refs 2>/dev/null || true
    fi
}

main() {
    print_header "Dev-Control History Fixer"
    parse_args "$@"

    # If cleanup-only mode, run cleanup and exit
    if [[ "$CLEANUP_ONLY" == "true" ]]; then
        if [[ "$BATCH_MODE" == "true" ]]; then
            run_batch_cleanup
        else
            check_git_repo true # Skip uncommitted changes check - not needed for cleanup
            cleanup_tmp_and_backup_refs
        fi
        exit 0
    fi

    # Handle reconcile mode — working-tree hygiene (submodules + templates + stash + push).
    # Operates on the dirty tree directly, so skip the uncommitted-changes gate.
    if [[ "$RECONCILE_MODE" == "true" ]]; then
        check_git_repo true
        reconcile_working_tree
        exit $?
    fi

    # Every destructive history subflow shares this repository-integrity gate.
    # -y/--force-repair and ASSUME_YES/--force auto-confirm object recovery.
    # Dry-run and cleanup-only modes never repair or rewrite object databases.
    if [[ "$DRY_RUN" != "true" && "$CLEANUP_ONLY" != "true" ]]; then
        check_git_repo true
        if ! check_backup_object_integrity; then
            print_error "Cannot continue without verified repository objects"
            exit 1
        fi
    fi

    # Capture the branch tip before any rewrite starts. The shared push helper can use this as the manual one-shot rollback target if no backup tag exists.
    FIX_HISTORY_PRE_PUSH_HEAD=$(git rev-parse HEAD 2>/dev/null || true)

    # Replace/excise and displace mode default to the whole history when no explicit --range was given (the common "replace or remove a string/file everywhere" case), before RANGE is normalised below.
    if [[ ("$REPLACE_MODE" == "true" || "$DISPLACE_MODE" == "true") && "$RANGE_EXPLICIT" != "true" ]]; then
        RANGE="HEAD=all"
    fi

    # Normalise RANGE syntax EARLY: support 'HEAD=all' and 'HEAD=N' forms
    # This must happen before any function (like sign_mode) uses RANGE
    if [[ -n "$RANGE" ]]; then
        # If user used HEAD=all or HEAD~all (case-insensitive), map to full history
        if [[ "${RANGE,,}" =~ ^head[=~]all$ ]]; then
            ROOT_COMMIT=$(git rev-list --max-parents=0 HEAD 2>/dev/null || true)
            if [[ -n "$ROOT_COMMIT" ]]; then
                RANGE="$ROOT_COMMIT..HEAD"
                print_info "Normalised RANGE to full history: $RANGE"
            fi
        else
            # Convert HEAD=N (digits) to HEAD~N to preserve existing behaviour
            if [[ "$RANGE" =~ ^HEAD=([0-9]+)$ ]]; then
                RANGE="HEAD~${BASH_REMATCH[1]}"
            fi

            normalize_history_range
        fi
    fi

    if [[ "$CLEAN_COMMITS_MODE" == "true" ]]; then
        if [[ "$BATCH_MODE" == "true" ]]; then
            print_error "--cc/--clean-commits is currently a single-repository operation"
            exit 1
        fi
        if [[ "$DEDUP_MODE" == "true" || "$FULL_FIX_MODE" == "true" || "$COMBINE_MODE" == "true"
            || "$SIGN_MODE" == "true" || "$REAUTHOR_MODE" == "true" || "$AMEND_MODE" == "true"
            || "$BLOSSOM_MODE" == "true" || "$RESTORE_MODE" == "true" || "$RECONCILE_MODE" == "true"
            || ${#DROP_COMMITS[@]} -gt 0 ]]; then
            print_error "--cc/--clean-commits is standalone and cannot be combined with dedup, sign, reauthor, combine, drop, amend, blossom, full-fix, reconcile or restore"
            exit 1
        fi
        clean_commits_mode
        exit $?
    fi

    # Handle diagnose mode — detect orphaned tags, lost commits after history rewrite
    if [[ "$DIAGNOSE_MODE" == "true" ]]; then
        local _fix_args=()
        [[ "$DIAGNOSE_FIX" == "true" ]] && _fix_args+=(--fix)
        [[ "$DRY_RUN" == "true" ]] && _fix_args+=(--dry-run)
        [[ "$BATCH_ONLINE" == "false" ]] && _fix_args+=(--offline)
        if [[ "$BATCH_MODE" == "true" ]]; then
            diagnose_batch "${RESTORE_ARG:-}" "${_fix_args[@]}"
        else
            diagnose_repo "." "${_fix_args[@]}"
        fi
        exit 0
    fi

    # Handle restore mode
    if [[ "$RESTORE_MODE" == "true" ]]; then
        # Batch restore: iterate over all repos recorded in today's (or specified) tracker.
        if [[ "$BATCH_MODE" == "true" ]]; then
            batch_restore_all "${RESTORE_ARG:-$(batch_restore_tracker_path)}"
            exit 0
        fi
        if [[ -n "$RESTORE_ARG" ]]; then
            print_info "RESTORE_ARG provided: $RESTORE_ARG"
            # If it's a bundle file path
            if [[ -f "$RESTORE_ARG" ]]; then
                print_info "Bundle file detected: $RESTORE_ARG"
                echo "Available refs in bundle:" && git bundle list-heads "$RESTORE_ARG" || true
                list_backups_and_restore
                exit 0
            fi

            sync_history_remote

            if resolve_backup_restore_ref "$RESTORE_ARG"; then
                TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
                local_name="${RESTORE_RESOLVED_REF#refs/tags/}"
                local_name="${local_name#refs/heads/}"
                local_name="${local_name#backup/}"
                local_name="${local_name//\//-}"
                local_restore="restore/${local_name}-${TIMESTAMP}"
                TARGET_BRANCH="${RESTORE_RESOLVED_TARGET:-$(git rev-parse --abbrev-ref HEAD)}"

                if [[ "$DRY_RUN" == "true" ]]; then
                    print_info "DRY-RUN: would create restore branch: $local_restore from $RESTORE_RESOLVED_REF"
                    echo "Top $RESTORE_LIST_N commits on $RESTORE_RESOLVED_REF:"
                    git --no-pager log --oneline "$RESTORE_RESOLVED_REF" -n "$RESTORE_LIST_N"
                    print_info "DRY-RUN: would reset $TARGET_BRANCH to $RESTORE_RESOLVED_REF"
                else
                    git branch -f "$local_restore" "$RESTORE_RESOLVED_REF" || {
                        print_error "Failed to create restore branch from $RESTORE_RESOLVED_REF"
                        exit 1
                    }
                    git push -u origin "$local_restore" || print_warning "Failed to push restore branch"
                    print_success "Created restore branch: $local_restore"
                    echo "Top $RESTORE_LIST_N commits on $local_restore:"
                    git --no-pager log --oneline "$local_restore" -n "$RESTORE_LIST_N"

                    CONFIRM_RESET=""
                    if [[ "$RESTORE_AUTO" == "true" || "$ASSUME_YES" == "true" ]]; then
                        CONFIRM_RESET="y"
                    elif [[ -t 3 ]]; then
                        read -u 3 -rp "Reset ${TARGET_BRANCH} to $RESTORE_RESOLVED_REF and force-push? [y/N]: " CONFIRM_RESET || true
                    else
                        print_warning "Non-interactive restore needs --restore-auto or -y to reset $TARGET_BRANCH"
                    fi

                    if [[ "$CONFIRM_RESET" =~ ^[Yy] ]]; then
                        TAG="backup/${TARGET_BRANCH//\//-}-pre-restore-${TIMESTAMP}"
                        git tag -f "$TAG" "refs/heads/$TARGET_BRANCH" 2>/dev/null || true
                        git push origin "refs/tags/$TAG" >/dev/null 2>&1 || true
                        git checkout "$TARGET_BRANCH" || git checkout -b "$TARGET_BRANCH"
                        git_reset_hard_preserving_submodules "$RESTORE_RESOLVED_REF"
                        if git push --force-with-lease origin "$TARGET_BRANCH"; then
                            print_success "$TARGET_BRANCH reset to $RESTORE_RESOLVED_REF and pushed"
                            if declare -F mark_fix_history_push_succeeded >/dev/null 2>&1; then
                                mark_fix_history_push_succeeded "$TARGET_BRANCH" "$TAG"
                            fi
                        else
                            print_error "Failed to push $TARGET_BRANCH to origin"
                            exit 1
                        fi
                    else
                        print_info "Reset cancelled. Restore branch remains: $local_restore"
                    fi
                fi
                exit 0
            fi

            # If it's a tag or local ref
            if git rev-parse --verify --quiet "$RESTORE_ARG" >/dev/null; then
                print_info "Found tag/local ref: $RESTORE_ARG - creating restore branch"
                TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
                local_restore="restore/${RESTORE_ARG}-${TIMESTAMP}"
                if [[ "$DRY_RUN" == "true" ]]; then
                    print_info "DRY-RUN: would create local restore branch: $local_restore from $RESTORE_ARG"
                    echo "Top $RESTORE_LIST_N commits on $RESTORE_ARG:" && git --no-pager log --oneline "$RESTORE_ARG" -n "$RESTORE_LIST_N"
                else
                    git branch -f "$local_restore" "$RESTORE_ARG"
                    git push -u origin "$local_restore" || print_warning "Failed to push restore branch"
                    print_success "Created restore branch: $local_restore"
                    echo "Top $RESTORE_LIST_N commits on $local_restore:" && git --no-pager log --oneline "$local_restore" -n "$RESTORE_LIST_N"
                fi
                exit 0
            fi

            # If it's a remote branch name, try fetching from origin
            REMOTE_BRANCH_OUTPUT=$(git ls-remote --heads origin "refs/heads/${RESTORE_ARG}" 2>/dev/null || true)
            if [[ -n "$REMOTE_BRANCH_OUTPUT" ]]; then
                print_info "Found origin/${RESTORE_ARG}. Creating restore branch..."
                TIMESTAMP=$(date -u +%Y%m%dT%H%M%SZ)
                local_restore="restore/${RESTORE_ARG//\//_}-${TIMESTAMP}"
                if [[ "$DRY_RUN" == "true" ]]; then
                    print_info "DRY-RUN: would fetch origin ref refs/heads/${RESTORE_ARG} into local branch: $local_restore"
                    print_info "DRY-RUN: would push -u origin $local_restore"
                    echo "Top $RESTORE_LIST_N commits on origin/${RESTORE_ARG}:"
                    git --no-pager ls-remote origin "refs/heads/${RESTORE_ARG}" || true
                else
                    git fetch origin "refs/heads/${RESTORE_ARG}:refs/heads/${local_restore}" || {
                        print_error "Failed to fetch origin/${RESTORE_ARG}"
                        exit 1
                    }
                    git push -u origin "$local_restore" || print_warning "Failed to push restore branch to origin"
                    print_success "Created restore branch: $local_restore"
                    echo "Top $RESTORE_LIST_N commits on $local_restore:" && git --no-pager log --oneline "$local_restore" -n "$RESTORE_LIST_N"
                fi

                if [[ "$RESTORE_AUTO" == "true" ]]; then
                    TARGET_BRANCH="${RESTORE_TARGET:-devcontainer/minimal}"
                    TAG=backup/${TARGET_BRANCH}-pre-restore-$(date -u +%Y%m%dT%H%M%SZ)
                    if [[ "$DRY_RUN" == "true" ]]; then
                        print_info "DRY-RUN: would run: git tag -f \"$TAG\" refs/heads/$TARGET_BRANCH"
                        print_info "DRY-RUN: would run: git push origin \"refs/tags/$TAG\""
                        print_info "DRY-RUN: would run: git checkout \"$TARGET_BRANCH\" || git checkout -b \"$TARGET_BRANCH\""
                        print_info "DRY-RUN: would run: git reset --hard \"$local_restore\""
                        print_info "DRY-RUN: would run: git push --force-with-lease origin \"$TARGET_BRANCH\""
                        print_success "DRY-RUN: $TARGET_BRANCH would be reset to $local_restore"
                    else
                        git tag -f "$TAG" refs/heads/"$TARGET_BRANCH" 2>/dev/null || true
                        git push origin "refs/tags/$TAG" || true
                        git checkout "$TARGET_BRANCH" || git checkout -b "$TARGET_BRANCH"
                        git_reset_hard_preserving_submodules "$local_restore"
                        if git push --force-with-lease origin "$TARGET_BRANCH"; then
                            print_success "$TARGET_BRANCH reset to $local_restore and pushed"
                            if declare -F mark_fix_history_push_succeeded >/dev/null 2>&1; then
                                mark_fix_history_push_succeeded "$TARGET_BRANCH" "$TAG"
                            fi
                        else
                            print_error "Failed to push $TARGET_BRANCH to origin"
                            exit 1
                        fi
                    fi
                else
                    # Single confirmation prompt (default target is devcontainer/minimal)
                    TARGET_BRANCH="${RESTORE_TARGET:-devcontainer/minimal}"
                    read -u 3 -rp "Reset ${TARGET_BRANCH} to '$local_restore' and force-push? [y/N]: " CONFIRM_RESET_OR_ALT

                    # If user typed a non-yes string without spaces, treat it as alternate branch name
                    if [[ ! "$CONFIRM_RESET_OR_ALT" =~ ^[Yy] ]]; then
                        if [[ -n "$CONFIRM_RESET_OR_ALT" && ! "$CONFIRM_RESET_OR_ALT" =~ [[:space:]] ]]; then
                            # User provided an alternate branch name (no spaces), confirm it
                            TARGET_BRANCH="$CONFIRM_RESET_OR_ALT"
                            read -u 3 -rp "Confirm reset '$TARGET_BRANCH' -> '$local_restore' and force-push? [y/N]: " CONFIRM_RESET
                        else
                            # No confirmation; cancel
                            print_info "Reset cancelled by user. Restore branch remains: $local_restore"
                            exit 0
                        fi
                    else
                        CONFIRM_RESET="$CONFIRM_RESET_OR_ALT"
                    fi

                    if [[ "$CONFIRM_RESET" =~ ^[Yy] ]]; then
                        TAG=backup/${TARGET_BRANCH}-pre-restore-$(date -u +%Y%m%dT%H%M%SZ)
                        if [[ "$DRY_RUN" == "true" ]]; then
                            print_info "DRY-RUN: would run: git tag -f \"$TAG\" refs/heads/$TARGET_BRANCH"
                            print_info "DRY-RUN: would run: git push origin \"refs/tags/$TAG\""

                            print_info "DRY-RUN: would run: git checkout \"$TARGET_BRANCH\" || git checkout -b \"$TARGET_BRANCH\""
                            print_info "DRY-RUN: would run: git reset --hard \"$local_restore\""
                            print_info "DRY-RUN: would run: git push --force-with-lease origin \"$TARGET_BRANCH\""
                            print_success "DRY-RUN: $TARGET_BRANCH would be reset to $local_restore"
                        else
                            git tag -f "$TAG" refs/heads/"$TARGET_BRANCH" 2>/dev/null || true
                            git push origin "refs/tags/$TAG" || true

                            git checkout "$TARGET_BRANCH" || git checkout -b "$TARGET_BRANCH"
                            git_reset_hard_preserving_submodules "$local_restore"

                            if git push --force-with-lease origin "$TARGET_BRANCH"; then
                                print_success "$TARGET_BRANCH reset to $local_restore and pushed"
                            else
                                print_error "Failed to push $TARGET_BRANCH to origin"
                                exit 1
                            fi
                        fi
                    else
                        print_info "Reset cancelled by user. Restore branch remains: $local_restore"
                    fi
                fi
                exit 0
            fi

            # Fallback: interactive list
            print_info "Argument '$RESTORE_ARG' not recognised; showing interactive list"
            list_backups_and_restore
            exit 0
        else
            list_backups_and_restore
            exit 0
        fi
    fi

    # Handle full-fix mode (dedup + sign in one shot)
    if [[ "$FULL_FIX_MODE" == "true" ]]; then
        full_fix_mode
        exit 0
    fi

    # Handle auto-sign mode (detect unsigned commits and auto-configure)
    if [[ "$AUTO_SIGN_MODE" == "true" ]]; then
        auto_sign_detect
        # After auto_sign_detect returns, SIGN_MODE is set to true
        # Fall through to sign_mode below
    fi

    # Handle sign mode (re-sign commits in a range)
    if [[ "$SIGN_MODE" == "true" || "$REAUTHOR_MODE" == "true" ]]; then
        sign_mode
        exit 0
    fi

    # Handle deduplicate mode (squash consecutive identical-subject commits)
    if [[ "$DEDUP_MODE" == "true" ]]; then
        deduplicate_mode
        exit 0
    fi

    # Handle combine mode (fuse two adjacent commits into one)
    if [[ "$COMBINE_MODE" == "true" ]]; then
        combine_commits
        exit 0
    fi

    # Handle replace mode (repository-wide text replacement across history)
    if [[ "$REPLACE_MODE" == "true" ]]; then
        if [[ "$BATCH_MODE" == "true" ]]; then
            print_error "--replace/--excise is currently a single-repository operation"
            exit 1
        fi
        if [[ "$DEDUP_MODE" == "true" || "$FULL_FIX_MODE" == "true" || "$COMBINE_MODE" == "true"
            || "$REAUTHOR_MODE" == "true" || "$AMEND_MODE" == "true" || "$BLOSSOM_MODE" == "true"
            || "$RESTORE_MODE" == "true" || "$RECONCILE_MODE" == "true" || "$CLEAN_COMMITS_MODE" == "true"
            || ${#DROP_COMMITS[@]} -gt 0 ]]; then
            print_error "--replace/--excise is standalone and cannot be combined with dedup, reauthor, combine, drop, amend, blossom, full-fix, clean-commits, reconcile or restore (--sign is allowed)"
            exit 1
        fi
        replace_history_mode
        exit $?
    fi

    # Handle displace mode (repository-wide file removal)
    if [[ "$DISPLACE_MODE" == "true" ]]; then
        if [[ "$BATCH_MODE" == "true" ]]; then
            print_error "--displace is currently a single-repository operation"
            exit 1
        fi
        if [[ "$DEDUP_MODE" == "true" || "$FULL_FIX_MODE" == "true" || "$COMBINE_MODE" == "true"
            || "$REAUTHOR_MODE" == "true" || "$AMEND_MODE" == "true" || "$BLOSSOM_MODE" == "true"
            || "$RESTORE_MODE" == "true" || "$RECONCILE_MODE" == "true" || "$CLEAN_COMMITS_MODE" == "true"
            || ${#DROP_COMMITS[@]} -gt 0 ]]; then
            print_error "--displace is standalone and cannot be combined with dedup, reauthor, combine, drop, amend, blossom, full-fix, clean-commits, reconcile or restore (--sign is allowed)"
            exit 1
        fi
        displace_history_mode
        exit $?
    fi

    # Handle drop-commit mode (surgically remove one or more commits)
    if [[ ${#DROP_COMMITS[@]} -gt 0 ]]; then
        if [[ ${#DROP_COMMITS[@]} -eq 1 ]]; then
            drop_single_commit "${DROP_COMMITS[0]}"
        else
            drop_multiple_commits "${DROP_COMMITS[@]}"
        fi
        exit 0
    fi

    # Handle no-edit mode (restore dates only)
    if [[ "$NO_EDIT_MODE" == "true" ]]; then
        check_git_repo

        print_info "Restoring original commit dates..."
        echo ""

        local base_commit
        base_commit=$(git rev-list --max-parents=0 HEAD)
        capture_all_dates "$base_commit"

        # Display dates and ask if user wants to edit
        display_and_edit_dates "$TEMP_ALL_DATES" ""

        # Recreate history with restored dates
        recreate_history_with_dates

        echo ""
        print_success "All commit dates have been restored"
        echo ""
        echo -e "${YELLOW}Review the changes:${NC} git log --format='%h %aI %s' -10"
        echo ""

        read -rp "Push to remote? [y/N]: " should_push
        if [[ "$should_push" =~ ^[Yy] ]]; then
            print_info "Pushing with force-with-lease..."
            git push --force-with-lease || {
                print_error "Push failed"
                return 1
            }
            print_success "Pushed"
            if declare -F mark_fix_history_push_succeeded >/dev/null 2>&1; then
                mark_fix_history_push_succeeded "$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo main)"
            fi
        fi

        exit 0
    fi

    # Handle amend mode
    if [[ "$AMEND_MODE" == "true" ]]; then
        amend_mode
        exit 0
    fi

    # Handle blossom mode (surgical non-tip amend via interactive rebase)
    if [[ "$BLOSSOM_MODE" == "true" ]]; then
        blossom_mode
        exit 0
    fi

    # Handle stash mode separately
    if [[ "$STASH_MODE" == "true" ]]; then
        check_git_repo

        print_info "Stash application mode"
        echo ""

        select_stash_files "$STASH_NUM"

        echo ""
        echo -e "${BOLD}Files to apply:${NC}"
        cat /tmp/git-fix-history-selected-files.txt | while IFS= read -r file; do
            echo -e "  ${CYAN}•${NC} $file"
        done

        echo ""
        echo -e "${BOLD}Select target commit to apply to:${NC}"
        echo -e "  Example: ${CYAN}181cab0${NC} or ${CYAN}HEAD=2${NC}"
        read -rp "> " target_commit

        if [[ -z "$target_commit" ]]; then
            print_error "No commit selected"
            exit 1
        fi

        # Resolve commit hash
        target_hash=$(git rev-parse "$target_commit")
        target_subject=$(git log -1 --format=%s "$target_hash")

        # Get original dates of target commit BEFORE any operations
        original_target_author=$(git log -1 --format=%aI "$target_hash")
        original_target_committer=$(git log -1 --format=%cI "$target_hash")

        print_info "Target commit: ${CYAN}${target_hash:0:7}${NC} - $target_subject"
        print_info "Original date: ${CYAN}$original_target_author${NC}"

        # Get all commits after target with their original dates
        local commits_after
        mapfile -t commits_after < <(git rev-list --reverse "${target_hash}..HEAD")

        declare -A after_dates
        if [[ ${#commits_after[@]} -gt 0 ]]; then
            for commit in "${commits_after[@]}"; do
                after_dates[$commit]=$(git log -1 --format=%aI "$commit")
            done
        fi

        # Reset to before target commit
        print_info "Resetting to parent of target..."
        git_reset_hard_preserving_submodules "${target_hash}^"

        # Apply patch
        print_info "Applying patch..."
        if ! git apply "$TEMP_STASH_PATCH" 2>&1 | grep -v "^warning:" | grep -v "trailing whitespace"; then
            print_error "Failed to apply patch"
            git_reset_hard_preserving_submodules "$target_hash"
            exit 1
        fi

        print_success "Patch applied"

        # Stage all changes
        print_info "Staging changes..."
        git add -A

        # Amend target commit with its ORIGINAL dates
        print_info "Amending target commit..."
        local cleaned_target_message
        cleaned_target_message=$(mktemp)
        git show -s --format=%B HEAD >"$cleaned_target_message"
        clean_commit_message_file "$cleaned_target_message"
        GIT_AUTHOR_DATE="$original_target_author" \
            GIT_COMMITTER_DATE="$original_target_committer" \
            git commit --amend --no-verify -F "$cleaned_target_message" --quiet
        rm -f "$cleaned_target_message"

        print_success "Target commit amended (date preserved: $original_target_author)"

        # Re-apply each commit after target using git rebase to preserve commit history
        if [[ ${#commits_after[@]} -gt 0 ]]; then
            echo ""
            print_info "Re-applying ${#commits_after[@]} commit(s) after target with rebase..."

            # Create a rebase script that will apply each commit with its original date
            local rebase_script="/tmp/git-fix-history-rebase-exec.sh"
            >"$rebase_script"
            chmod +x "$rebase_script"

            # Write exec commands for each commit to update dates
            for commit_hash in "${commits_after[@]}"; do
                original_date="${after_dates[$commit_hash]}"
                cat >>"$rebase_script" <<REBASE_EOF
if [ "\$GIT_COMMIT" = "${commit_hash:0:40}" ]; then
    export GIT_AUTHOR_DATE="$original_date"
    export GIT_COMMITTER_DATE="$original_date"
fi
REBASE_EOF
            done

            # Use rebase to replay all commits onto the amended target
            print_info "Rebasing commits onto amended target..."
            REBASE_MERGE_DIR=".git/rebase-merge"

            # Start rebase of all commits after target
            git rebase --onto HEAD "${commits_after[0]}~1" "${commits_after[-1]}" 2>&1 | grep -v "^First, rewinding head" || true

            print_success "All commits re-applied"
        fi

        print_header_success "Complete!"

        # Show final history
        echo -e "${BOLD}Final history:${NC}"
        git log --format="%h %ai %s" -5

        echo ""
        echo -e "${BOLD}Edit latest commit date? [y/N]:${NC}"
        read -rp "  (Current: $(git log -1 --format=%aI HEAD)) " edit_date

        if [[ "$edit_date" =~ ^[Yy] ]]; then
            echo ""
            echo -e "Current date: ${CYAN}$(git log -1 --format=%aI HEAD)${NC}"
            echo -e "Format: ${CYAN}YYYY-MM-DDTHH:MM:SS±HH:MM${NC}"
            read -rp "New date: " new_date

            if [[ -n "$new_date" ]]; then
                local cleaned_current_message
                cleaned_current_message=$(mktemp)
                git show -s --format=%B HEAD >"$cleaned_current_message"
                clean_commit_message_file "$cleaned_current_message"
                GIT_AUTHOR_DATE="$new_date" \
                    GIT_COMMITTER_DATE="$new_date" \
                    git commit --amend --no-verify -F "$cleaned_current_message" --quiet
                rm -f "$cleaned_current_message"
                print_success "Date updated to: $new_date"
            fi
        fi

        echo ""
        read -rp "Push to remote? [y/N]: " should_push
        if [[ "$should_push" =~ ^[Yy] ]]; then
            print_info "Pushing with force-with-lease..."
            git push --force-with-lease --quiet
            print_success "Pushed to remote"
            if declare -F mark_fix_history_push_succeeded >/dev/null 2>&1; then
                mark_fix_history_push_succeeded "$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo main)"
            fi
        else
            print_info "Changes ready. Run when ready: ${CYAN}git push --force-with-lease${NC}"
        fi

        exit 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        echo -e "${YELLOW}${BOLD}🔍 DRY RUN MODE - No changes will be applied${NC}\n"
    fi

    check_git_repo

    print_info "Git repository verified"
    echo ""

    extract_commits "$RANGE" "$TEMP_COMMITS"
    echo ""

    display_commit_history "$TEMP_COMMITS"
    echo ""

    if [[ "$INTERACTIVE" == "true" ]]; then
        read -rp "Edit commits? [Y/n]: " should_edit_interactive
        if [[ ! "$should_edit_interactive" =~ ^[Nn] ]]; then
            interactive_edit_mode "$TEMP_COMMITS" "$TEMP_OPERATIONS"
        else
            cp "$TEMP_COMMITS" "$TEMP_OPERATIONS"
        fi
    else
        cp "$TEMP_COMMITS" "$TEMP_OPERATIONS"
    fi

    show_changes_preview "$TEMP_COMMITS" "$TEMP_OPERATIONS"

    if confirm_changes; then
        apply_changes "$TEMP_OPERATIONS"
        show_summary
    else
        print_info "Changes cancelled - no commits modified"
        exit 0
    fi

    # Offer cleanup of tmp/backup refs at end of successful operation
    if [[ "$NO_CLEANUP" != "true" ]]; then
        echo ""
        cleanup_tmp_and_backup_refs
    fi
}

# Entry point: parse args first so harness mode can run standalone
parse_args "$@"
if [[ "$HARNESS_MODE" == "true" ]]; then
    harness_run
    exit $?
fi

main "$@"
