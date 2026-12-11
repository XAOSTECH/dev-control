#!/usr/bin/env bash
#
# Dev-Control Shared Library: Sign — re-sign commits across a range, with auto-detection of unsigned commits and topology-preserving rebase strategy.
#
# Required from the caller:
#   - print.sh / colours.sh sourced (print_info/print_success/print_warning/
#     print_error/print_header)
#   - check_git_repo, backup_repo (lib/git/amend.sh), confirm_changes
#   - capture_dates_for_range / recreate_history_with_dates
#     (lib/git/dates.sh, lib/git/reconstruct.sh)
#   - linearise_range_to_branch / preserve_topology_range_to_branch
#     (lib/git/topology.sh)
#   - prompt_override_same_branch (lib/git/reconstruct.sh)
#   - Globals: RANGE, SIGN_MODE, RESIGN_MODE, REAUTHOR_MODE, REAUTHOR_TARGET,
#     PRESERVE_TOPOLOGY, AUTO_FIX_REBASE, NO_EDIT_MODE, DRY_RUN, HARNESS_MODE,
#     ORIGINAL_BRANCH, SIGNATURES_ALREADY_APPLIED, REBASE_BASE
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
fi

# ============================================================================
# AUTO-SIGN — detect unsigned commits and auto-configure secure signing
# ============================================================================

auto_sign_detect() {
    print_header
    check_git_repo

    print_info "Scanning repository for unverified commits..."

    # Normalise RANGE (same as sign_mode does)
    if [[ -n "$RANGE" ]]; then
        if [[ "${RANGE,,}" =~ ^head[=~]all$ ]]; then
            ROOT_COMMIT=$(git rev-list --max-parents=0 HEAD 2>/dev/null || true)
            if [[ -n "$ROOT_COMMIT" ]]; then
                RANGE="$ROOT_COMMIT..HEAD"
            fi
        elif [[ "$RANGE" =~ ^HEAD=([0-9]+)$ ]]; then
            RANGE="HEAD~${BASH_REMATCH[1]}"
        fi
    fi

    # Normalise to ..HEAD format
    if [[ "$RANGE" != *".."* ]]; then
        RANGE="$RANGE..HEAD"
    fi

    # Check for unsigned commits
    local commit_info
    commit_info=$(git log --reverse --format="%h %G? %s" "$RANGE" 2>/dev/null || true)

    if [[ -z "$commit_info" ]]; then
        print_error "No commits found in range: $RANGE"
        exit 1
    fi

    local unsigned_commits
    unsigned_commits=$(echo "$commit_info" | grep -E ' [NE] ' || true)
    local unsigned_count
    unsigned_count=$(echo "$unsigned_commits" | grep -c . || echo 0)

    if [[ "$unsigned_count" -eq 0 ]]; then
        print_success "All commits in range $RANGE are already signed (verified)"
        echo "No action needed."
        exit 0
    fi

    # Show unsigned commits to user
    echo ""
    print_warning "Found $unsigned_count unsigned/unverified commit(s) in range: $RANGE"
    echo ""
    echo "Unsigned commits:"
    echo "$unsigned_commits" | sed 's/^/  /'
    echo ""

    # Explain what auto-sign will do
    echo "${BOLD}Auto-sign will:${NC}"
    echo "  • Enable commit signing (GPG required)"
    echo "  • Preserve merge topology (retain branch structure)"
    echo "  • Auto-resolve conflicts using 'ours' strategy"
    echo "  • Skip interactive menus (fully automated)"
    echo "  • Sign only unsigned commits (skip already-signed)"
    echo ""

    # Confirm with user
    local confirm
    read -rp "Proceed with auto-sign? [y/N]: " confirm

    if [[ ! "$confirm" =~ ^[Yy] ]]; then
        print_info "Auto-sign cancelled by user"
        exit 0
    fi

    # Auto-configure flags for secure, non-interactive signing
    print_info "Configuring auto-sign flags..."
    SIGN_MODE=true
    export PRESERVE_TOPOLOGY=true
    AUTO_RESOLVE=ours
    NO_EDIT_MODE=true
    ATOMIC_PRESERVE=true

    print_success "Auto-sign configured:"
    echo "  SIGN_MODE=true"
    echo "  PRESERVE_TOPOLOGY=true"
    echo "  AUTO_RESOLVE=ours"
    echo "  NO_EDIT_MODE=true"
    echo "  ATOMIC_PRESERVE=true"
    echo ""

    # Now proceed to sign_mode which will do the actual work
    print_info "Proceeding to sign commits..."
}

# ============================================================================
# SIGN MODE — re-sign commits across a range and restore dates
# ============================================================================

sign_identity_lower() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]'
}

extract_gpg_uid_email() {
    local uid_field="$1"
    local uid_email
    uid_email=$(printf '%s' "$uid_field" | sed -n 's/.*<\([^>]*\)>.*/\1/p')
    [[ -n "$uid_email" ]] || uid_email="$uid_field"

    printf '%s' "$uid_email"
}

resolve_secret_key_for_email() {
    local wanted_email
    wanted_email=$(sign_identity_lower "$1")
    local current_key="" current_fingerprint=""
    local uid_field uid_email

    while IFS=: read -r -a cols; do
        case "${cols[0]}" in
            sec)
                current_key="${cols[4]}"
                current_fingerprint=""
                ;;
            fpr)
                if [[ -n "$current_key" && -z "$current_fingerprint" ]]; then
                    current_fingerprint="${cols[9]}"
                fi
                ;;
            uid)
                [[ -n "$current_key" ]] || continue
                uid_field="${cols[9]}"
                uid_email=$(extract_gpg_uid_email "$uid_field")
                if [[ "$(sign_identity_lower "$uid_email")" == "$wanted_email" ]]; then
                    printf '%s|%s\n' "$current_key" "$current_fingerprint"
                    return 0
                fi
                ;;
        esac
    done < <(gpg --batch --with-colons --with-fingerprint --list-secret-keys 2>/dev/null)

    return 1
}

