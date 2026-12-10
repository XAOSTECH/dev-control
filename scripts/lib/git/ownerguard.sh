#!/usr/bin/env bash
#
# Dev-Control Shared Library: Git Repository Owner Guard
# Resolve live GitHub origin identity and compare it with MEMBERS.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

declare -gA OWNER_GUARD_REMOTE_STATE_CACHE=()
declare -gA OWNER_GUARD_REMOTE_ERROR_CACHE=()

owner_guard_resolve_repo() {
    local dir="${1:-.}"
    OWNER_GUARD_OWNER=""
    OWNER_GUARD_REPO=""
    OWNER_GUARD_NWO=""
    OWNER_GUARD_REMOTE=""

    OWNER_GUARD_REMOTE="$(git -C "$dir" config --get remote.origin.url 2>/dev/null || true)"
    if [[ "$OWNER_GUARD_REMOTE" =~ github\.com[/:]([^/]+)/(.+)$ ]]; then
        OWNER_GUARD_OWNER="${BASH_REMATCH[1]}"
        OWNER_GUARD_REPO="${BASH_REMATCH[2]}"
        OWNER_GUARD_REPO="${OWNER_GUARD_REPO%/}"
        OWNER_GUARD_REPO="${OWNER_GUARD_REPO%.git}"
        OWNER_GUARD_NWO="${OWNER_GUARD_OWNER}/${OWNER_GUARD_REPO}"
        [[ -n "$OWNER_GUARD_OWNER" && -n "$OWNER_GUARD_REPO" && "$OWNER_GUARD_REPO" != *"/"* ]] && return 0
    fi
    return 1
}

owner_guard_load_members() {
    OWNER_GUARD_MEMBERS=""

    local candidate
    for candidate in \
        "${DEV_CONTROL_DIR:-}/config/profiles/repoVars.env" \
        "${XDG_CONFIG_HOME:-$HOME/.config}/dev-control/repoVars.env"; do
        [[ -f "$candidate" ]] || continue
        OWNER_GUARD_MEMBERS="$(sed -n 's/^MEMBERS=//p' "$candidate" | head -1 | tr -d '"')"
        [[ -n "$OWNER_GUARD_MEMBERS" ]] && return 0
    done
    return 1
}

