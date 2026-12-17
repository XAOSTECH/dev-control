#!/usr/bin/env bash
#
# Dev-Control README generation library
# Sourced by template-loading.sh to populate README/docs templates.
#
# Placeholders are discovered dynamically from the template ({{TOKEN}}), so a user can extend a template with new tokens and they are picked up without any code change. Each token resolves, in order, from a same-named variable already collected upstream, a git-config cache, an interactive prompt (skipped with
# --defaults), or empty. The result carries no leftover literal placeholders.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

# List the unique {{TOKEN}} placeholder names found in a file.
readme_extract_placeholders() {
    local file="$1"
    grep -oE '\{\{[A-Z0-9_]+\}\}' "$file" 2>/dev/null | sed 's/^{{//; s/}}$//' | sort -u
}

# Map a token to its git-config cache key: WHY_PROJECT -> dc-init.why-project
_readme_cfg_key() {
    local lower="${1,,}"
    echo "dc-init.${lower//_/-}"
}

# Turn a token into a human prompt label: WHY_PROJECT -> "Why project"
_readme_label() {
    local words="${1//_/ }"
    words="${words,,}"
    echo "${words^}"
}

# Resolve one placeholder into the variable named by $2.
# A token whose same-named variable is already declared (e.g. set by collect_project_info) is used as-is and never re-prompted; only genuinely new tokens fall through to cache, prompt or empty.
readme_resolve_placeholder() {
    local token="$1" __outvar="$2"
    if declare -p "$token" &>/dev/null; then
        printf -v "$__outvar" '%s' "${!token}"
        return
    fi
    local val=""
    if [[ -d .git ]]; then
        val="$(git config --local "$(_readme_cfg_key "$token")" 2>/dev/null || true)"
    fi
    if [[ -z "$val" && "${DEFAULTS_ONLY:-false}" != "true" && -t 0 ]]; then
        local input
        read -rp "  $(_readme_label "$token"): " input || input=""
        if [[ -n "$input" ]]; then
            val="$input"
            [[ -d .git ]] && git config --local "$(_readme_cfg_key "$token")" "$input" 2>/dev/null || true
        fi
    fi
    printf -v "$__outvar" '%s' "$val"
}

# Resolve the workflow and branch used by README CI status badges. Prefer the
# repository's normal Bash lint workflow, then tests, build or CodeQL; default
# to bash-lint for repositories that will install the standard template.
readme_resolve_ci_badge_values() {
    CI_WORKFLOW="bash-lint.yml"
    CI_BRANCH="main"

    if [[ -d .git ]]; then
        local branch
        branch=$(git branch --show-current 2>/dev/null || true)
        if [[ "$branch" == "main" || "$branch" == "master" || "$branch" == "Main" || "$branch" == "Master" ]]; then
            CI_BRANCH="$branch"
        fi
    fi

    if [[ -f ".github/workflows/bash-lint.yml" ]]; then
        CI_WORKFLOW="bash-lint.yml"
    elif [[ -f ".github/workflows/test.yml" ]]; then
        CI_WORKFLOW="test.yml"
    elif [[ -f ".github/workflows/build.yml" ]]; then
        CI_WORKFLOW="build.yml"
    elif [[ -f ".github/workflows/codeql.yml" ]]; then
        CI_WORKFLOW="codeql.yml"
    fi
}