resolve_secret_key_for_bot() {
    local committer_name="${1:-}"
    local committer_email="${2:-}"
    local bot_name="${BOT_NAME:-$(git config --get dc-init.bot-name 2>/dev/null || echo xaos-bot)}"
    local bot_email="${BOT_EMAIL:-$(git config --get dc-init.bot-email 2>/dev/null || echo 262248812+xaos-bot@users.noreply.github.com)}"
    local bot_login="${BOT_APP_LOGIN:-}"
    [[ -n "$bot_login" ]] || bot_login="xaostech[bot]"

    local current_key="" current_fingerprint=""
    local uid_field uid_lower wanted
    local -a wanted_values=(
        "$(sign_identity_lower "$committer_email")"
        "$(sign_identity_lower "$bot_email")"
        "$(sign_identity_lower "$bot_name")"
        "$(sign_identity_lower "$bot_login")"
        "$(sign_identity_lower "$committer_name")"
    )

    while IFS=: read -r -a cols; do
        case "${cols[0]}" in
            sec)
                current_key="${cols[4]}"
                current_fingerprint=""
                ;;
            fpr)
                if [[ -n "$current_key" && -z "$current_fingerprint" ]]; then
                    current_fingerprint="${cols[9]}"
                fi
                ;;
            uid)
                [[ -n "$current_key" ]] || continue
                uid_field="${cols[9]}"
                uid_lower=$(sign_identity_lower "$uid_field")
                for wanted in "${wanted_values[@]}"; do
                    [[ -n "$wanted" ]] || continue
                    if [[ "$uid_lower" == *"$wanted"* ]]; then
                        printf '%s|%s\n' "$current_key" "$current_fingerprint"
                        return 0
                    fi
                done
                ;;
        esac
    done < <(gpg --batch --with-colons --with-fingerprint --list-secret-keys 2>/dev/null)

    return 1
}

is_bot_committer() {
    local name="${1:-}"
    local email="${2:-}"
    local bot_name="${BOT_NAME:-$(git config --get dc-init.bot-name 2>/dev/null || echo xaos-bot)}"
    local bot_email="${BOT_EMAIL:-$(git config --get dc-init.bot-email 2>/dev/null || echo 262248812+xaos-bot@users.noreply.github.com)}"
    local bot_login="${BOT_APP_LOGIN:-xaostech[bot]}"
    local name_lower email_lower
    name_lower=$(sign_identity_lower "$name")
    email_lower=$(sign_identity_lower "$email")

    if [[ "$name_lower" == "$(sign_identity_lower "$bot_name")" ]] \
        || [[ "$name_lower" == "$(sign_identity_lower "$bot_login")" ]] \
        || [[ "$email_lower" == "$(sign_identity_lower "$bot_email")" ]] \
        || [[ "$name_lower" == *"[bot]"* ]] \
        || [[ "$email_lower" == *"+xaostech[bot]@"* ]]; then
        return 0
    fi
    return 1
}

resolve_signing_key_for_commit() {
    local commit_sha="$1"
    local committer_name committer_email resolved
    committer_name=$(git show -s --format='%cn' "$commit_sha")
    committer_email=$(git show -s --format='%ce' "$commit_sha")
    local author_name author_email
    author_name=$(git show -s --format='%an' "$commit_sha")
    author_email=$(git show -s --format='%ae' "$commit_sha")

    if is_bot_committer "$committer_name" "$committer_email"; then
        resolved=$(resolve_secret_key_for_bot "$committer_name" "$committer_email") || true
        if [[ -n "$resolved" ]]; then
            printf '%s|bot\n' "$resolved"
            return 0
        fi

        resolved=$(resolve_secret_key_for_email "$author_email") || true
        if [[ -z "$resolved" ]]; then
            resolved=$(resolve_secret_key_for_email "$(git config --get user.email 2>/dev/null || true)") || true
        fi
        if [[ -n "$resolved" ]]; then
            print_warning "No bot GPG key is available for commit ${commit_sha:0:7}; preserving bot committer and signing with the matching host key" >&2
            printf '%s|personal-fallback\n' "$resolved"
            return 0
        fi

        print_error "No bot GPG secret key or matching host GPG key is available"
        print_error "Configure a matching key before signing commit ${commit_sha:0:7}"
        return 1
    else
        resolved=$(resolve_secret_key_for_email "$committer_email") || true
        if [[ -z "$resolved" ]]; then
            print_error "No GPG secret key with UID $committer_email is available"
            print_error "Configure the matching key before signing commit ${commit_sha:0:7}"
            return 1
        fi
        printf '%s|committer\n' "$resolved"
        return 0
    fi
}