owner_guard_is_member() {
    local dir="${1:-.}"
    owner_guard_resolve_repo "$dir" || return 1

    owner_guard_load_members || return 1
    [[ -n "$OWNER_GUARD_MEMBERS" ]] || return 1

    IFS=',' read -ra members <<<"$OWNER_GUARD_MEMBERS"
    for member in "${members[@]}"; do
        member="${member#"${member%%[![:space:]]*}"}"
        member="${member%"${member##*[![:space:]]}"}"
        if [[ "${member,,}" == "${OWNER_GUARD_OWNER,,}" ]]; then
            return 0
        fi
    done
    return 1
}

owner_guard_inspect_remote() {
    local dir="${1:-.}"
    OWNER_GUARD_REMOTE_STATE="missing"
    OWNER_GUARD_REMOTE_ERROR=""

    owner_guard_resolve_repo "$dir" || return 1
    local cache_key="$OWNER_GUARD_NWO"
    if [[ -n "${OWNER_GUARD_REMOTE_STATE_CACHE[$cache_key]+set}" ]]; then
        OWNER_GUARD_REMOTE_STATE="${OWNER_GUARD_REMOTE_STATE_CACHE[$cache_key]}"
        OWNER_GUARD_REMOTE_ERROR="${OWNER_GUARD_REMOTE_ERROR_CACHE[$cache_key]:-}"
        [[ "$OWNER_GUARD_REMOTE_STATE" == "active" ]]
        return
    fi

    if ! command -v gh >/dev/null 2>&1; then
        OWNER_GUARD_REMOTE_STATE="gh-unavailable"
        OWNER_GUARD_REMOTE_STATE_CACHE[$cache_key]="gh-unavailable"
        OWNER_GUARD_REMOTE_ERROR_CACHE[$cache_key]=""
        return 1
    fi

    local is_archived
    if is_archived="$(gh repo view "$OWNER_GUARD_NWO" --json isArchived --jq '.isArchived' 2>&1)"; then
        if [[ "$is_archived" == "true" ]]; then
            OWNER_GUARD_REMOTE_STATE="archived"
        else
            OWNER_GUARD_REMOTE_STATE="active"
        fi
        OWNER_GUARD_REMOTE_STATE_CACHE[$cache_key]="$OWNER_GUARD_REMOTE_STATE"
        OWNER_GUARD_REMOTE_ERROR_CACHE[$cache_key]=""
        return 0
    fi

    OWNER_GUARD_REMOTE_ERROR="$is_archived"
    local error_lower="${is_archived,,}"
    if [[ "$error_lower" =~ bad[[:space:]]credentials|authentication|required|not[[:space:]]logged|401 ]]; then
        OWNER_GUARD_REMOTE_STATE="auth-failed"
    elif [[ "$error_lower" =~ 403|forbidden|permission|insufficient|resource[[:space:]]not[[:space:]]accessible|scope ]]; then
        OWNER_GUARD_REMOTE_STATE="forbidden"
    elif [[ "$error_lower" =~ 404|not[[:space:]]found|could[[:space:]]not[[:space:]]resolve|repository[[:space:]]not[[:space:]]found|does[[:space:]]not[[:space:]]exist ]]; then
        OWNER_GUARD_REMOTE_STATE="unavailable"
    else
        OWNER_GUARD_REMOTE_STATE="unknown"
    fi
    OWNER_GUARD_REMOTE_STATE_CACHE[$cache_key]="$OWNER_GUARD_REMOTE_STATE"
    OWNER_GUARD_REMOTE_ERROR_CACHE[$cache_key]="$OWNER_GUARD_REMOTE_ERROR"
    return 1
}

owner_guard_is_archived() {
    local dir="${1:-.}"
    owner_guard_inspect_remote "$dir" || true
    [[ "$OWNER_GUARD_REMOTE_STATE" == "archived" ]]
}

owner_guard_is_pruned_dir() {
    local dir="${1:-.}"
    shift
    local normalized="${dir#./}"
    normalized="/${normalized#/}/"

    case "$normalized" in
        */.git/* | */.git) return 0 ;;
        */node_modules/* | */node_modules) return 0 ;;
        */vendor/* | */vendor) return 0 ;;
        */.venv/* | */.venv) return 0 ;;
        */venv/* | */venv) return 0 ;;
        */target/* | */target) return 0 ;;
        */dist/* | */dist) return 0 ;;
        */coverage/* | */coverage) return 0 ;;
        */.cache/* | */.cache) return 0 ;;
        */.tmp/* | */.tmp) return 0 ;;
        */.temp/* | */.temp) return 0 ;;
        */.bak/* | */.bak) return 0 ;;
        */.archive/* | */.archive) return 0 ;;
        */build/* | */build) return 0 ;;
        */_deps/* | */_deps) return 0 ;;
    esac

    local skip
    for skip in "$@"; do
        skip="${skip#./}"
        skip="${skip%/}"
        [[ -n "$skip" ]] || continue
        if [[ "$dir" == "$skip" || "$dir" == "./$skip" || "$dir" == "$skip/"* || "$dir" == "./$skip/"* || "$(basename "$dir")" == "$skip" ]]; then
            return 0
        fi
    done
    return 1
}

owner_guard_discover_git_dirs() {
    local root="${1:-.}"
    if [[ $# -gt 0 ]]; then
        shift
    fi
    find "$root" -mindepth 1 -type d \
        \( -name node_modules -o -name vendor -o -name .venv -o -name venv -o -name target -o -name dist -o -name coverage -o -name .cache -o -name .tmp -o -name .temp -o -name tmp -o -name temp -o -name .archive -o -name .bak -o -name build -o -name _deps -o -name .git \) -prune \
        -o -exec test -e '{}/.git' ';' -print \
        | while IFS= read -r repo_dir; do
            owner_guard_is_pruned_dir "$repo_dir" "$@" || printf '%s\n' "$repo_dir"
        done
}