# Populate a template into a destination, resolving every discovered placeholder.
readme_apply() {
    local template="$1" dest="$2"
    if [[ ! -f "$template" ]]; then
        print_warning "Template not found: $template"
        return 1
    fi
    mkdir -p "$(dirname "$dest")"

    readme_resolve_licence_type

    readme_resolve_ci_badge_values

    # Derive the licence badge token so {{LICENSE_TYPE_BADGE}} resolves to a static shields badge (a literal '-' must be doubled, e.g. GPL-3.0 -> GPL--3.0).
    LICENSE_TYPE_BADGE="${LICENCE_TYPE:-${LICENSE_TYPE:-}}"
    LICENSE_TYPE_BADGE="${LICENSE_TYPE_BADGE//-/--}"

    local sed_args=() token value esc
    while IFS= read -r token; do
        [[ -z "$token" ]] && continue
        readme_resolve_placeholder "$token" value
        esc="${value//&/\\&}"
        esc="${esc//|/\\|}"
        sed_args+=(-e "s|{{${token}}}|${esc}|g")
    done < <(readme_extract_placeholders "$template")

    if [[ ${#sed_args[@]} -gt 0 ]]; then
        sed "${sed_args[@]}" "$template" >"$dest"
    else
        cp "$template" "$dest"
    fi
    print_success "Created: $dest"
}

# Install every docs-templates/*.md into <target>/docs/ with placeholders resolved.
readme_install_docs() {
    local target_dir="$1"
    local docs_dir="$DEV_CONTROL_DIR/docs-templates"

    print_info "Installing documentation templates to docs/..."
    mkdir -p "$target_dir/docs"

    local file
    for file in "$docs_dir"/*.md; do
        [[ -f "$file" ]] && readme_apply "$file" "$target_dir/docs/$(basename "$file")"
    done
}

# Resolve the repository licence before badge generation. Prefer explicit metadata, then local licence/cache/GitHub detection. Never emit "unknown" when an existing
# README badge already identifies a licence.
readme_resolve_licence_type() {
    local candidate="${LICENCE_TYPE:-${LICENSE_TYPE:-}}"
    candidate="${candidate//[[:space:]]/}"
    candidate="${candidate,,}"

    if [[ -n "$candidate" && "$candidate" != "unknown" && "$candidate" != "none" && "$candidate" != "null" && "$candidate" != "n/a" ]]; then
        case "$candidate" in
            gpl3 | gplv3 | gpl-3 | gpl-3.0 | gpl-3.0-only) candidate="GPL-3.0" ;;
            gpl2 | gplv2 | gpl-2 | gpl-2.0 | gpl-2.0-only) candidate="GPL-2.0" ;;
            apache2 | apache-2 | apache-2.0) candidate="Apache-2.0" ;;
            mit) candidate="MIT" ;;
            bsd3 | bsd-3 | bsd-3-clause) candidate="BSD-3-Clause" ;;
            bsd2 | bsd-2 | bsd-2-clause) candidate="BSD-2-Clause" ;;
            mpl2 | mpl-2 | mpl-2.0) candidate="MPL-2.0" ;;
            isc) candidate="ISC" ;;
        esac
    else
        candidate=""
    fi

    if [[ -z "$candidate" && -d .git ]]; then
        candidate=$(git config --local dc-init.licence-type 2>/dev/null || true)
        case "${candidate,,}" in
            unknown | none | null | n/a | "") candidate="" ;;
        esac
    fi

    if [[ -z "$candidate" ]] && declare -F detect_license_from_file >/dev/null 2>&1; then
        detect_license_from_file
        candidate="${LICENCE_TYPE:-}"
    fi

    if [[ -z "$candidate" ]]; then
        for license_file in LICENSE LICENCE LICENSE.md LICENCE.md LICENSE.txt LICENCE.txt; do
            [[ -f "$license_file" ]] || continue
            local head
            head=$(head -5 "$license_file" 2>/dev/null || true)
            if [[ "$head" == *"GNU GENERAL PUBLIC LICENSE"* && ("$head" == *"Version 3"* || "$head" == *"v3"*) ]]; then
                candidate="GPL-3.0"
            elif [[ "$head" == *"GNU GENERAL PUBLIC LICENSE"* && ("$head" == *"Version 2"* || "$head" == *"v2"*) ]]; then
                candidate="GPL-2.0"
            elif [[ "$head" == *"Apache"* && "$head" == *"Version 2.0"* ]]; then
                candidate="Apache-2.0"
            elif [[ "$head" == *"MIT"* ]]; then
                candidate="MIT"
            elif [[ "$head" == *"BSD 3-Clause"* ]]; then
                candidate="BSD-3-Clause"
            elif [[ "$head" == *"Mozilla Public License"* && "$head" == *"2.0"* ]]; then
                candidate="MPL-2.0"
            elif [[ "$head" == *"ISC"* ]]; then
                candidate="ISC"
            fi
            [[ -n "$candidate" ]] && break
        done
    fi

    if [[ -z "$candidate" ]] && command -v gh >/dev/null 2>&1 && [[ -n "${ORG_NAME:-}" && -n "${REPO_SLUG:-}" ]]; then
        local gh_licence
        gh_licence=$(gh repo view "${ORG_NAME}/${REPO_SLUG}" --json licenseInfo --jq '.licenseInfo.key' 2>/dev/null || true)
        case "${gh_licence:-}" in
            gpl-3.0) candidate="GPL-3.0" ;;
            gpl-2.0) candidate="GPL-2.0" ;;
            apache-2.0) candidate="Apache-2.0" ;;
            mit) candidate="MIT" ;;
            bsd-3-clause) candidate="BSD-3-Clause" ;;
            bsd-2-clause) candidate="BSD-2-Clause" ;;
            mpl-2.0) candidate="MPL-2.0" ;;
            isc) candidate="ISC" ;;
        esac
    fi

    if [[ -z "$candidate" ]]; then
        local readme_file
        for readme_file in README.md docs/README.md; do
            [[ -f "$readme_file" ]] || continue
            if grep -qiE 'badge/(licence|license)-GPL--3\.0|badge/(licence|license)-GPL-3\.0|license-GPL3|licence-GPL3' "$readme_file"; then
                candidate="GPL-3.0"
            elif grep -qiE 'badge/(licence|license)-MIT|license-MIT|licence-MIT' "$readme_file"; then
                candidate="MIT"
            elif grep -qiE 'badge/(licence|license)-Apache--2\.0|badge/(licence|license)-Apache-2\.0|license-Apache2|licence-Apache2' "$readme_file"; then
                candidate="Apache-2.0"
            elif grep -qiE 'badge/(licence|license)-BSD--3-Clause|badge/(licence|license)-BSD-3-Clause|license-BSD3|licence-BSD3' "$readme_file"; then
                candidate="BSD-3-Clause"
            fi
            [[ -n "$candidate" ]] && break
        done
    fi

    LICENCE_TYPE="$candidate"
}

# Replace the first <p align="center">…</p> block after the H1 with the current repo's standard badge row. Removes duplicate badge blocks (old-format or double-inserted).
readme_insert_badges() {
    local first_arg="${1:-docs/README.md}"

    readme_resolve_licence_type
    readme_resolve_ci_badge_values

    # Patch both supported README locations only when present. Do not create a docs/README solely for a badge-only update when the repository uses root README.
    if [[ "${README_BADGES_SINGLE:-false}" != "true" ]]; then
        local patched=false
        if [[ -f "README.md" ]]; then
            README_BADGES_SINGLE=true readme_insert_badges "README.md"
            patched=true
        fi
        if [[ -f "docs/README.md" ]]; then
            README_BADGES_SINGLE=true readme_insert_badges "docs/README.md"
            patched=true
        fi
        if [[ "$patched" == "false" ]]; then
            README_BADGES_SINGLE=true readme_insert_badges "$first_arg"
        fi
        return
    fi

    local readme_path="$first_arg"
    local tmp
    tmp=$(mktemp)

    # Static known-licence shield; '-' must be doubled for shields.io badge/ endpoint.
    local _lic_badge="${LICENCE_TYPE:-${LICENSE_TYPE:-}}"
    if [[ -z "$_lic_badge" ]]; then
        _lic_badge=""
    fi
    _lic_badge="${_lic_badge//-/--}"

    local badges
    badges=$(
        cat <<'EOF'
<p align="center">
  <a href="{{REPO_URL}}"><img alt="GitHub repo" src="https://img.shields.io/badge/GitHub-{{ORG_NAME}}%2F{{REPO_SLUG}}-181717?style=for-the-badge&logo=github"></a>
  <a href="{{REPO_URL}}/releases"><img alt="GitHub release" src="https://img.shields.io/github/v/release/{{ORG_NAME}}/{{REPO_SLUG}}?style=for-the-badge&logo=semantic-release&color=blue"></a>
  <a href="{{REPO_URL}}/blob/main/LICENSE"><img alt="Licence" src="https://img.shields.io/badge/licence-{{LICENSE_TYPE_BADGE}}-green?style=for-the-badge"></a>
</p>
<p align="center">
  <a href="{{REPO_URL}}/actions/workflows/{{CI_WORKFLOW}}"><img alt="CI Status" src="{{REPO_URL}}/actions/workflows/{{CI_WORKFLOW}}/badge.svg?branch={{CI_BRANCH}}"></a>
  <a href="{{REPO_URL}}/issues"><img alt="Issues" src="https://img.shields.io/github/issues/{{ORG_NAME}}/{{REPO_SLUG}}?style=flat-square&logo=github&color=yellow"></a>
  <a href="{{REPO_URL}}/pulls"><img alt="Pull Requests" src="https://img.shields.io/github/issues-pr/{{ORG_NAME}}/{{REPO_SLUG}}?style=flat-square&logo=github&color=purple"></a>
  <a href="{{REPO_URL}}/stargazers"><img alt="Stars" src="https://img.shields.io/github/stars/{{ORG_NAME}}/{{REPO_SLUG}}?style=flat-square&logo=github&color=gold"></a>
</p>
<p align="center">
  <img alt="Last Commit" src="https://img.shields.io/github/last-commit/{{ORG_NAME}}/{{REPO_SLUG}}?style=flat-square&logo=git&colour=blue">
  <img alt="Stability" src="https://img.shields.io/badge/stability-{{STABILITY}}-{{STABILITY_COLOR}}?style=flat-square">
  <img alt="Maintenance" src="https://img.shields.io/maintenance/yes/{{CURRENT_YEAR}}?style=flat-square">
</p>
EOF
    )
    badges="${badges//\{\{REPO_URL\}\}/$REPO_URL}"
    badges="${badges//\{\{ORG_NAME\}\}/$ORG_NAME}"
    badges="${badges//\{\{REPO_SLUG\}\}/$REPO_SLUG}"
    badges="${badges//\{\{LICENSE_TYPE_BADGE\}\}/$_lic_badge}"
    badges="${badges//\{\{CI_WORKFLOW\}\}/$CI_WORKFLOW}"
    badges="${badges//\{\{CI_BRANCH\}\}/$CI_BRANCH}"
    badges="${badges//\{\{STABILITY\}\}/${STABILITY:-experimental}}"
    badges="${badges//\{\{STABILITY_COLOR\}\}/${STABILITY_COLOR:-orange}}"
    badges="${badges//\{\{CURRENT_YEAR\}\}/$(date +%Y)}"

    if [[ ! -f "$readme_path" ]]; then
        mkdir -p "$(dirname "$readme_path")"
        if [[ -f "$DEV_CONTROL_DIR/docs-templates/README.md" ]]; then
            readme_apply "$DEV_CONTROL_DIR/docs-templates/README.md" "$readme_path"
        else
            echo -e "# $PROJECT_NAME\n" >"$readme_path"
        fi
    fi

    # State machine phases:
    #   pre_h1            – emit everything until H1; on H1 emit badge block then enter after_h1
    #   after_h1          – skip blanks/comments; on first <p> enter checking_first_p; on other content → rest
    #   checking_first_p  – buffer the first <p>…</p>; keep it if NOT the badge block, drop if badge
    #   post_first_p      – buffer blanks; check each subsequent <p> for duplicate badge content
    #   checking_p        – buffer subsequent <p>…</p>; keep if not badge, drop if duplicate badge
    #   rest              – print everything unchanged
    # ENVIRON["BADGE"] passes the multi-line badge string safely across the shell→awk boundary.
    BADGE="$badges" awk '
    BEGIN {
        new_b = ENVIRON["BADGE"]
        phase="pre_h1"; pending=""; checking_first_p=0; checking_p=0; is_badge_p=0; p_buf=""; skip_one_blank=0
    }
    # First <p> after H1: read it fully, keep it only if it is NOT the badge block.
    checking_first_p==1 {
        p_buf = p_buf $0 "\n"
        if (/GitHub repo|CI Status|Issues|Pull Requests|Stars|Last Commit|Stability|Maintenance|Shell/) is_badge_p=1
        if (/<\/p>/) {
            checking_first_p=0
            if (!is_badge_p) printf "%s", p_buf
            else skip_one_blank=1
            p_buf=""; is_badge_p=0; phase="post_first_p"
        }
        next
    }
    # Subsequent <p> blocks: keep unless they are a duplicate badge block.
    checking_p==1 {
        p_buf = p_buf $0 "\n"
        if (/GitHub repo|CI Status|Issues|Pull Requests|Stars|Last Commit|Stability|Maintenance|Shell/) is_badge_p=1
        if (/<\/p>/) {
            checking_p=0
            if (!is_badge_p) { printf "%s", pending; printf "%s", p_buf }
            pending=""; p_buf=""; is_badge_p=0
        }
        next
    }
    phase=="pre_h1" {
        if (/^#[[:space:]]/) { print; print ""; print new_b; print ""; phase="after_h1" }
        else print
        next
    }
    phase=="after_h1" {
        if (/^---$/ || /^##[[:space:]]/) { phase="rest"; print; next }
        if (/^[[:space:]]*$/ || /^<!--/) { next }
        if (/^<p /) {
            p_buf = $0 "\n"; is_badge_p = 0
            if (/GitHub repo|CI Status|Issues|Pull Requests|Stars|Last Commit|Stability|Maintenance|Shell/) is_badge_p = 1
            if (/<\/p>/) {
                if (!is_badge_p) printf "%s", p_buf
                else skip_one_blank=1
                p_buf = ""; is_badge_p = 0; phase = "post_first_p"
            } else {
                checking_first_p = 1
            }
            next
        }
        phase="rest"; print; next
    }
    phase=="post_first_p" {
        if (/^---$/ || /^##[[:space:]]/) {
            if (pending!="") printf "%s", pending
            pending=""; phase="rest"; print; next
        }
        if (/^[[:space:]]*$/) {
            if (skip_one_blank) { skip_one_blank=0; next }
            pending=pending"\n"; next
        }
        if (/^<!--/) { next }
        if (/^<p /) {
            p_buf = $0 "\n"; is_badge_p = 0
            if (/GitHub repo|CI Status|Issues|Pull Requests|Stars|Last Commit|Stability|Maintenance|Shell/) is_badge_p = 1
            if (/<\/p>/) {
                if (!is_badge_p) { printf "%s", pending; printf "%s", p_buf }
                pending = ""; p_buf = ""; is_badge_p = 0
            } else {
                checking_p = 1
            }
            next
        }
        if (pending!="") { printf "%s", pending; pending="" }
        phase="rest"; print; next
    }
    phase=="rest" { print; next }
    { print; next }
    ' "$readme_path" >"$tmp"

    # Only write back when something actually changed (idempotent)
    if ! diff -q "$readme_path" "$tmp" >/dev/null 2>&1; then
        mv "$tmp" "$readme_path"
        print_success "Updated badge block in $readme_path"
    else
        rm -f "$tmp"
        print_info "Badge block unchanged in $readme_path"
    fi
}