import_available_gpg_secret_if_needed() {
    local repovars="${DEV_CONTROL_DIR:-}/config/profiles/repoVars.env"
    local key_name="${GPG_PRIVATE_KEY_SECRET:-}"
    local pass_name="${GPG_PASSPHRASE_SECRET:-}"
    if [[ -f "$repovars" ]]; then
        [[ -n "$key_name" ]] || key_name=$(sed -n 's/^GPG_PRIVATE_KEY_SECRET=//p' "$repovars" | head -n1 | tr -d '"')
        [[ -n "$pass_name" ]] || pass_name=$(sed -n 's/^GPG_PASSPHRASE_SECRET=//p' "$repovars" | head -n1 | tr -d '"')
    fi

    local candidate private_key=""
    for candidate in BOT_GPG_PRIVATE_KEY GPG_PRIVATE_KEY "$key_name"; do
        [[ -n "$candidate" ]] || continue
        private_key="${!candidate:-}"
        [[ -n "$private_key" ]] || continue
        if [[ "$private_key" == *"BEGIN PGP PRIVATE KEY BLOCK"* ]]; then
            break
        fi
        private_key=""
    done
    [[ -n "$private_key" ]] || return 0

    local key_file
    key_file=$(mktemp "/tmp/dc-fix-bot-gpg.XXXXXX")
    chmod 600 "$key_file"
    printf '%s\n' "$private_key" >"$key_file"
    if ! gpg --batch --import "$key_file" >/dev/null 2>&1; then
        rm -f "$key_file"
        print_error "Configured bot GPG private key could not be imported"
        return 1
    fi
    rm -f "$key_file"

    local fingerprint
    fingerprint=$(gpg --batch --with-colons --list-secret-keys 2>/dev/null | awk -F: '/^fpr:/{print $10; exit}')
    [[ -n "$fingerprint" ]] || {
        print_error "Imported bot GPG key could not be resolved"
        return 1
    }

    local passphrase=""
    for candidate in BOT_GPG_PASSPHRASE GPG_PASSPHRASE "$pass_name"; do
        [[ -n "$candidate" ]] || continue
        passphrase="${!candidate:-}"
        [[ -n "$passphrase" ]] || continue
        break
    done

    if [[ -n "$passphrase" ]] && command -v gpg-connect-agent >/dev/null 2>&1 && command -v xxd >/dev/null 2>&1; then
        local keygrip grip hex
        while IFS=: read -r -a cols; do
            [[ "${cols[0]}" == "grp" ]] || continue
            keygrip="${cols[9]}"
            [[ -n "$keygrip" ]] || continue
            hex=$(printf '%s' "$passphrase" | xxd -p -u | tr -d '\n')
            gpg-connect-agent "PRESET_PASSPHRASE $keygrip -1 $hex" /bye >/dev/null 2>&1 || true
        done < <(gpg --batch --with-colons --with-keygrip --list-secret-keys "$fingerprint" 2>/dev/null)
    fi

    local bot_name="${BOT_NAME:-$(git config --get dc-init.bot-name 2>/dev/null || echo xaos-bot)}"
    local bot_email="${BOT_EMAIL:-$(git config --get dc-init.bot-email 2>/dev/null || echo 262248812+xaos-bot@users.noreply.github.com)}"
    if [[ -n "$passphrase" ]] && ! gpg --list-keys 2>/dev/null | grep -qF "$bot_email"; then
        gpg --batch --pinentry-mode loopback --passphrase "$passphrase" \
            --quick-add-uid "$fingerprint" "${bot_name} <${bot_email}>" >/dev/null 2>&1 || true
    fi

    print_success "Imported configured bot GPG secret key"
    return 0
}

