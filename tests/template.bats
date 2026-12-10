#!/usr/bin/env bats
#
# Tests for scripts/template-loading.sh — specifically the helper functions
# that run without a full interactive session: describe_template_choices,
# process_template placeholder substitution, and install_workflows_templates
# file filtering.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

# Source template-loading.sh with main() stubbed out so the script doesn't
# actually execute on load.
_load_tpl() {
    # shellcheck disable=SC1090
    bash -c 'main() { :; }; source '"$BATS_TEST_DIRNAME/../scripts/template-loading.sh"'; '"$1"
}

LOADER="$BATS_TEST_DIRNAME/../scripts/template-loading.sh"
DC_DIR="$BATS_TEST_DIRNAME/.."

# ============================================================================
# describe_template_choices
# ============================================================================

@test "describe_template_choices: 'A' returns 'all templates'" {
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        build_template_folders
        describe_template_choices 'A'
    "
    assert_success
    assert_output "all templates"
}

@test "describe_template_choices: 'a' (lowercase) also returns 'all templates'" {
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        build_template_folders
        describe_template_choices 'a'
    "
    assert_success
    assert_output "all templates"
}

@test "describe_template_choices: single numeric token returns folder name" {
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        build_template_folders
        describe_template_choices '2'
    "
    assert_success
    # slot 2 is 'workflows' (docs is 1, workflows is 2 in standard order)
    assert_output --partial "workflows"
}

@test "describe_template_choices: '1AX' does not trigger 'all templates'" {
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        build_template_folders
        describe_template_choices '1AX'
    "
    assert_success
    refute_output "all templates"
}

@test "describe_template_choices: '1,2' returns both folder names" {
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        build_template_folders
        describe_template_choices '1,2'
    "
    assert_success
    assert_output --partial "docs"
    assert_output --partial "workflows"
}

# ============================================================================
# process_template — placeholder substitution
# ============================================================================

setup() {
    WORK_DIR=$(mktemp -d)
    SRC="$WORK_DIR/tpl.yml"
    DEST="$WORK_DIR/out.yml"
}

teardown() {
    rm -rf "$WORK_DIR"
}

@test "process_template substitutes {{PROJECT_NAME}}" {
    printf 'name: {{PROJECT_NAME}}\n' > "$SRC"
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        PROJECT_NAME='my-project'
        REPO_SLUG='' ORG_NAME='' REPO_URL='' SHORT_DESCRIPTION='' LONG_DESCRIPTION=''
        LICENCE_TYPE='' STABILITY='' STABILITY_COLOR='' CURRENT_YEAR=2026
        BOT_NAME='' BOT_EMAIL='' BOT_APP_ID_SECRET='' BOT_CLIENT_ID_SECRET=''
        BOT_PRIVATE_KEY_SECRET='' GPG_PRIVATE_KEY_SECRET='' GPG_PASSPHRASE_SECRET=''
        USER_TOKEN_SECRET='' COPILOT_AGENT_TOKEN_SECRET='' SECURITY_APP_ID_SECRET='' SECURITY_CLIENT_ID_SECRET=''
        SECURITY_PRIVATE_KEY_SECRET=''
        process_template '$SRC' '$DEST'
        cat '$DEST'
    "
    assert_success
    assert_output --partial "name: my-project"
}

@test "process_template: BOT_CLIENT_ID_SECRET falls back to BOT_APP_ID_SECRET" {
    printf '{{BOT_CLIENT_ID_SECRET}}\n' > "$SRC"
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        PROJECT_NAME='' REPO_SLUG='' ORG_NAME='' REPO_URL='' SHORT_DESCRIPTION=''
        LONG_DESCRIPTION='' LICENCE_TYPE='' STABILITY='' STABILITY_COLOR='' CURRENT_YEAR=2026
        BOT_NAME='' BOT_EMAIL='' BOT_APP_ID_SECRET='MY_APP_SECRET' BOT_CLIENT_ID_SECRET=''
        BOT_PRIVATE_KEY_SECRET='' GPG_PRIVATE_KEY_SECRET='' GPG_PASSPHRASE_SECRET=''
        USER_TOKEN_SECRET='' SECURITY_APP_ID_SECRET='' SECURITY_CLIENT_ID_SECRET=''
        SECURITY_PRIVATE_KEY_SECRET=''
        process_template '$SRC' '$DEST'
        cat '$DEST'
    "
    assert_success
    assert_output --partial "MY_APP_SECRET"
}

