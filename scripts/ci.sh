#!/usr/bin/env bash
#
# Dev-Control CI Batch Operations
# Dispatch, monitor and re-run GitHub Actions workflows across multiple repos.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_CONTROL_DIR="$(dirname "$SCRIPT_DIR")"
export DEV_CONTROL_DIR

source "$SCRIPT_DIR/lib/colours.sh"
source "$SCRIPT_DIR/lib/print.sh"
source "$SCRIPT_DIR/lib/git/utils.sh"

# ============================================================================
# OPTIONS
# ============================================================================

CI_CMD=""
CI_WORKFLOW=""
CI_ORG=""
CI_REPOS_RAW=""
CI_BRANCH=""
CI_FIELDS=()
CI_WAIT=false
CI_LIMIT=3
CI_FAILED_ONLY=false
CI_JOBS=1
CI_TIMEOUT=600 # seconds for --wait polling
ASSUME_YES=false
DRY_RUN=false
VERBOSE=false
BATCH_ALL=false

# ============================================================================
# HELP
# ============================================================================

show_help() {
    cat <<'EOF'
Dev-Control CI Batch Operations

USAGE:
  dc ci COMMAND [WORKFLOW] [OPTIONS]

COMMANDS:
  dispatch WORKFLOW   Trigger workflow_dispatch on matched repos
  status  [WORKFLOW]  Show most-recent run status (all workflows if omitted)
  workflows           List available workflows in matched repos
  runs   [WORKFLOW]   List recent workflow runs (all if omitted)
  rerun   WORKFLOW    Re-run the latest run (use --failed for failed runs only)
  cancel  WORKFLOW    Cancel in-progress runs

REPO SELECTION (required unless running from within a repo):
  --all               Every repo owned by the resolved org/user
  --org ORG           GitHub org or user (default: authenticated user)
  --repos R1,R2,...   Explicit list; bare names are prefixed with --org

DISPATCH OPTIONS:
  --branch REF        Git ref to dispatch on (default: repo default branch)
  --field K=V         Workflow input; may be repeated
  --wait              Poll each run until it finishes (timeout: 10 min)

DISPLAY OPTIONS:
  --limit N           Max runs/workflows to show per repo (default: 3)
  --failed            status/rerun/cancel: target failed or cancelled runs only

EXECUTION:
  -y, --yes           Skip confirmation prompt
  -n, --dry-run       Print gh commands without executing them
  -j N, --jobs N      Parallel workers (default: 1; runs jobs concurrently)
  -v, --verbose       Show full gh command output
  -h, --help          Show this help

EXAMPLES:
  dc ci dispatch automerge.yml  --all -y
  dc ci dispatch bash-lint.yml  --repos xaostech/dev-control -y
  dc ci dispatch release.yml    --all --field tag=v2.0.0 -y
  dc ci status                  --all --limit 5
  dc ci status  bash-lint.yml   --all --failed
  dc ci rerun   bash-lint.yml   --all --failed -y
  dc ci workflows               --repos xaostech/dev-control
  dc ci runs    automerge.yml   --all --limit 10
  dc ci cancel  automerge.yml   --all -y

EOF
}

# ============================================================================
# ARGUMENT PARSING
# ============================================================================

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h | --help)
                show_help; exit 0
                ;;
            -n | --dry-run)
                DRY_RUN=true; shift
                ;;
            -y | --yes)
                ASSUME_YES=true; shift
                ;;
            -v | --verbose)
                VERBOSE=true; shift
                ;;
            --all)
                BATCH_ALL=true; shift
                ;;
            --failed)
                CI_FAILED_ONLY=true; shift
                ;;
            --wait)
                CI_WAIT=true; shift
                ;;
            --org)
                CI_ORG="${2:?--org requires a value}"; shift 2
                ;;
            --repos)
                CI_REPOS_RAW="${2:?--repos requires a value}"; shift 2
                ;;
            --branch)
                CI_BRANCH="${2:?--branch requires a value}"; shift 2
                ;;
            --limit)
                CI_LIMIT="${2:?--limit requires a number}"; shift 2
                ;;
            --timeout)
                CI_TIMEOUT="${2:?--timeout requires seconds}"; shift 2
                ;;
            -j | --jobs)
                CI_JOBS="${2:?--jobs requires a number}"; shift 2
                ;;
            --field)
                CI_FIELDS+=("${2:?--field requires KEY=VALUE}"); shift 2
                ;;
            dispatch | status | workflows | runs | rerun | cancel)
                CI_CMD="$1"
                if [[ -n "${2:-}" && "${2:-}" != -* ]]; then
                    CI_WORKFLOW="$2"; shift 2
                else
                    shift
                fi
                ;;
            *)
                print_error "Unknown option: $1"
                echo "Run 'dc ci --help' for usage."
                exit 1
                ;;
        esac
    done
}