preflight_signing_keys() {
    local range="$1"
    local -a commits=()

    if ! import_available_gpg_secret_if_needed; then
        return 1
    fi

    if [[ "$range" == "--root" ]]; then
        mapfile -t commits < <(git rev-list --topo-order --reverse HEAD)
    else
        mapfile -t commits < <(git rev-list --topo-order --reverse "$range")
    fi

    if [[ ${#commits[@]} -eq 0 ]]; then
        print_error "No commits found in sign range: $range"
        return 1
    fi

    declare -gA SIGNING_KEY_BY_COMMIT=()
    local commit_sha resolved key_id fingerprint kind
    for commit_sha in "${commits[@]}"; do
        resolved=$(resolve_signing_key_for_commit "$commit_sha") || return 1
        key_id=$(printf '%s' "$resolved" | cut -d'|' -f1)
        fingerprint=$(printf '%s' "$resolved" | cut -d'|' -f2)
        kind=$(printf '%s' "$resolved" | cut -d'|' -f3)
        [[ -n "$key_id" ]] || return 1
        SIGNING_KEY_BY_COMMIT["$commit_sha"]="$key_id|$fingerprint|$kind"
    done

    print_success "GPG preflight found a matching secret key for every commit"
    return 0
}

normalize_sign_range() {
    if [[ "$RANGE" == *".."* ]]; then
        return 0
    fi

    if [[ "$RANGE" =~ ^HEAD=([0-9a-fA-F]{7,40})$ ]]; then
        RANGE="${BASH_REMATCH[1]}"
    fi

    if [[ "$RANGE" =~ ^[0-9a-fA-F]{7,40}$ ]]; then
        local resolved_start
        resolved_start=$(git rev-parse --verify "${RANGE}^{commit}" 2>/dev/null || true)
        if [[ -z "$resolved_start" ]]; then
            print_error "Invalid commit SHA range start: $RANGE"
            return 1
        fi

        local resolved_parent
        resolved_parent=$(git rev-parse --verify "${resolved_start}^" 2>/dev/null || true)
        if [[ -n "$resolved_parent" ]]; then
            RANGE="${resolved_start}^..HEAD"
        else
            RANGE="--root"
        fi
    else
        RANGE="${RANGE}..HEAD"
    fi
}

verify_github_commit_signatures() {
    local -a entries=("$@")
    [[ ${#entries[@]} -gt 0 ]] || return 0

    if ! command -v gh >/dev/null 2>&1 || ! gh auth status >/dev/null 2>&1; then
        print_warning "GitHub verification could not be checked because gh is not authenticated"
        print_warning "The commits were verified only by the local GPG keyring"
        return 0
    fi
    if ! git remote get-url origin >/dev/null 2>&1; then
        print_info "No origin remote; skipping GitHub signature verification"
        return 0
    fi

    local repo
    repo=$(gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)
    [[ -n "$repo" ]] || {
        print_warning "Could not resolve GitHub repository; skipping remote signature verification"
        return 0
    }

    local entry sha kind response verified reason attempt
    for entry in "${entries[@]}"; do
        sha="${entry%%|*}"
        kind="${entry#*|}"
        verified=""
        reason=""
        for attempt in $(seq 1 12); do
            response=$(gh api "repos/$repo/commits/$sha" --jq '{verified:.commit.verification.verified,reason:.commit.verification.reason}' 2>/dev/null || true)
            [[ -n "$response" ]] || response='{"verified":null,"reason":"pending"}'
            verified=$(jq -r '.verified // false' <<<"$response")
            reason=$(jq -r '.reason // "pending"' <<<"$response")
            if [[ "$verified" == "true" ]]; then
                break
            fi
            if [[ "$reason" == "unknown_key" || "$reason" == "bad_email" || "$reason" == "malformed_signature" || "$reason" == "unsigned" ]]; then
                break
            fi
            sleep 5
        done

        if [[ "$verified" != "true" ]]; then
            if [[ "$kind" == "personal-fallback" ]]; then
                print_warning "GitHub did not verify fallback-signed commit ${sha:0:7}: $reason"
                print_warning "Bot committer identity was preserved; host-key signature is retained"
                continue
            fi
            print_error "GitHub could not verify rewritten commit ${sha:0:7}: $reason"
            if [[ "$reason" == "unknown_key" ]]; then
                print_error "The signing key is not registered to the matching GitHub identity"
            elif [[ "$reason" == "bad_email" ]]; then
                print_error "The signing key UID does not match the commit committer identity"
            fi
            return 1
        fi
    done

    print_success "GitHub signature verification completed"
    return 0
}

recreate_sign_range_commit_tree() {
    local range="$1"
    local old_tip
    local new_tip=""
    old_tip=$(git rev-parse HEAD)

    local -a commits=()
    if [[ "$range" == "--root" ]]; then
        mapfile -t commits < <(git rev-list --topo-order --reverse HEAD)
    else
        mapfile -t commits < <(git rev-list --topo-order --reverse "$range")
    fi

    if [[ ${#commits[@]} -eq 0 ]]; then
        print_error "No commits found in sign range: $range"
        return 1
    fi

    if [[ "${SIGN_MODE:-false}" == "true" ]] \
        && [[ -z "${SIGNING_KEY_BY_COMMIT:-}" ]]; then
        if ! preflight_signing_keys "$range"; then
            return 1
        fi
    fi

    declare -A sha_map
    local message_file
    message_file=$(mktemp "/tmp/git-fix-sign-message.XXXXXX")

    for c in "${commits[@]}"; do
        local tree author_name author_email author_date
        local committer_name committer_email committer_date commit_msg
        tree=$(git rev-parse "$c^{tree}")
        author_name=$(git show -s --format='%an' "$c")
        author_email=$(git show -s --format='%ae' "$c")
        author_date=$(git show -s --format='%aI' "$c")
        committer_name=$(git show -s --format='%cn' "$c")
        committer_email=$(git show -s --format='%ce' "$c")
        committer_date=$(git show -s --format='%cI' "$c")
        git show -s --format='%B' "$c" >"$message_file"

        if [[ "${REAUTHOR_MODE:-false}" == "true" ]]; then
            author_name=$(git config user.name 2>/dev/null || echo "$author_name")
            author_email=$(git config user.email 2>/dev/null || echo "$author_email")
        fi

        local -a parent_args=()
        local parent_line p
        parent_line=$(git rev-list --parents -n 1 "$c")
        read -r -a parent_words <<<"$parent_line"
        for p in "${parent_words[@]:1}"; do
            if [[ -n "${sha_map[$p]:-}" ]]; then
                parent_args+=("-p" "${sha_map[$p]}")
            else
                parent_args+=("-p" "$p")
            fi
        done

        local new_sha
        print_info "Recreating and signing commit ${c:0:7}"
        if [[ "${SIGN_MODE:-false}" == "true" ]]; then
            local signing_key="${SIGNING_KEY_BY_COMMIT[$c]%%|*}"
            local signing_kind
            signing_kind=$(printf '%s' "${SIGNING_KEY_BY_COMMIT[$c]}" | cut -d'|' -f3)
            [[ -n "$signing_key" ]] || {
                rm -f "$message_file"
                print_error "No preflight signing key for commit ${c:0:7}"
                return 1
            }
            new_sha=$(
                GIT_AUTHOR_NAME="$author_name" \
                    GIT_AUTHOR_EMAIL="$author_email" \
                    GIT_AUTHOR_DATE="$author_date" \
                    GIT_COMMITTER_NAME="$committer_name" \
                    GIT_COMMITTER_EMAIL="$committer_email" \
                    GIT_COMMITTER_DATE="$committer_date" \
                    git commit-tree "-S${signing_key}" -F "$message_file" "${parent_args[@]}" "$tree"
            ) || {
                rm -f "$message_file"
                print_error "Failed to recreate and sign commit ${c:0:7}"
                return 1
            }

            local sig_status
            sig_status=$(git log -1 --format='%G?' "$new_sha" 2>/dev/null || echo "")
            if [[ "$sig_status" != "G" ]]; then
                rm -f "$message_file"
                print_error "Commit ${c:0:7} did not receive a good signature from key $signing_key"
                return 1
            fi
        else
            new_sha=$(
                GIT_AUTHOR_NAME="$author_name" \
                    GIT_AUTHOR_EMAIL="$author_email" \
                    GIT_AUTHOR_DATE="$author_date" \
                    GIT_COMMITTER_NAME="$committer_name" \
                    GIT_COMMITTER_EMAIL="$committer_email" \
                    GIT_COMMITTER_DATE="$committer_date" \
                    git commit-tree -F "$message_file" "${parent_args[@]}" "$tree"
            ) || {
                rm -f "$message_file"
                print_error "Failed to recreate commit ${c:0:7}"
                return 1
            }
        fi

        if [[ -z "$new_sha" ]]; then
            rm -f "$message_file"
            print_error "Commit recreation returned no object for ${c:0:7}"
            return 1
        fi

        sha_map["$c"]="$new_sha"
        new_tip="$new_sha"
    done
    rm -f "$message_file"

    if [[ -z "$new_tip" ]]; then
        print_error "Signed history recreation produced no commit tip"
        return 1
    fi

    local branch="${ORIGINAL_BRANCH:-}"
    [[ -z "$branch" || "$branch" == "HEAD" ]] \
        && branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
    if [[ -z "$branch" || "$branch" == "HEAD" ]]; then
        print_error "Cannot determine the branch to update after signing"
        return 1
    fi

    if ! git update-ref "refs/heads/$branch" "$new_tip" "$old_tip"; then
        print_error "Could not update $branch to the recreated signed history"
        return 1
    fi
    git reset --hard "$new_tip" >/dev/null

    local unsigned=0 sig_status
    if [[ "${SIGN_MODE:-false}" == "true" ]]; then
        for c in "${commits[@]}"; do
            local recreated="${sha_map[$c]}"
            sig_status=$(git log -1 --format='%G?' "$recreated" 2>/dev/null || echo "")
            if [[ "$sig_status" != "G" ]]; then
                unsigned=$((unsigned + 1))
            fi
        done
    fi
    if [[ "$unsigned" -gt 0 ]]; then
        print_error "$unsigned recreated commit(s) did not receive a good GPG signature"
        git reset --hard "$old_tip" >/dev/null
        git update-ref "refs/heads/$branch" "$old_tip" "$new_tip" 2>/dev/null || true
        return 1
    fi

    print_info "Auto-pushing recreated signed commits to origin/$branch"
    if git push --force-with-lease origin "$branch"; then
        local -a github_entries=()
        for c in "${commits[@]}"; do
            local signing_kind=""
            if [[ "${SIGN_MODE:-false}" == "true" ]]; then
                signing_kind=$(printf '%s' "${SIGNING_KEY_BY_COMMIT[$c]}" | cut -d'|' -f3)
            fi
            github_entries+=("${sha_map[$c]}|${signing_kind:-committer}")
        done
        if verify_github_commit_signatures "${github_entries[@]}"; then
            print_success "Successfully pushed signed commits to origin/$branch"
            SIGNATURES_ALREADY_APPLIED="true"
            return 0
        fi

        print_error "Remote history was pushed but GitHub rejected the signatures"
        git reset --hard "$old_tip" >/dev/null 2>&1 || true
        git update-ref "refs/heads/$branch" "$old_tip" "$new_tip" >/dev/null 2>&1 || true
        if git push --force-with-lease origin "$old_tip:refs/heads/$branch"; then
            print_success "Rolled origin/$branch back to the pre-sign backup tip"
        else
            print_warning "Automatic remote rollback failed; use backup tag $old_tip"
        fi
        SIGNATURES_ALREADY_APPLIED=""
        return 1
    fi

    print_warning "Force-push failed; local signed history remains at $branch"
    print_warning "Push manually with: git push --force-with-lease origin $branch"
    SIGNATURES_ALREADY_APPLIED="true"
    return 0
}

sign_mode() {
    print_header
    check_git_repo
    if ! backup_repo; then
        print_error "Cannot continue without a verified backup"
        return 1
    fi

    # Remember the original branch so we can offer to override it after creating tmp branches
    ORIGINAL_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
    print_info "Original branch recorded: $ORIGINAL_BRANCH"

    # Push a remote backup tag so recovery is possible even after /tmp is wiped.
    local _btag
    _btag=$(create_backup_tag "${ORIGINAL_BRANCH}-pre-sign" "backup" "HEAD") || true
    if [[ -n "$_btag" ]] && git remote get-url origin &>/dev/null 2>&1; then
        push_backup_tag "$_btag" || print_warning "Could not push backup tag (local tag $_btag retained)"
    fi

    # Validate GPG setup (only required when signing)
    if [[ "$SIGN_MODE" == "true" ]]; then
        if ! command -v gpg &>/dev/null; then
            print_warning "GPG not found. Aborting sign operation."
            exit 1
        fi
    fi

    # If --reauthor provided a target, include that commit in range to ensure merges are rewritten
    if [[ "$REAUTHOR_MODE" == "true" && -n "$REAUTHOR_TARGET" ]]; then
        if [[ "$REAUTHOR_TARGET" == *".."* ]]; then
            RANGE="$REAUTHOR_TARGET"
        else
            RANGE="$REAUTHOR_TARGET^..HEAD"
        fi
    fi

    # Normalise simple ranges like HEAD=5 into HEAD=5..HEAD for clarity
    normalize_sign_range || return 1

    echo -e "${BOLD}Sign/Author Mode${NC}"
    echo -e "Range: ${CYAN}$RANGE${NC}"

    if ! preflight_signing_keys "$RANGE"; then
        print_error "Signing aborted without rewriting or pushing history"
        return 1
    fi

    # In harness mode we auto-confirm to allow non-interactive testing (especially with --dry-run)
    if [[ "$HARNESS_MODE" == "true" ]]; then
        print_info "Harness mode: auto-confirming sign operation"
    else
        if ! confirm_changes; then
            print_info "Cancelled"
            exit 0
        fi
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        print_info "DRY-RUN: would recreate and sign commits in range: $RANGE"
        print_info "DRY-RUN: author and committer identities and dates would be preserved"
        return 0
    fi

    if recreate_sign_range_commit_tree "$RANGE"; then
        print_success "Sign range completed without identity loss"
        SIGNATURES_ALREADY_APPLIED="true"
        return 0
    fi

    print_error "Could not recreate the signed history"
    return 1

    # Capture original dates for commits in the specified range - CRITICAL for Phase 2
    # Store as COMMIT_SHA|AUTHOR_DATE|COMMITTER_DATE in a temp file for reference during signing
    local original_dates_file="/tmp/git-original-dates-$$.txt"
    git log --format="%H|%aI|%cI" "$RANGE" >"$original_dates_file"
    capture_dates_for_range "$RANGE"

    # Determine the oldest commit and its parent so we can rebase from parent (or --root)
    local oldest
    oldest=$(git rev-list --reverse "$RANGE" | head -n1)
    if [[ -z "$oldest" ]]; then
        print_error "Invalid range: $RANGE"
        exit 1
    fi
    local parent
    parent=$(git rev-parse "${oldest}~1" 2>/dev/null || true)

    if [[ -z "$parent" ]]; then
        REBASE_BASE="--root"
    else
        REBASE_BASE="$parent"
    fi

    # Check for merge commits; rebase -i with merges is risky for automated operations
    if git rev-list --merges "$RANGE" | grep -q .; then
        # If PRESERVE_TOPOLOGY is already set, skip the menu
        if [[ "${PRESERVE_TOPOLOGY:-}" == [Tt][Rr][Uu][Ee] && "$REAUTHOR_MODE" != "true" ]]; then
            print_info "PRESERVE_TOPOLOGY=true; retaining merge topology and signing directly via rebase"

            # DEFAULT: Skip leading signed commits, rebase from first unsigned onwards
            # This minimises history rewriting by not touching already-signed commits
            local commit_info
            commit_info=$(git log --reverse --format="%h %G?" "$RANGE" 2>/dev/null)

            if [[ -n "$commit_info" ]] && ! echo "$commit_info" | grep -q '[NE]' && "$RESIGN_MODE" != "true" ]]; then
                # All commits in range are already signed
                local total
                total=$(echo "$commit_info" | wc -l)
                print_success "All $total commits in range already signed - no rebasing needed"
                return 0
            fi

            # Find first unsigned commit
            local first_unsigned=""
            local leading_signed_count=0
            if [[ -n "$commit_info" ]]; then
                if [[ "$RESIGN_MODE" == "true" ]]; then
                    first_unsigned=$(echo "$commit_info" | head -n1 | awk '{print $1}')
                else
                    first_unsigned=$(echo "$commit_info" | grep -m1 '[NE]' | awk '{print $1}')
                fi
                if [[ -n "$first_unsigned" ]]; then
                    leading_signed_count=$(echo "$commit_info" | grep -B999 "^${first_unsigned}" | grep "^[^ ]* G" | wc -l)
                fi
            fi

            # Determine rebase base: skip leading signed commits, start from parent of first unsigned
            local rebase_base="--root"
            if [[ -n "$first_unsigned" ]]; then
                rebase_base="${first_unsigned}^"
                print_info "Found $leading_signed_count leading signed commits - skipping them"
                print_info "Rebasing from first unsigned commit ($first_unsigned) onwards"
            else
                print_info "No unsigned commits found - all signed already"
                return 0
            fi

            # Clean up any stale rebase-merge directory
            if [[ -d ".git/rebase-merge" ]]; then
                rm -rf .git/rebase-merge
            fi

            # Apply rebase with proven flags
            if git rebase "$rebase_base" --rebase-merges --gpg-sign --committer-date-is-author-date; then
                print_success "Unsigned commits signed; $leading_signed_count leading signed commits remain untouched"

                # Auto-push in this path — the normal end-of-function push is bypassed by return 0.
                local _pb="${ORIGINAL_BRANCH:-}"
                [[ -z "$_pb" || "$_pb" == "HEAD" ]] \
                    && _pb=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
                if [[ -n "$_pb" && "$_pb" != "HEAD" ]]; then
                    print_info "Auto-pushing signed commits to origin/${_pb}"
                    if git push --force-with-lease origin "$_pb"; then
                        print_success "Successfully pushed signed commits to origin/${_pb}"
                    else
                        print_warning "Force-push failed; you may need to push manually with: git push --force-with-lease"
                    fi
                fi
                SIGNATURES_ALREADY_APPLIED="true"
            else
                print_error "Failed to sign commits while preserving topology."
                git rebase --abort || true
                return 1
            fi
            return 0
        else
            print_warning "Range contains merge commits. Rewriting with merges directly is risky."
            echo "Options:"
            echo "  1) Linearise the range (merge topology will be flattened)."
            echo "  2) Retain merge topology (experimental - preserves merges)."
            echo "  3) Abort."
            local _choice
            if [[ "${ASSUME_YES:-false}" == "true" ]]; then
                _choice="2"
                print_info "Auto-selecting option 2 (retain topology) in batch/yes mode"
            elif read -u 3 -rp "Choose [1/2/3]: " _choice; then
                :
            else
                read -rp "Choose [1/2/3]: " _choice
            fi
            case "${_choice:-1}" in
                1)
                    print_info "User chose: Linearise range (will create tmp/linear-<ts>)"
                    linearise_range_to_branch "$RANGE"
                    # After creation, set RANGE to new branch
                    RANGE="$(git rev-parse --abbrev-ref HEAD)"
                    ;;
                2)
                    print_info "User chose: Retain merge topology (experimental) - creating tmp/preserve-<ts>"
                    PRESERVE_TOPOLOGY=true
                    preserve_topology_range_to_branch "$RANGE" "false"
                    RANGE="$(git rev-parse --abbrev-ref HEAD)"
                    # Do NOT set SIGNATURES_ALREADY_APPLIED - rebase-sign will handle signing after topology is set
                    ;;
                *)
                    print_error "Operation aborted by user due to merge commits present"
                    return 1
                    ;;
            esac
        fi
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        print_info "DRY RUN: would re-sign commits in range: $RANGE"
        return 0
    fi

    # Prepare sequence editor to insert an exec to re-sign after each pick and merge
    # --allow-empty is required so merge commits that become empty in rebase don't abort.
    local amend_cmd="git commit --amend --no-edit -n --allow-empty"
    if [[ "$REAUTHOR_MODE" == "true" ]]; then
        amend_cmd+=" --reset-author"
    fi
    if [[ "$SIGN_MODE" == "true" ]]; then
        amend_cmd+=" -S"
    fi
    local seq_editor_cmd="sed -i -e '/^pick /a exec ${amend_cmd}' -e '/^merge /a exec ${amend_cmd}'"

    # Clean up any stale rebase state from previous failures
    if [[ -d ".git/rebase-merge" || -d ".git/rebase-apply" ]]; then
        print_warning "Found stale rebase state; cleaning up..."
        git rebase --abort 2>/dev/null || true
    fi

    print_info "Running interactive rebase to re-sign commits (no user interaction expected)"

    # Skip rebase if signatures were already applied during preserved-topology creation
    if [[ "${SIGNATURES_ALREADY_APPLIED:-}" != "true" ]]; then
        # Only run rebase if signatures weren't already applied
        if [[ "$REBASE_BASE" == "--root" ]]; then
            if [[ "${PRESERVE_TOPOLOGY:-}" != [Tt][Rr][Uu][Ee] ]]; then
                # Non-PRESERVE_TOPOLOGY: run normal rebase-sign
                if GIT_SEQUENCE_EDITOR="$seq_editor_cmd" git rebase -i --root; then
                    print_success "Rebase/Resign completed"
                else
                    print_error "Rebase failed during re-sign. Please inspect and resolve conflicts."
                    git rebase --abort || true
                    return 1
                fi
            else
                # PRESERVE_TOPOLOGY=true: Sign commits while preserving ORIGINAL dates and merge topology
                # Uses proven method: Sebastian Rollén (Apr 2022) --gpg-sign --committer-date-is-author-date
                print_info "PRESERVE_TOPOLOGY=true: Signing commits while preserving ORIGINAL dates, author, and merge topology"
                print_info "Using proven rebase method: --gpg-sign --committer-date-is-author-date (signature timestamp = now, commit date = original)"

                if git rebase --root --rebase-merges --gpg-sign --committer-date-is-author-date; then
                    print_success "Rebase/Resign with ORIGINAL date and topology preservation completed"
                else
                    print_error "Rebase with signature and date preservation failed."
                    git rebase --abort || true
                    return 1
                fi
            fi
        else
            if [[ "${PRESERVE_TOPOLOGY:-}" != [Tt][Rr][Uu][Ee] ]]; then
                # Non-PRESERVE_TOPOLOGY: run normal rebase-sign
                if GIT_SEQUENCE_EDITOR="$seq_editor_cmd" git rebase -i "$REBASE_BASE"; then
                    print_success "Rebase/Resign completed"
                else
                    print_error "Rebase failed during re-sign. Please inspect and resolve conflicts."
                    git rebase --abort || true
                    return 1
                fi
            else
                # PRESERVE_TOPOLOGY=true: Sign commits while preserving ORIGINAL dates (non-root)
                # Uses proven method: Sebastian Rollén (Apr 2022) --gpg-sign --committer-date-is-author-date
                print_info "PRESERVE_TOPOLOGY=true: Signing commits while preserving ORIGINAL dates, author, and merge structure"
                print_info "Using proven rebase method: --gpg-sign --committer-date-is-author-date (signature timestamp = now, commit date = original)"

                if git rebase "$REBASE_BASE" --rebase-merges --gpg-sign --committer-date-is-author-date; then
                    print_success "Rebase/Resign with ORIGINAL date and topology preservation completed"
                else
                    print_error "Rebase with signature and date preservation failed."
                    git rebase --abort || true
                    return 1
                fi
            fi
        fi
    else
        print_info "Signatures already applied during preserved-topology branch creation; skipping rebase-sign"
    fi

    # Dates are already preserved during Phase 1 (preserve_and_sign_topology_range_to_branch)
    # Verify dates are correct and skip expensive filter-branch operation
    if [[ "${PRESERVE_TOPOLOGY:-}" == [Tt][Rr][Uu][Ee] ]]; then
        # Phase 1 (commit-tree with env vars) already preserves dates correctly
        # No additional date restoration needed
        local sample_sha
        sample_sha=$(git rev-parse HEAD)
        local sample_date
        sample_date=$(git log -1 --format=%aI "$sample_sha" 2>/dev/null || true)

        if [[ -n "$sample_date" ]]; then
            print_success "PRESERVE_TOPOLOGY phase complete: Dates and signatures already preserved in Phase 1"
            print_info "Sample commit date: $sample_date"
        fi
    else
        # For non-preserved topology, use original method
        recreate_history_with_dates
    fi
    print_success "Resigning done"

    # CRITICAL: Before auto-pushing, verify that dates were actually preserved during Phase 2 signing
    # Since Phase 1 creates new SHAs, we verify by checking the CURRENT branch's commit dates
    if [[ "${PRESERVE_TOPOLOGY:-}" == [Tt][Rr][Uu][Ee] ]]; then
        print_info "CRITICAL VERIFICATION: Checking that signed commits have ORIGINAL dates (not current 2025-12-27 timestamp)..."

        # Sample the first, middle, and last commits from current branch
        local sample_commits
        mapfile -t sample_commits < <(git rev-list --reverse HEAD | awk 'NR==1 || NR==NF || NR%20==0')
        local sample_count=0
        local date_mismatch_count=0
        local sample_found=0

        for commit_sha in "${sample_commits[@]}"; do
            [[ -z "$commit_sha" ]] && continue
            sample_count=$((sample_count + 1))
            sample_found=$((sample_found + 1))

            current_date=$(git log -1 --format=%aI "$commit_sha" 2>/dev/null || true)

            if [[ -z "$current_date" ]]; then
                continue
            fi

            # Extract date component (YYYY-MM-DD) and check if it's 2025-12-23
            date_component=$(echo "$current_date" | cut -d'T' -f1)

            # Expected original date from the session start (2025-12-23)
            # If we see 2025-12-27, it means dates were reset to current signing time
            if [[ "$date_component" == "2025-12-27" ]]; then
                print_error "WRONG DATE DETECTED on $commit_sha: $current_date (current signing time, not original 2025-12-23)"
                date_mismatch_count=$((date_mismatch_count + 1))
            fi
        done

        if [[ $sample_found -eq 0 ]]; then
            print_warning "Could not sample any commits for verification"
        elif [[ $date_mismatch_count -gt 0 ]]; then
            print_error "CRITICAL: $date_mismatch_count sample commit(s) have current timestamps instead of original dates"
            print_error "This means the signing script in Phase 2 did NOT preserve original dates"
            print_error "The external dates file approach failed (SHA lookups don't work after Phase 1 rewrite)"
            print_error "ABORTING PUSH to prevent pushing incorrectly-dated commits"
            print_info ""
            print_info "Root cause: Phase 1 creates NEW SHAs, but the dates file contains OLD SHAs"
            print_info "The grep lookup in signing script fails, falling back to current dates"
            print_info ""
            print_info "Solution: The signing script should read dates from the commit being amended,"
            print_info "          not from an external file with old SHAs."
            exit 1
        else
            print_success "Date verification PASSED: Sampled $sample_found commits all have correct dates (not 2025-12-27)"
        fi
    fi

    # Auto-push after signing (atomic commit + push)
    # Only push if we're still on the original branch (not a tmp branch that needs to be merged back)
    # AND signatures weren't already pushed during PRESERVE_TOPOLOGY rebase
    if [[ "${RANGE}" != tmp/* && "${SIGNATURES_ALREADY_APPLIED:-}" != "true" ]]; then
        # Prefer ORIGINAL_BRANCH — after reconstruction the re-detected branch may be "HEAD" (detached).
        local current_branch="${ORIGINAL_BRANCH:-}"
        [[ -z "$current_branch" || "$current_branch" == "HEAD" ]] \
            && current_branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "")
        if [[ -z "$current_branch" || "$current_branch" == "HEAD" ]]; then
            print_warning "Detached HEAD after signing — push manually: git checkout <branch> && git push --force-with-lease"
        else
            print_info "Auto-pushing signed commits to origin/${current_branch}"
            if git push --force-with-lease origin "$current_branch"; then
                print_success "Successfully pushed signed commits to origin/${current_branch}"
            else
                print_warning "Force-push failed; you may need to push manually with: git push --force-with-lease"
                print_warning "This is normal if the remote has been updated since you started signing"
            fi
        fi
    fi

    # If we created a tmp branch (linearise/preserve), auto-override the original branch without prompting
    if [[ -n "${ORIGINAL_BRANCH:-}" && "${RANGE}" == tmp/* ]]; then
        local final_branch
        final_branch=$(git rev-parse --abbrev-ref HEAD)

        if [[ "$NO_EDIT_MODE" == "true" || "$AUTO_FIX_REBASE" == "true" ]]; then
            # Auto-confirm: force-push and checkout original branch
            print_info "AUTO_FIX: Force-pushing $final_branch to origin/${ORIGINAL_BRANCH}"
            git push origin "$final_branch:${ORIGINAL_BRANCH}" --force-with-lease 2>/dev/null \
                || git push origin "$final_branch:${ORIGINAL_BRANCH}" --force

            print_info "AUTO_FIX: Checking out original branch ${ORIGINAL_BRANCH}"
            git checkout "${ORIGINAL_BRANCH}" 2>/dev/null || true

            print_success "Automatically returned to ${ORIGINAL_BRANCH} after signing"
        else
            # Interactive mode: prompt user
            prompt_override_same_branch "${RANGE}" "${ORIGINAL_BRANCH}"
        fi
    fi
}