@test "process_template: explicit BOT_CLIENT_ID_SECRET takes precedence over BOT_APP_ID_SECRET" {
    printf '{{BOT_CLIENT_ID_SECRET}}\n' > "$SRC"
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        PROJECT_NAME='' REPO_SLUG='' ORG_NAME='' REPO_URL='' SHORT_DESCRIPTION=''
        LONG_DESCRIPTION='' LICENCE_TYPE='' STABILITY='' STABILITY_COLOR='' CURRENT_YEAR=2026
        BOT_NAME='' BOT_EMAIL='' BOT_APP_ID_SECRET='OLD_SECRET' BOT_CLIENT_ID_SECRET='NEW_CLIENT_ID'
        BOT_PRIVATE_KEY_SECRET='' GPG_PRIVATE_KEY_SECRET='' GPG_PASSPHRASE_SECRET=''
        USER_TOKEN_SECRET='' SECURITY_APP_ID_SECRET='' SECURITY_CLIENT_ID_SECRET=''
        SECURITY_PRIVATE_KEY_SECRET=''
        process_template '$SRC' '$DEST'
        cat '$DEST'
    "
    assert_success
    assert_output --partial "NEW_CLIENT_ID"
}

@test "process_template: COPILOT_AGENT_TOKEN_SECRET is substituted" {
    printf '{{COPILOT_AGENT_TOKEN_SECRET}}\n' > "$SRC"
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        PROJECT_NAME='' REPO_SLUG='' ORG_NAME='' REPO_URL='' SHORT_DESCRIPTION=''
        LONG_DESCRIPTION='' LICENCE_TYPE='' STABILITY='' STABILITY_COLOR='' CURRENT_YEAR=2026
        BOT_NAME='' BOT_EMAIL='' BOT_APP_ID_SECRET='' BOT_CLIENT_ID_SECRET=''
        BOT_PRIVATE_KEY_SECRET='' GPG_PRIVATE_KEY_SECRET='' GPG_PASSPHRASE_SECRET=''
        USER_TOKEN_SECRET='XB_UT' COPILOT_AGENT_TOKEN_SECRET='COPILOT_AGENT_TOKEN'
        SECURITY_APP_ID_SECRET='' SECURITY_CLIENT_ID_SECRET='' SECURITY_PRIVATE_KEY_SECRET=''
        process_template '$SRC' '$DEST'
        cat '$DEST'
    "
    assert_success
    assert_output --partial "COPILOT_AGENT_TOKEN"
}

@test "process_template: {{LICENCE_TYPE_BADGE}} encodes dashes as double-dash" {
    printf '{{LICENCE_TYPE_BADGE}}\n' > "$SRC"
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        PROJECT_NAME='' REPO_SLUG='' ORG_NAME='' REPO_URL='' SHORT_DESCRIPTION=''
        LONG_DESCRIPTION='' LICENCE_TYPE='GPL-3.0' STABILITY='' STABILITY_COLOR='' CURRENT_YEAR=2026
        BOT_NAME='' BOT_EMAIL='' BOT_APP_ID_SECRET='' BOT_CLIENT_ID_SECRET=''
        BOT_PRIVATE_KEY_SECRET='' GPG_PRIVATE_KEY_SECRET='' GPG_PASSPHRASE_SECRET=''
        USER_TOKEN_SECRET='' SECURITY_APP_ID_SECRET='' SECURITY_CLIENT_ID_SECRET=''
        SECURITY_PRIVATE_KEY_SECRET=''
        process_template '$SRC' '$DEST'
        cat '$DEST'
    "
    assert_success
    assert_output --partial "GPL--3.0"
}

# ============================================================================
# install_workflows_templates — skips init.yml and remote-init.yml
# Tests inspect the template source directory directly rather than running
# the full install (which processes 20+ large files and is expensive).
# ============================================================================

@test "workflows-templates/ does not contain central-loader.yml (dev-control-only)" {
    # central-loader.yml is intentionally absent from the template folder
    run bash -c "ls '$DC_DIR/workflows-templates/'"
    assert_success
    refute_output --partial "central-loader.yml"
}

@test "workflows-templates/ contains dependabot-automerge.yml" {
    run bash -c "ls '$DC_DIR/workflows-templates/'"
    assert_success
    assert_output --partial "dependabot-automerge.yml"
}

@test "workflows-templates/ contains validate-pr.yml" {
    run bash -c "ls '$DC_DIR/workflows-templates/'"
    assert_success
    assert_output --partial "validate-pr.yml"
}

@test "workflows-templates/ contains static.yml and test.yml" {
    run bash -c "ls '$DC_DIR/workflows-templates/'"
    assert_success
    assert_output --partial "static.yml"
    assert_output --partial "test.yml"
}

@test "install_workflows_templates skips init.yml and remote-init.yml (code inspection)" {
    # Verify the guard is present in the source without executing the function
    run grep 'init.yml.*remote-init.yml\|remote-init.yml.*init.yml' "$DC_DIR/scripts/template-loading.sh"
    assert_success
}

@test "validate-pr template excludes Cloudflare build checks from automerge gating" {
    run grep -F "const nonBlockingAppSlugs = new Set(['cloudflare-workers-and-pages']);" "$DC_DIR/workflows-templates/validate-pr.yml"
    assert_success
    run grep -F "const nonBlockingAppOwners = new Set(['cloudflare']);" "$DC_DIR/workflows-templates/validate-pr.yml"
    assert_success
    run grep -F 'const appMatches = nonBlockingAppSlugs.has(appSlug) && nonBlockingAppOwners.has(appOwner);' "$DC_DIR/workflows-templates/validate-pr.yml"
    assert_success
    run grep -F 'const suiteMatches = nonBlockingAppSlugs.has(suiteSlug) && nonBlockingAppOwners.has(suiteOwner);' "$DC_DIR/workflows-templates/validate-pr.yml"
    assert_success
}

