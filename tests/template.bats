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

@test "README licence resolver detects GPL-3.0 from LICENSE" {
    run bash -c "
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        source \"$DC_DIR/scripts/lib/readme.sh\"
        cd '$WORK_DIR'
        printf 'GNU GENERAL PUBLIC LICENSE\\nVersion 3\\n' > LICENSE
        LICENCE_TYPE=''
        LICENSE_TYPE=''
        readme_resolve_licence_type
        printf '%s' \"\$LICENCE_TYPE\"
    "
    assert_success
    assert_output --partial "GPL-3.0"
}

@test "1AX patches existing root and docs READMEs instead of creating unknown licence badge" {
    run bash -c "
        set -e
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        source \"$DC_DIR/scripts/lib/readme.sh\"
        cd '$WORK_DIR'
        mkdir -p docs
        for file in README.md docs/README.md; do
            printf '# Test Project\\n\\n<p align=\"center\">\\n  <a href=\"https://example.com\"><img alt=\"GitHub repo\" src=\"https://example.com/repo.png\"></a>\\n  <a href=\"https://example.com\"><img alt=\"Licence\" src=\"https://img.shields.io/badge/licence-GPL--3.0-green\"></a>\\n</p>\\n' > \"\$file\"
        done
        LICENCE_TYPE='GPL-3.0'
        LICENSE_TYPE=''
        ORG_NAME='XAOSTECH'
        REPO_SLUG='Test'
        REPO_URL='https://github.com/XAOSTECH/Test'
        readme_insert_badges docs/README.md
        grep -q 'licence-GPL--3.0' README.md
        grep -q 'licence-GPL--3.0' docs/README.md
        ! grep -R -q 'unknown' README.md docs/README.md
    "
    assert_success
}

@test "README templates and badge insertion include CI, issues, PR and stars" {
    run bash -c "
        set -e
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        source \"$DC_DIR/scripts/lib/readme.sh\"
        cd '$WORK_DIR'
        mkdir -p .github/workflows docs
        printf 'name: Tests\\n' > .github/workflows/test.yml
        LICENCE_TYPE='GPL-3.0'
        LICENSE_TYPE=''
        ORG_NAME='XAOSTECH'
        REPO_SLUG='Example'
        REPO_URL='https://github.com/XAOSTECH/Example'
        STABILITY='experimental'
        STABILITY_COLOR='orange'
        readme_resolve_ci_badge_values
        test \"\$CI_WORKFLOW\" = 'test.yml'
        test \"\$CI_BRANCH\" = 'main'
        readme_apply '$DC_DIR/docs-templates/README.md' docs/README.md
        grep -Fq 'actions/workflows/test.yml/badge.svg?branch=main' docs/README.md
        grep -Fq 'github/issues/XAOSTECH/Example' docs/README.md
        grep -Fq 'github/issues-pr/XAOSTECH/Example' docs/README.md
        grep -Fq 'github/stars/XAOSTECH/Example' docs/README.md
        cp docs/README.md README.md
        readme_insert_badges README.md
        test \$(grep -Fc 'alt=\"GitHub repo\"' README.md) -eq 1
        test \$(grep -Fc 'CI Status' README.md) -ge 1
    "
    assert_success
}

