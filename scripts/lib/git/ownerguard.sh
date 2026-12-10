#!/usr/bin/env bash
#
# Dev-Control Shared Library: Git Repository Owner Guard
# Resolve live GitHub origin identity and compare it with MEMBERS.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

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
        OWNER_GUARD_REPO="${OWNER_GUARD_REPO%.git}"
        OWNER_GUARD_REPO="${OWNER_GUARD_REPO%/}"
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

owner_guard_is_archived() {
    local dir="${1:-.}"
    owner_guard_resolve_repo "$dir" || return 1
    command -v gh >/dev/null 2>&1 || return 1
    gh repo view "$OWNER_GUARD_NWO" --json isArchived --jq '.isArchived' 2>/dev/null | grep -qx 'true'
}

owner_guard_discover_git_dirs() {
    local root="${1:-.}"
    find "$root" -mindepth 1 -maxdepth 5 -type d \
        \( -name node_modules -o -name vendor -o -name .bak -o -name .tmp -o -name .temp -o -name .archive -o -name build -o -name _deps -o -name .git \) -prune \
        -o -exec test -e '{}/.git' ';' -print
}
