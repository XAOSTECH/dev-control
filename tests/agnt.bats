#!/usr/bin/env bats
#
# Integration tests for host-managed AGNT paths
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

setup() {
    TEST_DIR=$(mktemp -d)
    mkdir -p "$TEST_DIR/repo/config/profiles" "$TEST_DIR/AGNT"
    printf 'AGNT_DIR="%s/AGNT"\n' "$TEST_DIR" >"$TEST_DIR/repo/config/profiles/repoVars.env"
    printf '#!/usr/bin/env bash\nexit 0\n' >"$TEST_DIR/AGNT/agent.sh"
    printf '#!/usr/bin/env bash\nexit 0\n' >"$TEST_DIR/AGNT/mcp_server.sh"
    chmod 755 "$TEST_DIR/AGNT/agent.sh" "$TEST_DIR/AGNT/mcp_server.sh"
}

teardown() {
    rm -rf "$TEST_DIR"
}

@test "mcp setup resolves AGNT_DIR from repoVars" {
    run bash -c "
        source '$BATS_TEST_DIRNAME/../scripts/mcp-setup.sh'
        DEV_CONTROL_DIR='$TEST_DIR/repo'
        agnt_load_dir
        printf '%s' \"\$AGNT_DIR\"
    "
    assert_success
    assert_output "$TEST_DIR/AGNT"
}

@test "containerise mounts only AGNT scripts read-only" {
    run bash -c "
        source '$BATS_TEST_DIRNAME/../scripts/containerise.sh'
        DEV_CONTROL_DIR='$TEST_DIR/repo'
        PROJECT_PATH='$TEST_DIR/project'
        mkdir -p '$TEST_DIR/project/.devcontainer'
        CFG_CONTAINER_NAME='test'
        CFG_GITHUB_USER='test'
        CFG_GITHUB_USER_EMAIL='test@example.com'
        CFG_GPG_KEY_ID=''
        CFG_TIMEZONE='UTC'
        CFG_MOUNT_GPG='false'
        CFG_MOUNT_DOCKER_SOCKET='false'
        CFG_MOUNT_GH_CONFIG='false'
        CFG_MOUNT_WRANGLER='false'
        CFG_ENABLE_NVIDIA_DEVICES='false'
        CFG_VSCODE_EXTENSIONS='github.copilot,GitHub.copilot-chat'
        generate_devcontainer_json '$TEST_DIR/project/.devcontainer'
        jq -e '
            .mounts | any(. | tostring | contains(\"target=/opt/agnt/agent.sh\") and contains(\"readonly\")) and
            any(. | tostring | contains(\"target=/opt/agnt/mcp_server.sh\") and contains(\"readonly\"))
        ' '$TEST_DIR/project/.devcontainer/devcontainer.json' >/dev/null
    "
    assert_success
}

@test "footer creates /opt/agnt without downloading AGNT scripts" {
    run bash -c "
        grep -q 'RUN mkdir -p /opt/agnt' '$BATS_TEST_DIRNAME/../config/containers/footer.Dockerfile'
        ! grep -q 'raw.githubusercontent.com/XAOSTECH/AGNT' '$BATS_TEST_DIRNAME/../config/containers/footer.Dockerfile'
    "
    assert_success
}