# ============================================================================
# REPO DISCOVERY
# ============================================================================

_resolve_owner() {
    if [[ -n "$CI_ORG" ]]; then
        echo "$CI_ORG"
        return
    fi
    local owner
    owner=$(gh api user --jq '.login' 2>/dev/null || true)
    if [[ -z "$owner" ]]; then
        print_error "Cannot resolve org/user. Use --org or run 'gh auth login'."
        exit 1
    fi
    echo "$owner"
}

discover_repos() {
    if [[ "$BATCH_ALL" == "true" ]]; then
        local owner
        owner=$(_resolve_owner)
        print_info "Listing repos for ${CYAN}${owner}${NC}..."
        gh repo list "$owner" --limit 1000 --json nameWithOwner \
            --jq '.[].nameWithOwner' 2>/dev/null
        return
    fi

    if [[ -n "$CI_REPOS_RAW" ]]; then
        local owner=""
        IFS=',' read -ra raw_list <<<"$CI_REPOS_RAW"
        for r in "${raw_list[@]}"; do
            r="${r// /}"
            if [[ "$r" != */* ]]; then
                [[ -z "$owner" ]] && owner=$(_resolve_owner)
                echo "$owner/$r"
            else
                echo "$r"
            fi
        done
        return
    fi

    # Fall back to current repo's remote origin
    local origin
    origin=$(git remote get-url origin 2>/dev/null || true)
    if [[ -n "$origin" ]] && [[ "$origin" =~ github\.com[:/]([^/]+)/([^/.]+) ]]; then
        echo "${BASH_REMATCH[1]}/${BASH_REMATCH[2]%.git}"
        return
    fi

    print_error "No repos specified. Use --all, --repos R1,R2, or run from inside a GitHub-backed git repo."
    exit 1
}

# ============================================================================
# PER-REPO OPERATIONS
# ============================================================================

_gh() {
    if [[ "$VERBOSE" == "true" ]]; then
        gh "$@"
    else
        gh "$@" 2>/dev/null
    fi
}

op_dispatch() {
    local repo="$1"
    local wf="${CI_WORKFLOW:?workflow name is required for dispatch}"
    local -a cmd=(gh workflow run "$wf" --repo "$repo")
    [[ -n "$CI_BRANCH" ]] && cmd+=(--ref "$CI_BRANCH")
    for f in "${CI_FIELDS[@]}"; do cmd+=(--field "$f"); done

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "  [DRY RUN] ${cmd[*]}"
        return 0
    fi

    local dispatch_time
    dispatch_time=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

    if ! "${cmd[@]}" >/dev/null 2>&1; then
        print_error "  ✗ $repo — dispatch failed (workflow missing, disabled, or no workflow_dispatch trigger)"
        return 1
    fi
    print_success "  ✓ $repo — dispatched"

    [[ "$CI_WAIT" == "true" ]] && _wait_run "$repo" "$wf" "$dispatch_time"
    return 0
}

_wait_run() {
    local repo="$1" wf="$2" since="$3"
    local run_id elapsed=0 sleep_secs=10

    print_info "  ⏳ $repo — waiting for run to appear..."
    while [[ $elapsed -lt $CI_TIMEOUT ]]; do
        run_id=$(gh run list --workflow "$wf" --repo "$repo" --limit 5 \
            --json databaseId,createdAt \
            --jq "[.[] | select(.createdAt > \"$since\")] | .[0].databaseId" 2>/dev/null || true)
        [[ -n "$run_id" && "$run_id" != "null" ]] && break
        sleep "$sleep_secs"
        elapsed=$((elapsed + sleep_secs))
    done

    if [[ -z "$run_id" || "$run_id" == "null" ]]; then
        print_warning "  ⚠ $repo — run not found after ${elapsed}s"
        return 1
    fi

    print_info "  ⏳ $repo — run #${run_id}; waiting for completion..."
    # gh run watch exits non-zero when run fails; ignore and check conclusion ourselves
    gh run watch "$run_id" --repo "$repo" --exit-status >/dev/null 2>&1 || true

    local conclusion
    conclusion=$(gh run view "$run_id" --repo "$repo" --json conclusion --jq '.conclusion' 2>/dev/null || echo "unknown")
    case "$conclusion" in
        success)
            print_success "  ✓ $repo — run completed (${conclusion})"
            ;;
        failure | cancelled | startup_failure)
            print_error "  ✗ $repo — run ${conclusion}"
            ;;
        *)
            print_warning "  ⚠ $repo — run ${conclusion}"
            ;;
    esac
}

op_status() {
    local repo="$1"
    local filter_flag=""
    local wf_filter=""
    [[ -n "$CI_WORKFLOW" ]] && wf_filter="--workflow $CI_WORKFLOW"

    # jq filter for failed-only
    local jq_expr='.[]'
    if [[ "$CI_FAILED_ONLY" == "true" ]]; then
        jq_expr='.[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "startup_failure")'
    fi

    local runs
    # shellcheck disable=SC2086
    runs=$(gh run list $wf_filter --repo "$repo" --limit "$CI_LIMIT" \
        --json status,conclusion,headBranch,name,startedAt,databaseId \
        --jq "[$jq_expr] | .[:${CI_LIMIT}][] | \"\(.databaseId) \(.name) [\(.headBranch)] \(.status)/\(.conclusion // \"-\") \(.startedAt)\"" 2>/dev/null || true)

    if [[ -z "$runs" ]]; then
        echo -e "  ${DIM}${repo}: no runs found${NC}"
        return 0
    fi
    echo -e "  ${CYAN}${repo}${NC}"
    while IFS= read -r line; do
        echo "    $line"
    done <<<"$runs"
}

op_workflows() {
    local repo="$1"
    local wfs
    wfs=$(gh workflow list --repo "$repo" --limit "$CI_LIMIT" \
        --json name,state,id \
        --jq '.[] | "\(.id) \(.name) [\(.state)]"' 2>/dev/null || true)

    if [[ -z "$wfs" ]]; then
        echo -e "  ${DIM}${repo}: no workflows found${NC}"
        return 0
    fi
    echo -e "  ${CYAN}${repo}${NC}"
    while IFS= read -r line; do
        echo "    $line"
    done <<<"$wfs"
}

op_runs() {
    local repo="$1"
    local wf_filter=""
    [[ -n "$CI_WORKFLOW" ]] && wf_filter="--workflow $CI_WORKFLOW"

    local runs
    # shellcheck disable=SC2086
    runs=$(gh run list $wf_filter --repo "$repo" --limit "$CI_LIMIT" \
        --json databaseId,name,status,conclusion,headBranch,startedAt \
        --jq '.[] | "#\(.databaseId) \(.name) [\(.headBranch)] \(.status)/\(.conclusion // "-") \(.startedAt)"' 2>/dev/null || true)

    if [[ -z "$runs" ]]; then
        echo -e "  ${DIM}${repo}: no runs found${NC}"
        return 0
    fi
    echo -e "  ${CYAN}${repo}${NC}"
    while IFS= read -r line; do
        echo "    $line"
    done <<<"$runs"
}

op_rerun() {
    local repo="$1"
    local wf="${CI_WORKFLOW:?workflow name is required for rerun}"

    local jq_expr='.[] | .databaseId'
    if [[ "$CI_FAILED_ONLY" == "true" ]]; then
        jq_expr='.[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "startup_failure") | .databaseId'
    fi

    local run_id
    run_id=$(gh run list --workflow "$wf" --repo "$repo" --limit 10 \
        --json databaseId,conclusion --jq "[$jq_expr] | .[0]" 2>/dev/null || true)

    if [[ -z "$run_id" || "$run_id" == "null" ]]; then
        local label="${CI_FAILED_ONLY:+failed }run"
        print_warning "  ⚠ $repo — no ${label} found for $wf"
        return 0
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        echo "  [DRY RUN] gh run rerun $run_id --repo $repo"
        return 0
    fi

    if gh run rerun "$run_id" --repo "$repo" >/dev/null 2>&1; then
        print_success "  ✓ $repo — re-running #${run_id}"
    else
        print_error "  ✗ $repo — rerun failed for #${run_id}"
        return 1
    fi
}

op_cancel() {
    local repo="$1"
    local wf="${CI_WORKFLOW:?workflow name is required for cancel}"

    local runs
    runs=$(gh run list --workflow "$wf" --repo "$repo" --limit 20 \
        --json databaseId,status \
        --jq '[.[] | select(.status == "in_progress" or .status == "queued" or .status == "waiting") | .databaseId]' \
        2>/dev/null || true)

    if [[ -z "$runs" || "$runs" == "[]" ]]; then
        echo -e "  ${DIM}${repo}: no active runs found${NC}"
        return 0
    fi

    local cancelled=0 failed_cancel=0
    while IFS= read -r run_id; do
        [[ -z "$run_id" ]] && continue
        if [[ "$DRY_RUN" == "true" ]]; then
            echo "  [DRY RUN] gh run cancel $run_id --repo $repo"
            ((cancelled++))
            continue
        fi
        if gh run cancel "$run_id" --repo "$repo" >/dev/null 2>&1; then
            ((cancelled++))
        else
            ((failed_cancel++))
        fi
    done < <(echo "$runs" | tr -d '[]"' | tr ',' '\n')

    if [[ "$cancelled" -gt 0 ]]; then
        print_success "  ✓ $repo — cancelled ${cancelled} run(s)"
    fi
    [[ "$failed_cancel" -gt 0 ]] && print_warning "  ⚠ $repo — ${failed_cancel} cancel(s) failed"
}

# ============================================================================
# BATCH EXECUTION
# ============================================================================

run_on_all() {
    local op_fn="$1"
    shift
    local -a repos=("$@")

    if [[ "${CI_JOBS}" -le 1 ]]; then
        # Serial
        for repo in "${repos[@]}"; do
            "$op_fn" "$repo" || true
        done
        return 0
    fi

    # Parallel with CI_JOBS workers; requires bash 4.3+ for wait -n
    local running=0
    declare -A job_map
    for repo in "${repos[@]}"; do
        while ((running >= CI_JOBS)); do
            local pid
            wait -n -p pid 2>/dev/null || true
            unset 'job_map[$pid]'
            ((running--))
        done
        ("$op_fn" "$repo") &
        job_map[$!]="$repo"
        ((running++))
    done
    wait
}

# ============================================================================
# MAIN
# ============================================================================

main() {
    parse_args "$@"

    if [[ -z "$CI_CMD" ]]; then
        print_error "No command specified."
        echo "Run 'dc ci --help' for usage."
        exit 1
    fi

    require_gh_cli

    print_header "Dev-Control CI: ${CI_CMD}${CI_WORKFLOW:+ $CI_WORKFLOW}"

    # Discover repos
    local -a repos=()
    mapfile -t repos < <(discover_repos)

    if [[ ${#repos[@]} -eq 0 ]]; then
        print_error "No repos found."
        exit 1
    fi

    echo ""
    print_section "Repositories (${#repos[@]}):"
    for r in "${repos[@]}"; do echo "  $r"; done
    echo ""

    # Confirm for destructive operations
    local needs_confirm=false
    case "$CI_CMD" in dispatch | rerun | cancel) needs_confirm=true ;; esac
    if [[ "$needs_confirm" == "true" && "$ASSUME_YES" != "true" && "$DRY_RUN" != "true" ]]; then
        read -rp "Proceed with ${CI_CMD} on ${#repos[@]} repo(s)? [y/N] " _conf
        [[ "$_conf" =~ ^[Yy] ]] || {
            print_info "Aborted."; exit 0
        }
        echo ""
    fi

    # Dispatch to operation
    case "$CI_CMD" in
        dispatch)
            [[ -z "$CI_WORKFLOW" ]] && {
                print_error "--dispatch requires a workflow name"; exit 1
            }
            run_on_all op_dispatch "${repos[@]}"
            ;;
        status)
            run_on_all op_status "${repos[@]}"
            ;;
        workflows)
            run_on_all op_workflows "${repos[@]}"
            ;;
        runs)
            run_on_all op_runs "${repos[@]}"
            ;;
        rerun)
            [[ -z "$CI_WORKFLOW" ]] && {
                print_error "rerun requires a workflow name"; exit 1
            }
            run_on_all op_rerun "${repos[@]}"
            ;;
        cancel)
            [[ -z "$CI_WORKFLOW" ]] && {
                print_error "cancel requires a workflow name"; exit 1
            }
            run_on_all op_cancel "${repos[@]}"
            ;;
        *)
            print_error "Unknown command: $CI_CMD"
            show_help
            exit 1
            ;;
    esac

    echo ""
    print_header_success "Done"
}

main "$@"