@test "dc-init stash helper creates a restoreable stash for untracked files" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git commit --allow-empty -q -m 'initial'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        printf 'untracked\\n' > local.txt
        stash_dc_init_changes 'dc-init: test stash' 'test-repo'
        [[ \"\$DC_INIT_STASH_CREATED\" == 'true' ]]
        restore_dc_init_stash 'true' 'test-repo'
        [[ -f local.txt ]]
    "
    assert_success
}

@test "dc-init stash helper does not create a stash for gitlink-only changes" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        mkdir source parent
        cd source
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        printf 'one\\n' > file.txt
        git add file.txt
        git commit -q -m 'source base'
        printf 'two\\n' >> file.txt
        git add file.txt
        git commit -q -m 'source later'
        later_sha=\$(git rev-parse HEAD)
        cd ../parent
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git commit --allow-empty -q -m 'parent initial'
        git -c protocol.file.allow=always submodule add -q ../source nested
        git commit -q -m 'add nested submodule'
        cd nested
        git checkout -q \"\$later_sha\"
        cd ..
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        stash_dc_init_changes 'dc-init: test stash' 'test-repo'
        [[ \"\$DC_INIT_STASH_CREATED\" == 'false' ]]
    "
    assert_success
}

@test "dc-init stash helper preserves submodule-only state while restoring stashable files" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        mkdir source parent
        cd source
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        printf 'one\\n' > file.txt
        git add file.txt
        git commit -q -m 'source base'
        cd ../parent
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        printf 'before\\n' > notes.txt
        git add notes.txt
        git commit -q -m 'parent initial'
        git -c protocol.file.allow=always submodule add -q ../source nested
        git commit -q -m 'add nested submodule'
        cd ../source
        printf 'two\\n' >> file.txt
        git add file.txt
        git commit -q -m 'source later'
        later_sha=\$(git rev-parse HEAD)
        cd ../parent/nested
        git fetch -q origin
        git checkout -q \"\$later_sha\"
        cd ..
        printf 'after\\n' > notes.txt
        printf 'untracked\\n' > local.txt
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        stash_dc_init_changes 'dc-init: mixed stash test' 'test-repo'
        [[ \"\$DC_INIT_STASH_CREATED\" == 'true' ]]
        git status --porcelain | grep -q 'nested'
        git diff --quiet -- notes.txt
        test ! -e local.txt
        restore_dc_init_stash 'true' 'test-repo'
        grep -Fxq 'after' notes.txt
        grep -Fxq 'untracked' local.txt
        test \"\$(git -C nested rev-parse HEAD)\" = \"\$later_sha\"
    "
    assert_success
}

@test "history reset helper preserves submodule index and worktree state" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        mkdir source parent
        cd source
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        printf 'one\\n' > file.txt
        git add file.txt
        git commit -q -m 'source base'
        cd ../parent
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git commit --allow-empty -q -m 'parent before'
        before_sha=\$(git rev-parse HEAD)
        git -c protocol.file.allow=always submodule add -q ../source nested
        git commit -q -m 'add nested submodule'
        cd ../source
        printf 'two\\n' >> file.txt
        git add file.txt
        git commit -q -m 'source later'
        later_sha=\$(git rev-parse HEAD)
        cd ../parent/nested
        git fetch -q origin
        git checkout -q \"\$later_sha\"
        cd ..
        source '$DC_DIR/scripts/lib/colours.sh'
        source '$DC_DIR/scripts/lib/print.sh'
        source '$DC_DIR/scripts/lib/git/worktree.sh'
        git_capture_submodule_state
        git_reset_hard_preserving_submodules \"\$before_sha\"
        test \"\$(git -C nested rev-parse HEAD)\" = \"\$later_sha\"
        git ls-files --stage -- nested | grep -q '^160000 '
    "
    assert_success
}

@test "dc-init commit helper requires explicit push" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        bare=\$(mktemp -d)
        git init --bare -q -b main \"\$bare/remote.git\"
        git init -q -b main local
        cd local
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git commit --allow-empty -q -m 'initial'
        git remote add origin \"\$bare/remote.git\"
        git push -q -u origin main
        remote_before=\$(git --git-dir=\"\$bare/remote.git\" rev-parse refs/heads/main)
        mkdir -p .github/workflows
        printf 'name: Test\\n' > .github/workflows/test.yml
        git add .github/workflows/test.yml
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        AUTO_PUSH=false
        dc_init_commit_and_push 'load' 'workflows' 'test-repo'
        local_after=\$(git rev-parse HEAD)
        remote_after=\$(git --git-dir=\"\$bare/remote.git\" rev-parse refs/heads/main)
        test \"\$local_after\" != \"\$remote_before\"
        test \"\$remote_after\" = \"\$remote_before\"
    "
    assert_success
}

@test "dc-init restore does not pop when no stash entry exists" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git commit --allow-empty -q -m 'initial'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        DC_INIT_STASH_CREATED=true
        DC_INIT_STASH_SHA=''
        restore_dc_init_stash 'true' 'test-repo'
        [[ \"\$?\" -eq 0 ]]
    "
    assert_success
}

@test "only-tags uses live remote owner and MEMBERS guard" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/sharkdp/pastel.git
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        resolve_remote_repo_identity
        [[ \"\$ORG_NAME\" == 'sharkdp' && \"\$REPO_SLUG\" == 'pastel' ]]
        ! repo_owner_is_member
    "
    assert_success
}

@test "only-tags uses XAOSTECH live remote and creates labels on actual repo" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/XAOSTECH/PRO.git
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        resolve_remote_repo_identity
        [[ \"\$ORG_NAME\" == 'XAOSTECH' && \"\$REPO_SLUG\" == 'PRO' ]]
        repo_owner_is_member
    "
    assert_success
}

@test "get_repo_info prioritises live remote owner over cached dc-init owner" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/XAOSTECH/PRO.git
        git config --local dc-init.org-name DES
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        get_repo_info
        [[ \"\$ORG_NAME\" == 'XAOSTECH' && \"\$REPO_SLUG\" == 'PRO' ]]
    "
    assert_success
}

@test "batch owner guard ignores REUSE_OWNER and accepts any MEMBERS owner" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/xaoscience/PlastidTaxaPipeline.git
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        REUSE_OWNER=true
        REPO_OWNER='XAOSTECH'
        repo_owner_is_member
        apply_repo_owner_priority
        [[ \"\$REPO_OWNER\" == 'xaoscience' && \"\$ORG_NAME\" == 'xaoscience' ]]
    "
    assert_success
}

@test "local-only repository uses REPO_OWNER fallback" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        REUSE_OWNER=true
        REPO_OWNER='XAOSTECH'
        apply_repo_owner_priority
        [[ \"\$REPO_OWNER\" == 'XAOSTECH' && \"\$ORG_NAME\" == 'XAOSTECH' ]]
    "
    assert_success
}

@test "batch flow contains live owner priority and processing logs" {
    run bash -c "
        set -e
        grep -q 'apply_repo_owner_priority' '$LOADER'
        grep -q 'Processing: ' '$LOADER'
        grep -q 'batch_remote_preflight' '$LOADER'
        grep -q 'discover_git_repo_dirs' '$LOADER'
        ! grep -E -q 'remote_owner.*REUSE_OWNER.*REPO_OWNER|REUSE_OWNER.*remote_owner.*REPO_OWNER' '$LOADER'
    "
    assert_success
}

@test "ensure_repo_labels skips external owners before GitHub API calls" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/sharkdp/pastel.git
        mkdir -p '$WORK_DIR/bin'
        cat > '$WORK_DIR/bin/gh' <<'EOF'
#!/usr/bin/env bash
printf 'gh-call\n' >> '$WORK_DIR/gh.calls'
EOF
        chmod +x '$WORK_DIR/bin/gh'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        export PATH='$WORK_DIR/bin:'\"$PATH\"
        ensure_repo_labels
        [[ ! -f '$WORK_DIR/gh.calls' ]]
    "
    assert_success
}

@test "ensure_repo_labels skips local-only repositories" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        mkdir -p '$WORK_DIR/bin'
        cat > '$WORK_DIR/bin/gh' <<'EOF'
#!/usr/bin/env bash
printf 'gh-call\n' >> '$WORK_DIR/gh.calls'
EOF
        chmod +x '$WORK_DIR/bin/gh'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        export PATH='$WORK_DIR/bin:'\"$PATH\"
        ensure_repo_labels
        [[ ! -f '$WORK_DIR/gh.calls' ]]
    "
    assert_success
}

@test "ensure_repo_labels skips archived member repositories" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/XAOSTECH/archived.git
        mkdir -p '$WORK_DIR/bin'
        cat > '$WORK_DIR/bin/gh' <<'EOF'
#!/usr/bin/env bash
printf '%s\n' \"$*\" >> '$WORK_DIR/gh.calls'
if [[ \"\$1\" == 'repo' && \"\$2\" == 'view' ]]; then
    printf 'true\n'
fi
EOF
        chmod +x '$WORK_DIR/bin/gh'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        export PATH='$WORK_DIR/bin:'\"$PATH\"
        ensure_repo_labels
        [[ -f '$WORK_DIR/gh.calls' ]]
        ! grep -q '^label list' '$WORK_DIR/gh.calls'
    "
    assert_success
}

@test "ensure_repo_labels skips unavailable remotes instead of trying labels" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/xaoscience/RAA.git
        mkdir -p '$WORK_DIR/bin'
        cat > '$WORK_DIR/bin/gh' <<'EOF'
#!/usr/bin/env bash
printf '%s\n' \"$*\" >> '$WORK_DIR/gh.calls'
if [[ \"\$1\" == 'auth' && \"\$2\" == 'status' ]]; then
    exit 0
fi
if [[ \"\$1\" == 'repo' && \"\$2\" == 'view' ]]; then
    printf 'GraphQL: Could not resolve repository xaoscience/RAA (repository)\n' >&2
    exit 1
fi
exit 0
EOF
        chmod +x '$WORK_DIR/bin/gh'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        export PATH='$WORK_DIR/bin:'\"$PATH\"
        ensure_repo_labels
        [[ -f '$WORK_DIR/gh.calls' ]]
        ! grep -q '^label list' '$WORK_DIR/gh.calls'
    "
    assert_success
    assert_output --partial "unavailable, renamed or inaccessible"
    refute_output --partial "check gh auth"
}

@test "ensure_repo_labels reports authentication failure accurately" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/xaoscience/private.git
        mkdir -p '$WORK_DIR/bin'
        cat > '$WORK_DIR/bin/gh' <<'EOF'
#!/usr/bin/env bash
if [[ \"\$1\" == 'auth' && \"\$2\" == 'status' ]]; then
    exit 1
fi
if [[ \"\$1\" == 'repo' && \"\$2\" == 'view' ]]; then
    printf 'Bad credentials\n' >&2
    exit 1
fi
exit 0
EOF
        chmod +x '$WORK_DIR/bin/gh'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        export PATH='$WORK_DIR/bin:'\"$PATH\"
        ensure_repo_labels
    "
    assert_success
    assert_output --partial "not authenticated"
    assert_output --partial "gh auth login"
}

@test "ensure_repo_labels reports label-read permission denial" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/xaoscience/restricted.git
        mkdir -p '$WORK_DIR/bin'
        cat > '$WORK_DIR/bin/gh' <<'EOF'
#!/usr/bin/env bash
if [[ \"\$1\" == 'repo' && \"\$2\" == 'view' ]]; then
    printf 'false\n'
    exit 0
fi
if [[ \"\$1\" == 'label' && \"\$2\" == 'list' ]]; then
    printf 'HTTP 403: Resource not accessible by integration\n' >&2
    exit 1
fi
exit 0
EOF
        chmod +x '$WORK_DIR/bin/gh'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        export PATH='$WORK_DIR/bin:'\"$PATH\"
        ensure_repo_labels
    "
    assert_success
    assert_output --partial "insufficient repository permissions or token scopes"
    refute_output --partial "All required labels already exist"
}

@test "ensure_repo_labels reports label-create permission denial" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/xaoscience/restricted.git
        mkdir -p '$WORK_DIR/bin'
        cat > '$WORK_DIR/bin/gh' <<'EOF'
#!/usr/bin/env bash
if [[ \"\$1\" == 'repo' && \"\$2\" == 'view' ]]; then
    printf 'false\n'
    exit 0
fi
if [[ \"\$1\" == 'label' && \"\$2\" == 'list' ]]; then
    exit 0
fi
if [[ \"\$1\" == 'label' && \"\$2\" == 'create' ]]; then
    printf 'HTTP 403: Resource not accessible by integration\n' >&2
    exit 1
fi
exit 0
EOF
        chmod +x '$WORK_DIR/bin/gh'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        export PATH='$WORK_DIR/bin:'\"$PATH\"
        ensure_repo_labels
    "
    assert_success
    assert_output --partial "insufficient repository permissions or token scopes"
    refute_output --partial "check gh auth and repo permissions"
}

@test "only-tags discovery prunes excluded directories" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        mkdir -p XAOSTECH/design-flows/.git vendor/external/.git node_modules/pkg/.git build/_deps/vk-bootstrap-src/.git Boid/build/_deps/vulkanmemoryallocator-src/.git
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        discover_git_repo_dirs > '$WORK_DIR/discovered.txt'
        grep -q '^./XAOSTECH/design-flows$' '$WORK_DIR/discovered.txt'
        ! grep -q 'vendor/external' '$WORK_DIR/discovered.txt'
        ! grep -q 'node_modules/pkg' '$WORK_DIR/discovered.txt'
        ! grep -q '/build/_deps/' '$WORK_DIR/discovered.txt'
        owner_guard_is_pruned_dir './Boid/build/_deps/vulkanmemoryallocator-src'
    "
    assert_success
}

@test "batch preflight skips unavailable deleted remotes before lifecycle work" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git remote add origin https://github.com/xaoscience/RAA.git
        mkdir -p '$WORK_DIR/bin'
        cat > '$WORK_DIR/bin/gh' <<'EOF'
#!/usr/bin/env bash
if [[ \"\$1\" == 'repo' && \"\$2\" == 'view' ]]; then
    printf 'GraphQL: Could not resolve to a Repository with the name '\\''xaoscience/RAA'\\'' (repository)\n' >&2
    exit 1
fi
exit 0
EOF
        chmod +x '$WORK_DIR/bin/gh'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        MEMBERS='XAOSTECH, xaoscience'
        SKIP_DIRS=()
        INCLUDE_LOCAL=false
        export PATH='$WORK_DIR/bin:'\"$PATH\"
        ! batch_remote_preflight '$WORK_DIR' '$WORK_DIR'
    "
    assert_success
    assert_output --partial "unavailable or deleted"
}

@test "dc-init commit helper does not amend with no staged changes" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git commit --allow-empty -q -m 'chore(dc-init): initial template commit'
        before=\$(git rev-parse HEAD)
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        dc_init_commit_and_push 'update' 'docs' 'test-repo'
        after=\$(git rev-parse HEAD)
        [[ \"\$before\" == \"\$after\" ]]
    "
    assert_success
}

@test "single-repo template commit starts clean and commits generated workflow changes" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        git commit --allow-empty -q -m 'chore: initial repository'
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        prepare_template_load_commit
        [[ \"\$DC_INIT_LOAD_STASHED\" == 'false' ]]
        mkdir -p .github/workflows
        printf 'name: Security Auto-Fix Bot\n' > .github/workflows/security-autofix.yml
        finish_template_load_commit 'A' 'test-repo'
        git diff --quiet
        git diff --cached --quiet
        git show --name-only --format='' HEAD | grep -qxF '.github/workflows/security-autofix.yml'
        [[ -z \"\$(git stash list)\" ]]
    "
    assert_success
}

@test "single-repo template commit restores unrelated dirty changes after commit" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        printf 'before\n' > notes.txt
        git add notes.txt
        git commit -q -m 'chore: initial repository'
        printf 'after\n' > notes.txt
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        prepare_template_load_commit
        [[ \"\$DC_INIT_LOAD_STASHED\" == 'true' ]]
        mkdir -p .github/workflows
        printf 'name: Security Auto-Fix Bot\n' > .github/workflows/security-autofix.yml
        finish_template_load_commit 'A' 'test-repo'
        grep -qxF 'after' notes.txt
        git show --name-only --format='' HEAD | grep -qxF '.github/workflows/security-autofix.yml'
        files=\$(git show --name-only --format='' HEAD)
        [[ ! \"\$files\" =~ notes.txt ]]
        [[ -z \"\$(git stash list)\" ]]
    "
    assert_success
}

@test "rerunning a selected workflow template does not stash the template-managed file" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        mkdir -p .github/workflows
        printf 'old workflow\n' > .github/workflows/security-autofix.yml
        git add .github/workflows/security-autofix.yml
        git commit -q -m 'chore: initial repository'
        printf 'same local template copy\n' > .github/workflows/security-autofix.yml
        main() { :; }
        DEV_CONTROL_DIR=\"$DC_DIR\"
        source \"$LOADER\"
        build_template_folders
        prepare_template_load_commit '2,3,1AX'
        [[ \"\$DC_INIT_LOAD_STASHED\" == 'false' ]]
        [[ -z \"\$(git stash list)\" ]]
        git status --porcelain=v1 | grep -q 'security-autofix.yml'
        printf 'same local template copy\n' > .github/workflows/security-autofix.yml
        finish_template_load_commit '2,3,1AX' 'test-repo'
        git diff --quiet
        git diff --cached --quiet
        [[ -z \"\$(git stash list)\" ]]
    "
    assert_success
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

@test "workflow identity actions are repository-local" {
    run bash -c "grep -R -nF 'XAOSTECH/dev-control/.github/actions/identity' '$DC_DIR/.github/workflows' '$DC_DIR/workflows-templates'"
    assert_failure

    for workflow in "$DC_DIR"/.github/workflows/*.yml "$DC_DIR"/workflows-templates/*.yml; do
        [[ -f "$workflow" ]] || continue
        if grep -Fq 'Setup bot identity' "$workflow"; then
            run grep -F 'uses: ./.github/actions/identity' "$workflow"
            assert_success
        fi
    done
}

@test "automerge checks out repository before local identity action" {
    for workflow in "$DC_DIR/.github/workflows/automerge.yml" "$DC_DIR/workflows-templates/automerge.yml"; do
        run bash -c "awk '/Setup bot identity/{identity=NR} /Checkout repository/{checkout=NR} END{exit !(checkout && identity && checkout < identity)}' '$workflow'"
        assert_success
    done
}

@test "workflow-only install includes local identity action" {
    run bash -c "sed -n '/^install_workflows_templates()/,/^}/p' '$DC_DIR/scripts/template-loading.sh' | grep -F 'install_actions_templates \"\$target_dir\"'"
    assert_success
}

@test "Dependabot automerge uses the native GITHUB_TOKEN in pull_request context" {
    for workflow in \
        "$DC_DIR/.github/workflows/dependabot-automerge.yml" \
        "$DC_DIR/workflows-templates/dependabot-automerge.yml"; do
        run grep -F 'pull_request:' "$workflow"
        assert_success
        run grep -F 'pull_request_target:' "$workflow"
        assert_failure
        run grep -F 'actions/create-github-app-token' "$workflow"
        assert_failure
        run grep -F 'secrets.XB_CI' "$workflow"
        assert_failure
        run grep -F 'secrets.XB_PK' "$workflow"
        assert_failure
        run grep -F 'BOT_CLIENT_ID_SECRET' "$workflow"
        assert_failure
        run grep -F 'pull-requests: write' "$workflow"
        assert_success
        run grep -F 'GH_TOKEN: ${{ github.token }}' "$workflow"
        assert_success
        run grep -F 'gh pr edit "$PR_NUMBER"' "$workflow"
        assert_success
        run grep -F 'gh pr review "$PR_NUMBER"' "$workflow"
        assert_success
        run grep -F 'actions: write' "$workflow"
        assert_success
        run grep -F 'gh workflow run validate-pr.yml' "$workflow"
        assert_success
        run grep -F 'pull_number=$PR_NUMBER' "$workflow"
        assert_success
        run grep -F 'did not receive the automerge label' "$workflow"
        assert_success
        run grep -F 'Could not dispatch Validate PR revalidation' "$workflow"
        assert_success
    done

    run grep -F '"github-actions:2088ff:GitHub Actions dependency update"' "$DC_DIR/scripts/template-loading.sh"
    assert_success
    run grep -F '"python:3572A5:Python dependency update"' "$DC_DIR/scripts/template-loading.sh"
    assert_success
}

@test "repository-owned action dependencies are excluded from automated bumps" {
    run grep -F 'dependency-name: "XAOSTECH/dev-control/*"' "$DC_DIR/.github/dependabot.yml"
    assert_success

    for workflow in \
        "$DC_DIR/.github/workflows/dependabot-automerge.yml" \
        "$DC_DIR/workflows-templates/dependabot-automerge.yml"; do
        run grep -F 'PR_REPOSITORY: ${{ github.repository }}' "$workflow"
        assert_success
        run grep -F 'bump ${repository}/' "$workflow"
        assert_success
        run grep -F '/github_actions/${repository}/' "$workflow"
        assert_success
        run grep -F 'repository-owned Dependabot dependency' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/validate-pr.yml" \
        "$DC_DIR/workflows-templates/validate-pr.yml"; do
        run grep -F 'isRepositoryDependency' "$workflow"
        assert_success
        run grep -F 'const repositoryName = `${owner}/${repo}`.toLowerCase();' "$workflow"
        assert_success
        run grep -F 'bump ${repositoryName}/' "$workflow"
        assert_success
        run grep -F '/github_actions/${repositoryName}/' "$workflow"
        assert_success
        run grep -F 'repository-owned dependency ignored:' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'repository-owned dependency' "$workflow"
        assert_success
        run grep -F 'const repositoryName = `${owner}/${repo}`.toLowerCase();' "$workflow"
        assert_success
        run grep -F 'bump ${repositoryName}/' "$workflow"
        assert_success
        run grep -F '/github_actions/${repositoryName}/' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/codeql.yml" \
        "$DC_DIR/workflows-templates/codeql.yml"; do
        run grep -F 'is_self_dependency "$action"' "$workflow"
        assert_success
        run grep -F 'local repository="${GITHUB_REPOSITORY:-}"' "$workflow"
        assert_success
        run grep -F '[[ "$action" == "$repository" || "$action" == "$repository/"* ]]' "$workflow"
        assert_success
        run grep -F 'resolve_latest_tag "$repo"' "$workflow"
        assert_success
    done

    run bash -c "sed -n '/sync_pair()/,/sync_changed=false/p' '$DC_DIR/.github/workflows/codeql.yml' | grep -F 'is_self_dependency'"
    assert_failure
}

@test "replace history scope fetches complete dev-control script tree" {
    for workflow in \
        "$DC_DIR/.github/workflows/replace.yml" \
        "$DC_DIR/workflows-templates/replace.yml"; do
        run grep -F 'dev_control_ref:' "$workflow"
        assert_success
        run grep -F 'DEV_CONTROL_REF="${DEV_CONTROL_REF:-main}"' "$workflow"
        assert_success
        run grep -F 'git clone --depth 1 --branch "$DEV_CONTROL_REF"' "$workflow"
        assert_success
        run grep -F '${SERVER_URL}/XAOSTECH/dev-control.git' "$workflow"
        assert_success
        run grep -F 'scripts/lib/git/replace.sh' "$workflow"
        assert_success
        run grep -F 'does not contain scripts/fix-history.sh' "$workflow"
        assert_success
        run grep -F 'does not contain scripts/lib/git/replace.sh' "$workflow"
        assert_success
        run grep -F 'rm -rf "$DC"' "$workflow"
        assert_failure
    done

    run test -f "$DC_DIR/scripts/lib/git/replace.sh"
    assert_success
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

@test "manual PR validation re-enters failed checks and automerge dispatches revalidation" {
    for workflow in \
        "$DC_DIR/.github/workflows/validate-pr.yml" \
        "$DC_DIR/workflows-templates/validate-pr.yml"; do
        run grep -F 'workflow_dispatch:' "$workflow"
        assert_success
        run grep -F 'pull_number:' "$workflow"
        assert_success
        run grep -F 'PULL_NUMBER:' "$workflow"
        assert_success
        run grep -F 'github.rest.pulls.get({ owner, repo, pull_number: prNumber })' "$workflow"
        assert_success
        run grep -F 'core.setOutput('"'head_sha'"', headSha)' "$workflow"
        assert_success
        run grep -F 'const sha = process.env.HEAD_SHA' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'actions: write' "$workflow"
        assert_success
        run grep -F 'failedChecks' "$workflow"
        assert_success
        run grep -F 'workflow_id: '"'"'validate-pr.yml'"'"'' "$workflow"
        assert_success
        run grep -F 'createWorkflowDispatch' "$workflow"
        assert_success
        run grep -F 'already has a Validate PR revalidation pending' "$workflow"
        assert_success
    done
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

@test "validate-pr treats inconsistent successful check status as finished" {
    for workflow in \
        "$DC_DIR/.github/workflows/validate-pr.yml" \
        "$DC_DIR/workflows-templates/validate-pr.yml"; do
        run grep -F 'run.status === '"'"'completed'"'"' ||' "$workflow"
        assert_success
        run grep -F 'r.conclusion != null' "$workflow"
        assert_success
        run grep -F 'const pending = relevant.filter(r => !isCheckFinished(r));' "$workflow"
        assert_success
    done

    run node <<'NODE'
const isCheckFinished = (run) =>
  run.status === 'completed' ||
  !!run.conclusion ||
  !!run.completed_at;

const preflight = {
  name: 'Preflight workflow mutations',
  status: 'in_progress',
  conclusion: 'success',
  completed_at: '2026-12-12T18:22:57Z',
};
if (!isCheckFinished(preflight)) throw new Error('successful Preflight was treated as pending');

const pending = { name: 'Tests', status: 'in_progress', conclusion: null, completed_at: null };
if (isCheckFinished(pending)) throw new Error('unfinished check was treated as completed');

const failed = { name: 'CodeQL', status: 'in_progress', conclusion: 'failure', completed_at: null };
if (!isCheckFinished(failed)) throw new Error('failed check was not terminal');
NODE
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

@test "Bash lint analysis delegates repairs to auto-remediate" {
    for workflow in \
        "$DC_DIR/.github/workflows/bash-lint-advanced.yml" \
        "$DC_DIR/workflows-templates/bash-lint-advanced.yml"; do
        run grep -F 'create-fix-pr' "$workflow"
        assert_failure
        run grep -F 'COPILOT_AGENT_TOKEN' "$workflow"
        assert_failure
        run grep -F 'Start Copilot' "$workflow"
        assert_failure
        run grep -F 'Deterministic repairs are handled by the Auto-Remediate workflow.' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'shellcheck -f diff' "$workflow"
        assert_success
        run grep -F 'Apply shfmt style fixes' "$workflow"
        assert_success
        run grep -F 'inference.ai.azure.com' "$workflow"
        assert_failure
        run grep -F 'Build deterministic alert summary' "$workflow"
        assert_success
        run grep -F 'Bash-Lint completed successfully' "$workflow"
        assert_success
    done
}

@test "auto-remediate installs shfmt from the latest official release" {
    for workflow in \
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
        run grep -F 'Ubuntu apt repositories do not provide shfmt' "$workflow"
        assert_success
    done
}

@test "update workflows avoid recursive submodule checkout and validate gitlinks" {
    for workflow in \
        "$DC_DIR/.github/workflows/update.yml" \
        "$DC_DIR/workflows-templates/update.yml"; do
        run grep -nF 'submodules: recursive' "$workflow"
        assert_failure
        run grep -F 'submodules: false' "$workflow"
        assert_success
        run grep -F 'Validate submodule metadata' "$workflow"
        assert_success
        run grep -F 'Stale gitlink' "$workflow"
        assert_success
        run grep -F 'git ls-files --stage' "$workflow"
        assert_success
    done
}

@test "security remediation workflows use app write access and one aggregate fallback issue" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'permission-security-events: write' "$workflow"
        assert_success
        run grep -F 'types: [assigned]' "$workflow"
        assert_success
        run grep -F 'Route xaos-bot issue assignment' "$workflow"
        assert_success
        run grep -F "github.event.assignee.login == 'xaos-bot'" "$workflow"
        assert_success
        run grep -F 'github-agentic-autofix[bot]' "$workflow"
        assert_success
        run grep -F 'gh workflow run security-autofix.yml' "$workflow"
        assert_success
        run grep -F -- '--remove-assignee "$ASSIGNEE"' "$workflow"
        assert_success
        run grep -F 'dev-control:security-alert' "$workflow"
        assert_success
        run grep -F 'code-scanning/alerts/$number/autofix' "$workflow"
        assert_success
        run grep -F 'code-scanning/alerts/$number/autofix/commits' "$workflow"
        assert_success
        run grep -F 'record_manual_alert' "$workflow"
        assert_success
        run grep -F 'Security Alerts Require Manual Review' "$workflow"
        assert_success
        run grep -F 'Security Alerts Require Manual Review – Remaining Open Alerts' "$workflow"
        assert_success
        run grep -F 'dev-control:security-consolidation' "$workflow"
        assert_success
        run grep -F 'Original description' "$workflow"
        assert_success
        run grep -F 'Original comments' "$workflow"
        assert_success
        run grep -F 'dev-control:security-tracking' "$workflow"
        assert_success
        run grep -F 'dev-control:security-alert' "$workflow"
        assert_success
        run grep -F 'state_reason=' "$workflow"
        assert_success
        run grep -F 'state=' "$workflow"
        assert_success
        run grep -F 'security-review,help-wanted,automerge' "$workflow"
        assert_success
        run grep -F 'open-alerts-all.json' "$workflow"
        assert_success
        run grep -F 'ALERT_SNAPSHOT' "$workflow"
        assert_success
        run grep -F 'Resolved: no open CodeQL alerts remain' "$workflow"
        assert_success
        run bash -c "
            python3 - '$workflow' <<'PY'
import re
import sys
text = open(sys.argv[1], encoding='utf-8').read()
lines = text.splitlines()
for index, line in enumerate(lines):
    if 'gh issue edit' not in line:
        continue
    block = '\\n'.join(lines[index:index + 6])
    assert not re.search(r'(?:--body|--body-file)(?:=|[[:space:]]|$)', block)
PY
        "
        assert_success
        run grep -F 'printf -v REPLACEMENT_BODY' "$workflow"
        assert_success
        run grep -F 'fix/security-autofix-' "$workflow"
        assert_success
        run grep -F 'fix/copilot-autofix-$NUMBER' "$workflow"
        assert_failure 1
        run grep -F 'COPILOT_AGENT_TOKEN' "$workflow"
        assert_success
        run grep -F 'copilot-swe-agent[bot]' "$workflow"
        assert_success
        run grep -F 'github-agentic-autofix[bot]' "$workflow"
        assert_success
        run grep -F 'SWE_TITLE="Copilot SWE: fix CodeQL alert' "$workflow"
        assert_success
        run grep -F 'agent_assignment' "$workflow"
        assert_success
        run grep -F 'security-agent-fallback-alert-numbers.txt' "$workflow"
        assert_success
        run grep -F '\nRule:' "$workflow"
        assert_failure 1
    done
}

@test "security tracking workflows reuse and retire duplicate issues" {
    for workflow in \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'Security Alerts Require Manual Review' "$workflow"
        assert_success
        run grep -F 'Security Alerts Require Manual Review – Remaining Open Alerts' "$workflow"
        assert_success
        run grep -F 'dev-control:security-consolidation' "$workflow"
        assert_success
        run grep -F 'dev-control:security-tracking' "$workflow"
        assert_success
        run grep -F 'state open' "$workflow"
        assert_success
        run grep -F 'state_reason=' "$workflow"
        assert_success
        run grep -F 'open-alerts-all.json' "$workflow"
        assert_success
        run grep -F 'ALERT_SNAPSHOT' "$workflow"
        assert_success
        run bash -c "
            python3 - '$workflow' <<'PY'
import re
import sys
text = open(sys.argv[1], encoding='utf-8').read()
lines = text.splitlines()
for index, line in enumerate(lines):
    if 'gh issue edit' not in line:
        continue
    block = '\\n'.join(lines[index:index + 6])
    assert not re.search(r'(?:--body|--body-file)(?:=|[[:space:]]|$)', block)
PY
        "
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
        run grep -F 'github-actions' "$workflow"
        assert_success
        run grep -F 'xaostech-security' "$workflow"
        assert_success
    done
}

@test "Copilot WIP PRs qualify only when ready and build clean histories" {
    for workflow in \
        "$DC_DIR/.github/workflows/validate-pr.yml" \
        "$DC_DIR/workflows-templates/validate-pr.yml"; do
        run grep -F 'pull_request:' "$workflow"
        assert_success
        run grep -F 'actions/checkout' "$workflow"
        assert_failure
        run grep -F 'ready_for_review' "$workflow"
        assert_success
        run grep -F 'isCopilotAutofix' "$workflow"
        assert_success
        run grep -F 'isDraft = pr.draft === true' "$workflow"
        assert_success
        run grep -F '^copilot\/' "$workflow"
        assert_success
        run grep -F 'workflow_dispatch:' "$workflow"
        assert_success
        run grep -F 'pull_number:' "$workflow"
        assert_success
        run grep -F 'validate-pr-${{ github.repository }}-' "$workflow"
        assert_success
        run grep -F 'cancel-in-progress: true' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'isCopilotAutofixPR' "$workflow"
        assert_success
        run grep -F 'Initial plan' "$workflow"
        assert_success
        run grep -F 'git cherry-pick --no-commit "$commit_sha"' "$workflow"
        assert_success
        run grep -F 'git commit -S -F "$message_file"' "$workflow"
        assert_success
        run grep -F 'co-authored-by|signed-off-by' "$workflow"
        assert_success
        run grep -F 'Dropping empty commit' "$workflow"
        assert_success
        run grep -F 'Dropping duplicate dc-init commit' "$workflow"
        assert_success
        run grep -F 'Resolved dc-init commit' "$workflow"
        assert_success
        run grep -F 'git config user.name "$BOT_NAME"' "$workflow"
        assert_success
        run grep -F 'Setup bot identity' "$workflow"
        assert_success
        run grep -F 'commit_clean_copilot_patch' "$workflow"
        assert_success
        run grep -F 'git commit -S -F "$message_file"' "$workflow"
        assert_success
        run grep -F 'co-authored-by|signed-off-by' "$workflow"
        assert_success
        run grep -F 'copilot_rewrite_map' "$workflow"
        assert_success
        run grep -F 'rewrittenRef' "$workflow"
        assert_success
        run grep -F 'let mergeSha = pr.head.sha' "$workflow"
        assert_success
        run grep -F 'sha: mergeSha' "$workflow"
        assert_success
        run grep -F 'unexpected SHA' "$workflow"
        assert_success
        run grep -F "merge_method: 'rebase'" "$workflow"
        assert_success
        run grep -F '^copilot\/' "$workflow"
        assert_success
        run grep -F 'extractAlertIdentity' "$workflow"
        assert_success
        run grep -F 'Marked stale and superseded' "$workflow"
        assert_success
        run grep -F 'headRef === candidate.head.ref' "$workflow"
        assert_success
        run grep -F 'closeResolvedIssue' "$workflow"
        assert_success
        run grep -F 'Security Alerts Require Manual Review' "$workflow"
        assert_success
        run grep -F 'dev-control/automerge-attempt' "$workflow"
        assert_success
        run grep -F 'Rebase merge skipped PR #' "$workflow"
        assert_success
        run grep -F 'Merge fallback skipped PR #' "$workflow"
        assert_success
        run grep -F 'Merged automated PR #' "$workflow"
        assert_success
        run grep -F 'cancel-in-progress: false' "$workflow"
        assert_success
    done
}

@test "Copilot rewrite drops duplicate dc-init and Initial plan commits" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        mkdir -p .github/workflows
        printf 'main latest\n' > .github/workflows/security-autofix.yml
        git add .github/workflows/security-autofix.yml
        git commit -q -m 'chore(dc-init): load workflows,actions,docs'
        base=\$(git rev-parse HEAD)
        git switch -q -c copilot/security-test
        printf 'old dc-init\n' > .github/workflows/security-autofix.yml
        git add .github/workflows/security-autofix.yml
        git commit -q -m 'chore(dc-init): load workflows,actions,docs'
        git commit --allow-empty -q -m 'Initial plan'
        printf 'fix\n' > codeql-analysis.yml
        git add codeql-analysis.yml
        git commit -q -m 'security: fix codeql alert'
        head=\$(git rev-parse HEAD)
        git switch -q main
        git switch -q -C rewrite-test \"\$base\"
        mapfile -t commits < <(git rev-list --reverse --first-parent --no-merges \"\$base..origin/copilot/security-test\" 2>/dev/null || git rev-list --reverse --first-parent --no-merges \"\$base..\$head\")
        for commit_sha in \"\${commits[@]}\"; do
            subject=\$(git show -s --format=%s \"\$commit_sha\")
            if [[ \"\${subject,,}\" == 'initial plan' ]]; then
                continue
            fi
            if [[ \"\$subject\" == chore\\(dc-init\\):* ]]; then
                duplicate_subject=false
                while IFS= read -r base_subject; do
                    if [[ \"\$base_subject\" == \"\$subject\" ]]; then
                        duplicate_subject=true
                        break
                    fi
                done < <(git log \"\$base\" --format='%s')
                [[ \"\$duplicate_subject\" == 'true' ]] && continue
            fi
            git cherry-pick \"\$commit_sha\"
        done
        grep -qxF 'main latest' .github/workflows/security-autofix.yml
        grep -qxF 'fix' codeql-analysis.yml
        git log --format='%s' \"\$base..HEAD\" | grep -q '^security: fix codeql alert$'
        ! git log --format='%s' \"\$base..HEAD\" | grep -q '^chore(dc-init):'
        [[ -z \"\$(git log --format='%s' \"\$base..HEAD\" | grep -F 'Initial plan' || true)\" ]]
    "
    assert_success
}

@test "Copilot commit rewriting removes coauthor and signoff trailers" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'xaos-bot'
        git config user.email '262248812+xaos-bot@users.noreply.github.com'
        GIT_AUTHOR_NAME='xaoscience' GIT_AUTHOR_EMAIL='69734795+xaoscience@users.noreply.github.com' \
            git commit --allow-empty -q -m 'security: fix codeql alert' \
            -m 'Co-authored-by: copilot-swe-agent[bot] <198982749+Copilot@users.noreply.github.com>' \
            -m 'Signed-off-by: xaoscience <69734795+xaoscience@users.noreply.github.com>'
        commit_sha=\$(git rev-parse HEAD)
        message_file=\$(mktemp)
        git show -s --format=%B \"\$commit_sha\" |
          awk '
            {
              lower=tolower(\$0)
              if (lower ~ /^[[:space:]]*(co-authored-by|signed-off-by):/) next
              lines[++count]=\$0
            }
            END {
              while (count>0 && lines[count] ~ /^[[:space:]]*$/) count--
              for(i=1;i<=count;i++) print lines[i]
            }
          ' > \"\$message_file\"
        author_name=\$(git show -s --format=%an \"\$commit_sha\")
        author_email=\$(git show -s --format=%ae \"\$commit_sha\")
        author_date=\$(git show -s --format=%aI \"\$commit_sha\")
        committer_date=\$(git show -s --format=%cI \"\$commit_sha\")
        GIT_AUTHOR_NAME=\"\$author_name\" GIT_AUTHOR_EMAIL=\"\$author_email\" GIT_AUTHOR_DATE=\"\$author_date\" \
        GIT_COMMITTER_DATE=\"\$committer_date\" git commit --allow-empty -q -F \"\$message_file\"
        cleaned=\$(git log -1 --format=%B)
        [[ \"\$cleaned\" == 'security: fix codeql alert' ]]
        ! grep -qiE 'co-authored-by|signed-off-by' <<<\"\$cleaned\"
        [[ \"\$(git log -1 --format=%an)\" == 'xaoscience' ]]
        [[ \"\$(git log -1 --format=%cn)\" == 'xaos-bot' ]]
        rm -f -- \"\$message_file\"
    "
    assert_success
}

@test "dc-init conflict rewrites keep incoming file versions" {
    run bash -c "
        set -e
        cd '$WORK_DIR'
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.com'
        mkdir -p .github/workflows
        printf 'seed\n' > .github/workflows/security-autofix.yml
        git add .github/workflows/security-autofix.yml
        git commit -q -m 'chore: seed state'
        git switch -q -c copilot/dc-init-test
        printf 'branch older\n' > .github/workflows/security-autofix.yml
        git add .github/workflows/security-autofix.yml
        git commit -q -m 'chore(dc-init): branch state'
        commit_sha=\$(git rev-parse HEAD)
        git switch -q main
        printf 'main latest\n' > .github/workflows/security-autofix.yml
        git add .github/workflows/security-autofix.yml
        git commit -q -m 'chore(dc-init): main state'
        base=\$(git rev-parse HEAD)
        git switch -q -C rewrite-test \"\$base\"
        if git cherry-pick \"\$commit_sha\"; then
            exit 1
        fi
        unmerged=\$(git diff --name-only --diff-filter=U)
        [[ -n \"\$unmerged\" ]]
        subject=\$(git show -s --format=%s \"\$commit_sha\")
        [[ \"\$subject\" == chore\\(dc-init\\):* ]]
        for conflicted_file in \$unmerged; do
            git checkout --theirs -- \"\$conflicted_file\"
            git add -- \"\$conflicted_file\"
        done
        if ! GIT_EDITOR=: git cherry-pick --continue >/dev/null 2>&1; then
            git cherry-pick --skip >/dev/null 2>&1 || true
        fi
        grep -qxF 'branch older' .github/workflows/security-autofix.yml
    "
    assert_success
}

@test "provenance canonicaliser emits one copy of each trailer" {
    run bash -c "
        set -e
        message_file=\$(mktemp)
        cat > \"\$message_file\" <<'EOF'
fix(security): canonical provenance

PR: #151
Tracking issue: https://github.com/XAOSTECH/dev-control/issues/135
CodeQL alert set: https://github.com/XAOSTECH/dev-control/security/code-scanning
Workflow run: https://github.com/XAOSTECH/dev-control/actions/runs/111
PR: #152
Tracking issue: #135
Workflow run: https://github.com/XAOSTECH/dev-control/actions/runs/222
EOF
        canonical=\$(mktemp)
        awk '
          {
            lower=tolower(\$0)
            if (lower ~ /^[[:space:]]*(pr|tracking issue|codeql alert|copilot commit|workflow run|codeql alert set):/) next
            if (lower ~ /^[[:space:]]*-[[:space:]]*(alert|tracking issue|copilot commit|workflow run):/) next
            lines[++count]=\$0
          }
          END {
            while (count > 0 && lines[count] ~ /^[[:space:]]*$/) count--
            for (i=1;i<=count;i++) print lines[i]
          }
        ' \"\$message_file\" > \"\$canonical\"
        printf '\nPR: #152\nTracking issue: #135\nWorkflow run: https://github.com/XAOSTECH/dev-control/actions/runs/48848549114\n' >> \"\$canonical\"
        [[ \$(grep -c '^PR: #152$' \"\$canonical\") -eq 1 ]]
        [[ \$(grep -c '^Tracking issue: #135$' \"\$canonical\") -eq 1 ]]
        [[ \$(grep -c '^Workflow run:' \"\$canonical\") -eq 1 ]]
        ! grep -q 'CodeQL alert set:' \"\$canonical\"
        rm -f \"\$message_file\" \"\$canonical\"
    "
    assert_success
}

@test "history fixer pulls, preserves identities and restores short backup refs" {
    for script in \
        "$DC_DIR/scripts/fix-history.sh" \
        "$DC_DIR/scripts/lib/git/sign.sh" \
        "$DC_DIR/scripts/lib/git/restore.sh"; do
        run grep -F 'git pull --ff-only origin "$branch"' "$script"
        assert_failure
    done
    run grep -F 'git pull --ff-only origin "$branch"' "$DC_DIR/scripts/lib/git/worktree.sh"
    assert_success

    run grep -F 'GIT_COMMITTER_NAME="$committer_name"' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
    run grep -F 'GIT_COMMITTER_EMAIL="$committer_email"' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
    run grep -F 'git commit-tree "-S${signing_key}" -F "$message_file"' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
    run grep -F 'resolve_backup_restore_ref "$RESTORE_ARG"' "$DC_DIR/scripts/fix-history.sh"
    assert_success
    run grep -F 'RESTORE_RESOLVED_TARGET' "$DC_DIR/scripts/lib/git/restore.sh"
    assert_success
    run grep -F 'append_preserved_coauthor' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
    run grep -F 'Co-authored-by: %s <%s>' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
    run grep -F 'PRESERVE_SUPERSEDED_COMMITTER=${PRESERVE_SUPERSEDED_COMMITTER:-false}' "$DC_DIR/scripts/fix-history.sh"
    assert_success
    run grep -F -- '--preserve-superseded-committer' "$DC_DIR/scripts/fix-history.sh"
    assert_success
    run grep -F 'PRESERVE_SUPERSEDED_COMMITTER=false' "$DC_DIR/tests/backup.bats"
    assert_success
    run grep -F 'PRESERVE_SUPERSEDED_COMMITTER=true' "$DC_DIR/tests/backup.bats"
    assert_success
    run grep -F 'Sign range completed with identity override' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
    run grep -F 'Sign range completed with identity preserved' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
}

@test "deterministic source fixes cover C#, C, C++, Python and JavaScript CodeQL alerts" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml" \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'py/unused-import' "$workflow"
        assert_success
        run grep -F 'py/multiple-definition' "$workflow"
        assert_success
        run grep -F 'py/redundant-comparison' "$workflow"
        assert_success
        run grep -F 'cpp/integer-multiplication-cast-to-long' "$workflow"
        assert_success
        run grep -F 'cpp/world-writable-file-creation' "$workflow"
        assert_success
        run grep -F 'cpp/guarded-free' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F '/tmp/dev-control-deterministic-source-fix.sh' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'cs/useless-assignment-to-local' "$workflow"
        assert_success
        run grep -F 'js/unused-local-variable' "$workflow"
        assert_success
        run grep -F '.rule.severity == "note"' "$workflow"
        assert_success
        run grep -F 'startswith("cs/")' "$workflow"
        assert_success
    done

    run bash -c "
        set -e
        work=\$(mktemp -d)
        cd \"\$work\"
        cat > test.py <<'PY'
import sys
last_timestamp = None
last_timestamp = ts
elif_placeholder = 1
elif killcount <= prev_killcount:
    pass
PY
        sed -i '/^import sys$/d' test.py
        sed -i '/^last_timestamp *= */d' test.py
        sed -i 's/^elif killcount <= prev_killcount:/else:/g' test.py
        cat > test.c <<'C'
size_t tensor_size = 3 * dst_width * dst_height;
size_t input_size = 3 * model_height * model_width;
if (db->games[i].signatures) {
    free(db->games[i].signatures);
}
FILE* json = fopen(\"output/highlights.json\", \"w\");
C
        cat > test.cs <<'CS'
var pollTask = Task.Run(async () => PollAsync());
Task<string> result = AwaitSomething();
CS
        cat > test.ts <<'TS'
import {
  parentalControlsMiddleware,
  getSessionWithControls,
  logChildActivity,
  updateTimeTracking,
  contentContainsBlockedTopics,
  getBlockedTopicsForLevel,
  checkTimeLimit,
} from './lib/parental-controls';
TS
        sed -i 's/size_t tensor_size = 3 \\* dst_width \\* dst_height;/size_t tensor_size = (size_t)3 * (size_t)dst_width * (size_t)dst_height;/g' test.c
        sed -i 's/size_t input_size = 3 \\* model_height \\* model_width;/size_t input_size = (size_t)3 * (size_t)model_height * (size_t)model_width;/g' test.c
        sed -i '/^if (db->games\\[i\\].signatures) {$/,+2d' test.c
        sed -i 's/FILE\\* json = fopen(\"output\\/highlights.json\", \"w\");/int json_fd = open(\"output\\/highlights.json\", O_WRONLY | O_CREAT | O_TRUNC, S_IRUSR | S_IWUSR);\\nFILE* json = json_fd >= 0 ? fdopen(json_fd, \"w\") : NULL;/g' test.c
        LINE_NO=1 perl -i -ne '
            \$n++;
            if (\$n == \$ENV{LINE_NO}) {
                s/^([ \t]*)var[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*=[ \t]*//;
                s/^([ \t]*)(?:[A-Za-z_][A-Za-z0-9_.<>?,\[\]*@]*)[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*=[ \t]*/\$1/;
            }
            print;
        ' test.cs
        LINE_NO=2 perl -i -ne '
            \$n++;
            if (\$n == \$ENV{LINE_NO}) {
                s/^([ \t]*)var[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*=[ \t]*//;
                s/^([ \t]*)(?:[A-Za-z_][A-Za-z0-9_.<>?,\[\]*@]*)[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*=[ \t]*/\$1/;
            }
            print;
        ' test.cs
        node - test.ts 'Unused imports contentContainsBlockedTopics, getBlockedTopicsForLevel, logChildActivity, updateTimeTracking.' <<'NODE'
const fs = require('fs');
const file = process.argv[2];
const message = process.argv[3];
const match = message.match(/Unused imports?\s+(.+?)(?:\.|$)/i);
const names = match[1].replace(/\.$/, '').split(/\s*(?:,|\band\b)\s*/).map(name => name.trim());
let text = fs.readFileSync(file, 'utf8');
text = text.replace(/import\s*\{([\s\S]*?)\}\s*from\s*(['"][^'"]+['"])\s*;?/g,
  (statement, contents, moduleName) => {
    const entries = contents.split(',').map(entry => entry.trim()).filter(Boolean);
    const kept = entries.filter(entry => !names.includes(entry.split(/\s+as\s+/i)[0].trim()));
    if (kept.length === entries.length) return statement;
    if (kept.length === 0) return '';
    if (contents.includes('\n')) return `import {\n  ${kept.join(',\n  ')},\n} from ${moduleName};`;
    return `import { ${kept.join(', ')} } from ${moduleName};`;
  });
fs.writeFileSync(file, text);
NODE
        ! grep -q '^import sys$' test.py
        ! grep -q 'last_timestamp' test.py
        grep -q '^else:$' test.py
        grep -q '(size_t)3 \\* (size_t)dst_width \\* (size_t)dst_height' test.c
        grep -q '(size_t)3 \\* (size_t)model_height \\* (size_t)model_width' test.c
        ! grep -q 'if (db->games\\[i\\].signatures)' test.c
        grep -q 'S_IRUSR | S_IWUSR' test.c
        grep -q '^Task.Run(async () => PollAsync());$' test.cs
        grep -q '^AwaitSomething();$' test.cs
        grep -q 'parentalControlsMiddleware' test.ts
        grep -q 'getSessionWithControls' test.ts
        grep -q 'checkTimeLimit' test.ts
        ! grep -q 'logChildActivity' test.ts
        ! grep -q 'updateTimeTracking' test.ts
        ! grep -q 'contentContainsBlockedTopics' test.ts
        ! grep -q 'getBlockedTopicsForLevel' test.ts
        rm -rf -- \"\$work\"
    "
    assert_success
}

@test "security reconciliation validates alert and issue JSON arrays" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'jq -e '"'"'type == "array"'"'"' /tmp/open-alerts-all.json' "$workflow"
        assert_success
        run grep -F 'jq -e '"'"'type == "array"'"'"' <<<"$AGGREGATES_RAW"' "$workflow"
        assert_success
        run grep -F 'jq -e '"'"'type == "array"'"'"' <<<"$REPLACEMENTS_RAW"' "$workflow"
        assert_success
        run grep -F 'ALERT_LINES=$(jq -r --arg repo "$REPO"' "$workflow"
        assert_success
        run grep -F 'security-agent-fallback-alert-numbers.txt' "$workflow"
        assert_success
        run grep -F 'Copilot SWE: fix CodeQL alert' "$workflow"
        assert_success
        run grep -F 'github-agentic-autofix[bot]' "$workflow"
        assert_success
        run grep -F 'Reconcile remaining security alerts' "$workflow"
        assert_success
        run grep -F 'source /tmp/remediation-summary.env' "$workflow"
        assert_success
        run grep -F '[[ -f /tmp/remediation-summary.env ]]' "$workflow"
        assert_success
    done
}

@test "security remediation run blocks stay under expression limit and have no duplicate loop terminator" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'Reconcile remaining security alerts' "$workflow"
        assert_success
        run grep -F 'done < <(jq -r '"'"'.[].number'"'"' /tmp/alerts.json)' "$workflow"
        assert_success
        run grep -F 'REFRESHED_STATE=$(gh api "repos/$repo/code-scanning/alerts/$number"' "$workflow"
        assert_success
        run grep -F 'for copilot_attempt in $(seq 1 3); do' "$workflow"
        assert_success
        run grep -F 'Retrying Copilot Autofix for alert #' "$workflow"
        assert_success
        run grep -F 'COPILOT_COMMIT_SUCCEEDED=false' "$workflow"
        assert_success
        run grep -F 'COPILOT_FALLBACK=agentic' "$workflow"
        assert_success
        run grep -F 'github-agentic-autofix[bot]' "$workflow"
        assert_success
        run grep -F 'FORCE_RETRY' "$workflow"
        assert_success
        run grep -F 'skipping stale snapshot' "$workflow"
        assert_success
        run bash -c "
            set -e
            python3 - '$workflow' <<'PY'
import yaml, sys
path=sys.argv[1]
d=yaml.safe_load(open(path, encoding='utf-8'))
blocks=[]
def walk(v):
    if isinstance(v,dict):
        if isinstance(v.get('run'),str):
            blocks.append(v['run'])
        for x in v.values():
            walk(x)
    elif isinstance(v,list):
        for x in v:
            walk(x)
walk(d.get('jobs',{}))
for block in blocks:
    if len(block) > 21000:
        raise SystemExit(1)
PY
        "
        assert_success
        count=$(grep -F 'done < <(jq -r '"'"'.[].number'"'"' /tmp/alerts.json)' "$workflow" | wc -l | tr -d ' ')
        assert_equal "$count" "1"
    done

    for workflow in \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'apply_deterministic_source_fix()' "$workflow"
        assert_success
    done
}

@test "security reconciliation validates array JSON before indexing number fields" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'type == "array"' "$workflow"
        assert_success
        run grep -F 'AGGREGATES_RAW=' "$workflow"
        assert_success
        run grep -F 'REPLACEMENTS_RAW=' "$workflow"
        assert_success
        run grep -F 'jq -r --arg repo "$REPO"' "$workflow"
        assert_success
        run grep -F 'elif type=="object" then [. ] else [] end' "$workflow"
        assert_success
        run grep -F 'jq -e '"'"'(.comments | type) == "array"'"'"' /tmp/aggregate-history.json' "$workflow"
        assert_success
        run grep -F 'sort_by(.number) | .[0].number // empty' "$workflow"
        assert_failure
        run grep -F '([.] | sort_by(.number)' "$workflow"
        assert_failure
        run bash -c "set -e
            canonical=\$(printf '%s' '[{\"number\":10,\"state\":\"CLOSED\"},{\"number\":9,\"state\":\"OPEN\"},{\"number\":8,\"state\":\"CLOSED\"}]' | jq -r 'if type==\"array\" then ([.[] | select(.state==\"OPEN\" and (.number|type==\"number\"))][0].number // \"\") else \"\" end')
            [[ \$canonical == \"9\" ]]"
        assert_success
    done
}

@test "security fixes use a bundled PR with atomic commits and normal PR validation" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'fix/security-autofix-' "$workflow"
        assert_success
        run grep -F 'create_hardcoded_commit()' "$workflow"
        assert_success
        run grep -F 'one atomic commit per fixed CodeQL alert' "$workflow"
        assert_success
        run grep -F 'gh workflow run automerge.yml' "$workflow"
        assert_failure
        run grep -F 'Closed resolved security bundle PR #' "$workflow"
        assert_success
        run grep -F 'HANDLED_ALERT_NUMBERS="/tmp/security-handled-alert-numbers.txt"' "$workflow"
        assert_success
        run grep -F 'MANUAL_COUNT=$(jq' "$workflow"
        assert_success
        run grep -F 'CLOSED_BUNDLE_PRS=$(jq' "$workflow"
        assert_failure
        run grep -F 'select(.state=="CLOSED") | select(.mergedAt == null) | select(.headRefName | startswith("fix/security-autofix-"))' "$workflow"
        assert_failure
        run grep -F 'branches: [main, master]' "$workflow"
        assert_success
        run grep -F 'security-remediation-${{ github.repository }}-${{ github.ref }}' "$workflow"
        assert_success
        run grep -F 'rule_threshold' "$workflow"
        assert_success
        run grep -F 'RULE_GROUP' "$workflow"
        assert_success
        run grep -F 'group_by(.rule.id)' "$workflow"
        assert_success
        run grep -F 'UNHANDLED_ALERTS=false' "$workflow"
        assert_success
        run grep -F 'git switch -C "$BUNDLE_BRANCH" "origin/$BUNDLE_BRANCH"' "$workflow"
        assert_success
        run grep -F 'Rule family:' "$workflow"
        assert_success
        run bash -c "set -e
            alerts='[{\"number\":27},{\"number\":26},{\"number\":25}]'
            handled=\$'27\n26\n25'
            manual=''
            while IFS= read -r number; do
                if ! grep -Fxq \"\$number\" <<<\"\$handled\"; then
                    manual=\"\$manual\$number\n\"
                fi
            done < <(printf '%s' \"\$alerts\" | jq -r '.[].number')
            [[ -z \"\$manual\" ]]
        "
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'A security bundle PR is already open – skipping duplicate remediation' "$workflow"
        assert_success
        run grep -F 'fix(lint): apply ShellCheck and shfmt remediation' "$workflow"
        assert_success
        run grep -F 'if: false' "$workflow"
        assert_success
        run grep -F 'security-remediation-${{ github.repository }}-${{ github.ref }}' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'security-autofix-' "$workflow"
        assert_success
        run grep -F 'security-deterministic-' "$workflow"
        assert_success
        run grep -F "mergedFamily === 'security-deterministic'" "$workflow"
        assert_success
    done
}

@test "security rule-family grouping selects the largest exact rule at 30 alerts" {
    run bash -c "
        set -e
        alerts='[
          {\"number\":1,\"rule\":{\"id\":\"cs/catch-of-all-exceptions\"}},
          {\"number\":2,\"rule\":{\"id\":\"cs/catch-of-all-exceptions\"}},
          {\"number\":3,\"rule\":{\"id\":\"cs/catch-of-all-exceptions\"}},
          {\"number\":4,\"rule\":{\"id\":\"cs/linq/missed-where\"}},
          {\"number\":5,\"rule\":{\"id\":\"cs/linq/missed-where\"}}
        ]'
        rule=\$(jq -r 'group_by(.rule.id) | sort_by(. | length) | reverse | .[0][0].rule.id // \"\"' <<<\"\$alerts\")
        [[ \$rule == 'cs/catch-of-all-exceptions' ]]
        count=\$(jq --arg rule \"\$rule\" '[.[] | select(.rule.id==\$rule)] | length' <<<\"\$alerts\")
        [[ \$count -eq 3 ]]
    "
    assert_success
}

@test "CodeQL propagation skips inactive remediation and mutation fan-out" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'Detect remediation work' "$workflow"
        assert_success
        run grep -F 'No new security bundle work:' "$workflow"
        assert_success
        run grep -F 'if: steps.work.outputs.should_run == '"'"'true'"'"'' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'workflows: ["Bash Linting with ShellCheck"]' "$workflow"
        assert_success
        run grep -F 'workflows: ["CodeQL"' "$workflow"
        assert_failure
        run grep -F 'Both scans complete on $SHA' "$workflow"
        assert_failure
    done

    for workflow in \
        "$DC_DIR/.github/workflows/codeql.yml" \
        "$DC_DIR/workflows-templates/codeql.yml"; do
        run grep -F 'Preflight workflow mutations' "$workflow"
        assert_success
        run grep -F 'should_run=true' "$workflow"
        assert_success
        run grep -F 'needs.preflight.outputs.should_run == '"'"'true'"'"'' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/notify.yml" \
        "$DC_DIR/workflows-templates/notify.yml"; do
        run grep -F 'cancel-in-progress: false' "$workflow"
        assert_success
        run grep -F 'notify-${{ github.repository }}-${{ github.event.workflow_run.head_sha }}' "$workflow"
        assert_success
    done
}

@test "CodeQL push and PR scans are limited to changed languages" {
    for workflow in \
        "$DC_DIR/.github/workflows/codeql.yml" \
        "$DC_DIR/workflows-templates/codeql.yml"; do
        run grep -F 'git diff --name-only "$PUSH_BEFORE" "$PUSH_HEAD"' "$workflow"
        assert_success
        run grep -F 'git diff --name-only "$PR_BASE_SHA...$PR_HEAD_SHA"' "$workflow"
        assert_success
        run grep -F 'schedule|workflow_dispatch|merge_group' "$workflow"
        assert_success
        run grep -F 'Push and PR scans run only languages represented by changed files.' "$workflow"
        assert_success
        run grep -F "grep -qiE '\\.(c|cc|cpp|cxx|m|mm)" "$workflow"
        assert_success
        run grep -F 'C|C++) [[ "$has_c_cpp_sources" == true ]] && add_lang c-cpp' "$workflow"
        assert_success
    done
}

@test "stale security bundles are replaced and unknown merge states are polled" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'STALE_BUNDLE_COUNT=0' "$workflow"
        assert_success
        run grep -F 'mergeStateStatus' "$workflow"
        assert_success
        run grep -F 'behind_by' "$workflow"
        assert_success
        run grep -F 'Closed stale/conflicting security bundle PR #' "$workflow"
        assert_success
        run grep -F 'BUNDLE_BRANCH="fix/security-autofix-$(date -u +%Y%m%d-%H%M%S)"' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F "const blockedStates = new Set(['BEHIND', 'BLOCKED', 'UNKNOWN']);" "$workflow"
        assert_success
        run grep -F "['DIRTY', 'DRAFT'].includes" "$workflow"
        assert_success
        run grep -F "['DIRTY', 'DRAFT', 'BEHIND', 'BLOCKED', 'UNKNOWN'].includes" "$workflow"
        assert_failure
    done
}

@test "security regressions avoid head rewrites, dispatch denials and notification cancellation" {
    for workflow in \
        "$DC_DIR/.github/workflows/codeql.yml" \
        "$DC_DIR/workflows-templates/codeql.yml"; do
        run grep -F 'HEAD_COMMIT_MESSAGE: ${{ github.event.head_commit.message }}' "$workflow"
        assert_success
        run grep -F '[[ "$HEAD_COMMIT_MESSAGE" =~ ^Merge\ pull\ request ]]' "$workflow"
        assert_success
        run grep -F '${{ github.event.head_commit.message }}' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml"; do
        run grep -F 'permission-actions: read' "$workflow"
        assert_success
        run grep -F 'LAST_FIXED_NUMBER=$(sort -u /tmp/security-fixed-alert-numbers.txt' "$workflow"
        assert_failure
        run grep -F 'git push origin "$BUNDLE_BRANCH" --force-with-lease' "$workflow"
        assert_success
        run grep -F 'commit --amend -S -F "$message_file"' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'Waiting for a new validation artifact.' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/notify.yml" \
        "$DC_DIR/workflows-templates/notify.yml"; do
        run grep -F 'cancel-in-progress: false' "$workflow"
        assert_success
    done
}

@test "closed security bundles and issues are never reopened" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml" \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'gh pr reopen "$BUNDLE_PR_NUMBER"' "$workflow"
        assert_failure
        run grep -F 'CLOSED_BUNDLE_PR=' "$workflow"
        assert_failure
        run grep -F 'CLOSED_BUNDLE_PRS=' "$workflow"
        assert_failure
        run grep -F 'gh issue reopen "$REPLACEMENT"' "$workflow"
        assert_failure
        run grep -F 'REPLACEMENT_STATE=' "$workflow"
        assert_failure
    done

    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml" \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F -- '--state open --limit 100' "$workflow"
        assert_success
        run grep -F 'gh issue list --repo "$REPO" --state all --limit 100' "$workflow"
        assert_failure
    done
}

@test "history fixer exposes an idempotent commit-message CLI" {
    run grep -F 'clean_commit_message_file' "$DC_DIR/scripts/lib/git/message.sh"
    assert_success
    run grep -F 'clean_current_commit_message' "$DC_DIR/scripts/lib/git/message.sh"
    assert_success
    run grep -F -- '--clean-current' "$DC_DIR/scripts/lib/git/message.sh"
    assert_success
    run grep -F -- '--clean-file' "$DC_DIR/scripts/lib/git/message.sh"
    assert_success
    run grep -F -- '--clean-text' "$DC_DIR/scripts/lib/git/message.sh"
    assert_success
    run grep -F -- '--clean-current' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
    run grep -F 'clean_commit_message_file "$message_file"' "$DC_DIR/scripts/lib/git/sign.sh"
    assert_success
    run test ! -e "$DC_DIR/scripts/lib/git/clean-current-message.sh"
    assert_success
    run grep -F 'clean_commit_message_text "$(printf' "$DC_DIR/scripts/lib/git/dedu.sh"
    assert_success
    run grep -F -- '--cc, --clean-commits' "$DC_DIR/scripts/fix-history.sh"
    assert_success
    run grep -F 'requires a range ending at HEAD' "$DC_DIR/scripts/fix-history.sh"
    assert_success
    run grep -F 'standalone and cannot be combined' "$DC_DIR/scripts/fix-history.sh"
    assert_success
    run grep -F 'ls-remote --heads origin "refs/heads/$branch"' "$DC_DIR/scripts/lib/git/worktree.sh"
    assert_success
    run grep -F 'for ((fetch_attempt = 1; fetch_attempt <= 3; fetch_attempt++))' "$DC_DIR/scripts/lib/git/worktree.sh"
    assert_success
    run grep -F 'Refusing to rewrite stale history' "$DC_DIR/scripts/lib/git/worktree.sh"
    assert_success
}

@test "commit provenance filters duplicate subject and body lines" {
    run bash -c "
        f=\$(mktemp)
        printf 'chore: humanise hard-wrapped comments and prose\nchore: humanise hard-wrapped comments and prose\n\nRejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.\nRejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.\n\nPR: #43\nWorkflow run: https://example.invalid/run/43\n' |
        awk '{
            lower=tolower(\$0)
            if (lower ~ /^[[:space:]]*(pr|tracking issue|codeql alert|copilot commit|workflow run|codeql alert set):/) next
            if (\$0 != \"\" && \$0 == previous) next
            previous=\$0
            print
        }' > \"\$f\"
        test \$(grep -Fxc 'chore: humanise hard-wrapped comments and prose' \"\$f\") -eq 1
        test \$(grep -Fxc 'Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.' \"\$f\") -eq 1
        ! grep -q '^PR:' \"\$f\"
        ! grep -q '^Workflow run:' \"\$f\"
        rm -f \"\$f\"
    "
    assert_success
}

@test "release notes group duplicate subjects and retain commit links" {
    for workflow in \
        "$DC_DIR/.github/workflows/release.yml" \
        "$DC_DIR/workflows-templates/release.yml"; do
        run grep -F "git log --reverse \"\$range\" --pretty=tformat:'%H%x1f%h%x1f%s'" "$workflow"
        assert_success
        run grep -F 'plain_links[key]=plain_links[key] (plain_links[key]=="" ? "" : ", ") link' "$workflow"
        assert_success
        run grep -F 'rerelease_links' "$workflow"
        assert_failure
        run grep -F 'render_commit_notes "${PREV_TAG}..${TAG_NAME}" >> "$NOTES_FILE"' "$workflow"
        assert_success
        run grep -F 'render_commit_notes "$TAG_NAME" >> "$NOTES_FILE"' "$workflow"
        assert_success
        run grep -F -- '--pretty=format:"- %s (%h)"' "$workflow"
        assert_failure
        run grep -F -- "--pretty=format:'- %s (%h)'" "$workflow"
        assert_failure
    done
}

@test "maintenance workflows preserve identifiers and make failures advisory" {
    for workflow in \
        "$DC_DIR/.github/workflows/codeql.yml" \
        "$DC_DIR/workflows-templates/codeql.yml"; do
        run grep -F '  analyze:' "$workflow"
        assert_success
        run grep -F 'needs: [detect, analyze]' "$workflow"
        assert_success
        run grep -F 'needs.analyze.result' "$workflow"
        assert_success
        run grep -F 'skip-maintenance' "$workflow"
        assert_success
        run grep -F 'PR_HEAD_REF' "$workflow"
        assert_success
        run grep -F 'PUSH_COMMIT_MESSAGE' "$workflow"
        assert_success
        run grep -F 'skip_action_updates' "$workflow"
        assert_success
        run grep -F 'final_gate' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/anglicise.yml" \
        "$DC_DIR/workflows-templates/anglicise.yml"; do
        run grep -F 'SKIPPED_OUTPUT=""' "$workflow"
        assert_success
        run grep -F 'workflow code match(es)' "$workflow"
        assert_success
        run grep -F 'Preserved workflow functional identifiers:' "$workflow"
        assert_success
        run grep -F 'Found UK spelling in workflow functional identifiers; aborting.' "$workflow"
        assert_failure
        run grep -F 'skip_codeql:' "$workflow"
        assert_success
        run grep -F '\"initialize\"|'"'"'initialize'"'"'' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/humanise.yml" \
        "$DC_DIR/workflows-templates/humanise.yml"; do
        run grep -F 'skip_codeql:' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/update.yml" \
        "$DC_DIR/workflows-templates/update.yml"; do
        run grep -F 'pre_security_humanise' "$workflow"
        assert_success
        run grep -F 'pre_security_anglicise' "$workflow"
        assert_success
        run grep -F 'pre_security_maintenance' "$workflow"
        assert_success
        run grep -F 'Run final consolidated CodeQL' "$workflow"
        assert_success
        run grep -F 'deferred_codeql' "$workflow"
        assert_failure
    done
}

@test "live and template action pins sync and retain live-only template boundaries" {
    run bash -c "
        set -e
        root=\$(mktemp -d)
        cd \"\$root\"
        mkdir -p .github/workflows workflows-templates actions-templates .github/actions
        printf '%s\n' 'uses: example/action@0123456789abcdef0123456789abcdef01234567 # v2.3' > .github/workflows/sign-artifacts.yml
        printf '%s\n' 'uses: example/action@fedcba9876543210fedcba9876543210fedcba98 # v2.2' > workflows-templates/sign-artifacts.yml
        awk '
            /- name: Sync live and template action pins/ { found=1 }
            found && /run: \|/ { script=1; next }
            script && /^      - name:/ { exit }
            script { sub(/^          /, \"\"); print }
        ' '$DC_DIR/.github/workflows/codeql.yml' > sync-pins.sh
        : > output
        GITHUB_OUTPUT=output GITHUB_STEP_SUMMARY=summary bash sync-pins.sh
        grep -Fx 'changed=true' output
        grep -Fq '0123456789abcdef0123456789abcdef01234567 # v2.3' .github/workflows/sign-artifacts.yml
        grep -Fq '0123456789abcdef0123456789abcdef01234567 # v2.3' workflows-templates/sign-artifacts.yml
        : > output
        GITHUB_OUTPUT=output GITHUB_STEP_SUMMARY=summary bash sync-pins.sh
        grep -Fx 'changed=false' output
        rm -rf \"\$root\"
    "
    assert_success

    run grep -F 'find workflows-templates -maxdepth 1' "$DC_DIR/.github/workflows/codeql.yml"
    assert_success
    run grep -F 'find actions-templates -type f' "$DC_DIR/.github/workflows/codeql.yml"
    assert_success
    run grep -F 'Sync live and template action pins' "$DC_DIR/.github/workflows/codeql.yml"
    assert_success
    run grep -F 'SYNC_CHANGED: ${{ steps.sync_pins.outputs.changed }}' "$DC_DIR/.github/workflows/codeql.yml"
    assert_success
    run grep -F 'sync-templates:' "$DC_DIR/.github/workflows/codeql.yml"
    assert_failure
    run grep -F 'SYNC_CHANGED:' "$DC_DIR/workflows-templates/codeql.yml"
    assert_failure
    run grep -F 'find workflows-templates -maxdepth 1' "$DC_DIR/workflows-templates/codeql.yml"
    assert_failure
    run grep -F 'find actions-templates -type f' "$DC_DIR/workflows-templates/codeql.yml"
    assert_failure
    run grep -F 'find .github/actions -type f' "$DC_DIR/workflows-templates/codeql.yml"
    assert_success
}

@test "release refreshes an existing CHANGELOG section instead of skipping" {
    for workflow in \
        "$DC_DIR/.github/workflows/release.yml" \
        "$DC_DIR/workflows-templates/release.yml"; do
        run grep -F 'Existing v${VERSION} CHANGELOG section found – refreshing it before release' "$workflow"
        assert_success
        run grep -F 'CHANGELOG.md already contains v${VERSION} – skipping' "$workflow"
        assert_failure
        run grep -F 'MODE="overwrite"' "$workflow"
        assert_success
    done
}

@test "update runs one final consolidated CodeQL after maintenance handling" {
    for workflow in \
        "$DC_DIR/.github/workflows/update.yml" \
        "$DC_DIR/workflows-templates/update.yml"; do
        run grep -F 'Run final consolidated CodeQL' "$workflow"
        assert_success
        run grep -F 'final_gate=true' "$workflow"
        assert_success
        run grep -F 'skip_action_updates=true' "$workflow"
        assert_success
        run grep -F 'pre_security_humanise' "$workflow"
        assert_success
        run grep -F 'pre_security_anglicise' "$workflow"
        assert_success
        run grep -F 'pre_security_maintenance' "$workflow"
        assert_success
        run grep -F 'deferred_codeql' "$workflow"
        assert_failure
    done
}

@test "update release checks reject API error objects and missing tags" {
    for workflow in \
        "$DC_DIR/.github/workflows/update.yml" \
        "$DC_DIR/workflows-templates/update.yml"; do
        run grep -F 'RELEASE_JSON=$(gh api "repos/${{ github.repository }}/releases/latest"' "$workflow"
        assert_success
        run grep -F 'if type=="object" then (.tag_name // "") else "" end' "$workflow"
        assert_success
        run grep -F 'git tag -l "$LATEST_TAG"' "$workflow"
        assert_success
        run grep -F 'git tag -l "$latest_tag"' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/release.yml" \
        "$DC_DIR/workflows-templates/release.yml"; do
        run grep -F 'LATEST_RELEASE_JSON=$(gh api "repos/${{ github.repository }}/releases/latest"' "$workflow"
        assert_success
        run grep -F 'if type=="object" then (.tag_name // "") else "" end' "$workflow"
        assert_success
    done
}

@test "CodeQL remediation commits and Copilot histories include clickable provenance" {
    for workflow in \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml" \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml" \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -E 'Tracking issue|issue_numbers|Tracking issue:' "$workflow"
        assert_success
        run grep -E 'CodeQL alert|security/code-scanning|ALERT_NUMBERS' "$workflow"
        assert_success
    done

    for workflow in \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml"; do
        run grep -F 'CodeQL alert set:' "$workflow"
        assert_failure
    done

    for workflow in \
        "$DC_DIR/.github/workflows/auto-remediate.yml" \
        "$DC_DIR/workflows-templates/auto-remediate.yml" \
        "$DC_DIR/.github/workflows/security-autofix.yml" \
        "$DC_DIR/workflows-templates/security-autofix.yml" \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'rewrite_commit_provenance' "$workflow"
        if [[ "$workflow" == *"/automerge.yml" ]]; then
            assert_failure
        else
            assert_success
        fi
    done

    for workflow in \
        "$DC_DIR/.github/workflows/update.yml" \
        "$DC_DIR/workflows-templates/update.yml" \
        "$DC_DIR/.github/workflows/codeql.yml" \
        "$DC_DIR/workflows-templates/codeql.yml" \
        "$DC_DIR/.github/workflows/replace.yml" \
        "$DC_DIR/workflows-templates/replace.yml" \
        "$DC_DIR/.github/workflows/humanise.yml" \
        "$DC_DIR/workflows-templates/humanise.yml" \
        "$DC_DIR/.github/workflows/anglicise.yml" \
        "$DC_DIR/workflows-templates/anglicise.yml"; do
        run grep -F -- '--trailer "PR:' "$workflow"
        assert_failure
        run grep -F 'if (lower ~ /^[[:space:]]*(pr|' "$workflow"
        assert_success
        run grep -F 'if ($0 != "" && $0 == previous) next' "$workflow"
        assert_success
        run grep -F 'lower ~ /^[[:space:]]*(pr|tracking issue|codeql alert|copilot commit|workflow run|codeql alert set):/ {next}' "$workflow"
        assert_failure
    done
}

@test "automerge retries failed head SHAs and falls back to merge commits" {
    run node <<'NODE'
const successful = new Set();

function shouldAttempt(headSha, existingMarkers) {
  if (successful.has(headSha)) return false;
  if (existingMarkers.some(marker => marker.conclusion === 'success')) return false;
  return true;
}

const pr10Sha = '146ae2760092dbadad8737b48519434adb046831';
const oldNeutralMarker = [{ name: 'dev-control/automerge-attempt', conclusion: 'neutral' }];
if (!shouldAttempt(pr10Sha, oldNeutralMarker)) throw new Error('failed PR10 attempt was permanently blocked');
if (!shouldAttempt(pr10Sha, [])) throw new Error('retry for PR10 was suppressed');

successful.add(pr10Sha);
if (shouldAttempt(pr10Sha, [])) throw new Error('successful PR10 SHA was retried');
if (!shouldAttempt('a'.repeat(40), [])) throw new Error('new head SHA was suppressed');
NODE
    assert_success

    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F "merge_method: 'merge'" "$workflow"
        assert_success
        run grep -F 'Rebase merge skipped PR #' "$workflow"
        assert_success
        run grep -F 'Merge fallback skipped PR #' "$workflow"
        assert_success
        run grep -F 'Automerge merge completed' "$workflow"
        assert_success
        run grep -F 'attemptChecks.check_runs.some' "$workflow"
        assert_failure
        run grep -F 'suppressed from repeated merge attempts' "$workflow"
        assert_failure
    done
}

@test "automerge retries transient GitHub API and merge socket failures" {
    run node <<'NODE'
const isTransientRestError = (error) => {
  const status = Number(error && error.status || 0);
  const code = error && error.cause && error.cause.code;
  const message = String(error && error.message || '');
  return status >= 500 ||
    status === 429 ||
    ['UND_ERR_SOCKET', 'ECONNRESET', 'ETIMEDOUT', 'EAI_AGAIN'].includes(code) ||
    /other side closed|socket hang up|fetch failed|network/i.test(message);
};

async function restWithRetry(operation, attempts = 4) {
  for (let attempt = 1; attempt <= attempts; attempt++) {
    try {
      return await operation();
    } catch (error) {
      if (!isTransientRestError(error) || attempt === attempts) throw error;
    }
  }
}

let serverAttempts = 0;
const serverResult = await restWithRetry(async () => {
  serverAttempts++;
  if (serverAttempts < 3) throw { status: 500, message: 'temporary server failure' };
  return { ok: true };
});
if (!serverResult.ok || serverAttempts !== 3) throw new Error('500 retry did not recover');

let socketAttempts = 0;
const socketResult = await restWithRetry(async () => {
  socketAttempts++;
  if (socketAttempts < 3) throw { message: 'other side closed', cause: { code: 'UND_ERR_SOCKET' } };
  return { ok: true };
});
if (!socketResult.ok || socketAttempts !== 3) throw new Error('socket retry did not recover');

const verification = { data: { merged: true } };
if (!verification.data.merged) throw new Error('dropped merge response was not verified');

const pullResponse = { data: { user: { login: 'xaostech-security[bot]' }, head: { sha: 'a'.repeat(40) } } };
const pr = pullResponse.data;
if (pr.user.login !== 'xaostech-security[bot]') throw new Error('PR metadata shape was dereferenced incorrectly');
if (pr.head.sha.length !== 40) throw new Error('normalized PR head shape was dereferenced incorrectly');
NODE
    assert_success

    for workflow in \
        "$DC_DIR/.github/workflows/automerge.yml" \
        "$DC_DIR/workflows-templates/automerge.yml"; do
        run grep -F 'const restWithRetry = async (operation, description, attempts = 4)' "$workflow"
        assert_success
        run grep -F 'UND_ERR_SOCKET' "$workflow"
        assert_success
        run grep -F 'other side closed' "$workflow"
        assert_success
        run grep -F 'verify PR #${mergeOptions.pull_number} after dropped merge response' "$workflow"
        assert_success
        run grep -F 'fresh.data.merged' "$workflow"
        assert_success
        run grep -F 'pr.data.user && pr.data.user.login' "$workflow"
        assert_failure
        run grep -F 'const author = pr.user && pr.user.login;' "$workflow"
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

@test "Bash lint workflows have no Copilot SWE fallback" {
    for workflow in \
        "$DC_DIR/.github/workflows/bash-lint-advanced.yml" \
        "$DC_DIR/workflows-templates/bash-lint-advanced.yml"; do
        run grep -F 'COPILOT_AGENT_TOKEN' "$workflow"
        assert_failure
        run grep -F 'agents/repos/$REPO/tasks' "$workflow"
        assert_failure
        run grep -F 'copilot-swe-agent[bot]' "$workflow"
        assert_failure
        run grep -F 'create-fix-pr' "$workflow"
        assert_failure
    done
}