@test "Bash lint workflows keep findings advisory" {
    run grep -nE 'Fail if there are errors|please fix|failed linting|Errors found - please fix' \
        "$DC_DIR/.github/workflows/bash-lint.yml" \
        "$DC_DIR/workflows-templates/bash-lint.yml" \
        "$DC_DIR/.github/workflows/bash-lint-advanced.yml" \
        "$DC_DIR/workflows-templates/bash-lint-advanced.yml"
    assert_failure
}

@test "advanced Bash lint remediation applies hardcoded fixes before Copilot fallback" {
    for workflow in \
        "$DC_DIR/.github/workflows/bash-lint-advanced.yml" \
        "$DC_DIR/workflows-templates/bash-lint-advanced.yml"; do
        run grep -F 'Apply hardcoded ShellCheck fixes' "$workflow"
        assert_success
        run grep -F 'shellcheck -f diff' "$workflow"
        assert_success
        run grep -F 'compgen -G' "$workflow"
        assert_success
        run grep -F 'Start Copilot SWE batch for unresolved ShellCheck findings' "$workflow"
        assert_success
        run grep -F 'Copilot SWE: fix unresolved ShellCheck findings' "$workflow"
        assert_success
        run grep -F 'mkdir -p /tmp/lint' "$workflow"
        assert_success
        run grep -F 'shellcheck-task-${CODE}' "$workflow"
        assert_failure
    done
}

@test "Bash lint workflows install shfmt from the latest official release" {
    for workflow in \
        "$DC_DIR/.github/workflows/bash-lint-advanced.yml" \
        "$DC_DIR/workflows-templates/bash-lint-advanced.yml" \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'SHFMT_RELEASE_JSON=$(gh api repos/mvdan/sh/releases/latest)' "$workflow"
        assert_success
        run grep -F 'SHFMT_ASSET="shfmt_${SHFMT_RELEASE}_linux_${SHFMT_ARCH}"' "$workflow"
        assert_success
        run grep -F 'sudo install -m 0755 /tmp/shfmt /usr/local/bin/shfmt' "$workflow"
        assert_success
        run grep -F 'sudo apt-get install -y shellcheck shfmt jq' "$workflow"
        assert_failure
    done
}

@test "security remediation workflows route one alert through Copilot Autofix and SWE fallback" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'code-scanning/alerts/$NUMBER/autofix' "$workflow"
        assert_success
        run grep -F 'code-scanning/alerts/$NUMBER/autofix/commits' "$workflow"
        assert_success
        run grep -F 'agents/repos/$REPO/tasks' "$workflow"
        assert_success
        run grep -F 'assignees:["copilot-swe-agent[bot]"]' "$workflow"
        assert_success
        run grep -F 'Make exactly one commit and open exactly one pull request targeting ${BASE_REF}.' "$workflow"
        assert_success
        run grep -F 'fix/copilot-autofix-$NUMBER' "$workflow"
        assert_success
    done
}

@test "PR guards trust Copilot and agentic Autofix bot authors" {
    for workflow in \
        "$DC_DIR/.github/workflows/validate-pr.yml" \
        "$DC_DIR/workflows-templates/validate-pr.yml" \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'copilot-swe-agent' "$workflow"
        assert_success
        run grep -F 'github-agentic-autofix' "$workflow"
        assert_success
    done
}

@test "automerge cleanup recognises Copilot remediation branch families" {
    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'copilot-autofix' "$workflow"
        assert_success
        run grep -F 'security-unpinned' "$workflow"
        assert_success
        run grep -F 'security-code-injection' "$workflow"
        assert_success
    done
}

@test "Bash lint workflows start Copilot SWE tasks for unresolved findings" {
    for workflow in \
        "$DC_DIR/.github/workflows/bash-lint-advanced.yml" \
        "$DC_DIR/workflows-templates/bash-lint-advanced.yml"; do
        run grep -F 'Start Copilot SWE batch for unresolved ShellCheck findings' "$workflow"
        assert_success
        run grep -F 'agents/repos/$REPO/tasks' "$workflow"
        assert_success
        run grep -F 'Make exactly one commit' "$workflow"
        assert_success
        run grep -F 'assignees:["copilot-swe-agent[bot]"]' "$workflow"
        assert_success
        run grep -F 'Copilot SWE: fix unresolved ShellCheck findings' "$workflow"
        assert_success
        run grep -F 'head_ref:$head' "$workflow"
        assert_success
        run grep -F 'Copilot SWE: fix ShellCheck SC${CODE}' "$workflow"
        assert_failure
    done
}
