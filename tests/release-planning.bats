#!/usr/bin/env bats
#
# Release planning tests for the manual-dispatch decision in release.yml
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

setup() {
    FIXTURE=$(mktemp -d)
    REPO="$FIXTURE/repo"
    BIN_DIR="$FIXTURE/bin"
    PLAN="$FIXTURE/release-plan.sh"
    mkdir -p "$REPO" "$BIN_DIR"

    git -C "$REPO" init -q
    git -C "$REPO" config user.name fixture
    git -C "$REPO" config user.email fixture@example.invalid
    printf '0\n' >"$REPO/change.txt"
    git -C "$REPO" add change.txt
    git -C "$REPO" commit -qm initial
    git -C "$REPO" tag v0.5.20

    for count in $(seq 1 29); do
        printf '%s\n' "$count" >"$REPO/change.txt"
        git -C "$REPO" commit -qam "change $count"
    done
    git -C "$REPO" tag v0.5.21
    printf '30\n' >"$REPO/change.txt"
    git -C "$REPO" commit -qam "change 30"

    cat >"$BIN_DIR/gh" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == "api" ]]; then
    printf '%s\n' '{"tag_name":"v0.5.21","name":"Release v0.5.21"}'
    exit 0
fi
if [[ "$1" == "release" && "$2" == "view" ]]; then
    [[ "$3" == "v0.5.20" || "$3" == "v0.5.21" ]]
    exit
fi
exit 1
EOF
    chmod +x "$BIN_DIR/gh"

    awk '
        /- name: Determine version/ { found = 1; next }
        found && /^        run: \|/ { script = 1; next }
        script && /^      - name:/ { exit }
        script { sub(/^          /, ""); print }
    ' "$BATS_TEST_DIRNAME/../.github/workflows/release.yml" >"$FIXTURE/release-plan.raw"

    sed \
        -e 's@${{ github.event_name }}@workflow_dispatch@g' \
        -e 's@${{ github.repository }}@owner/repo@g' \
        -e 's@${{ github.event.inputs.version }}@${VERSION_INPUT}@g' \
        -e 's@${{ github.event.inputs.new_release_threshold || '\''30'\'' }}@${NEW_RELEASE_THRESHOLD}@g' \
        -e 's@${{ github.event.inputs.force_new_release }}@${FORCE_NEW_RELEASE}@g' \
        -e 's@${{ github.event.inputs.normalize_version }}@${NORMALIZE_VERSION}@g' \
        -e 's@${{ github.event.inputs.consolidate }}@${CONSOLIDATE}@g' \
        "$FIXTURE/release-plan.raw" >"$PLAN"
}

teardown() {
    rm -rf "$FIXTURE"
}

run_plan() {
    local version="$1"
    local threshold="$2"
    local force="${3:-false}"
    local consolidate="${4:-false}"
    : >"$FIXTURE/output"
    run env \
        PATH="$BIN_DIR:$PATH" \
        GITHUB_OUTPUT="$FIXTURE/output" \
        VERSION_INPUT="$version" \
        NEW_RELEASE_THRESHOLD="$threshold" \
        FORCE_NEW_RELEASE="$force" \
        NORMALIZE_VERSION=true \
        CONSOLIDATE="$consolidate" \
        bash -c "cd '$REPO' && bash '$PLAN'"
}

@test "request below cumulative ceiling targets the current release" {
    run_plan "0.5.22" 31
    assert_success
    grep -Fx 'version=0.5.21' "$FIXTURE/output"
    grep -Fx 'tag_name=v0.5.21' "$FIXTURE/output"
}

@test "cumulative ceiling creates the next patch without depending on latest tag" {
    run_plan "current" 30
    assert_success
    grep -Fx 'version=0.5.22' "$FIXTURE/output"
    grep -Fx 'tag_name=v0.5.22' "$FIXTURE/output"
    refute_output --partial "latest tag"
}

@test "force_new_release explicitly bypasses the cumulative ceiling" {
    run_plan "current" 31 true
    assert_success
    grep -Fx 'release_type=new' "$FIXTURE/output"
    grep -Fx 'tag_name=v0.5.22' "$FIXTURE/output"
}

@test "consolidation preserves its explicit historical target" {
    run_plan "0.5.20" 31 false true
    assert_success
    grep -Fx 'release_type=consolidation' "$FIXTURE/output"
    grep -Fx 'tag_name=v0.5.20' "$FIXTURE/output"
}

@test "update delegates version planning to release.yml" {
    run grep -F -- '-f version=current' "$BATS_TEST_DIRNAME/../.github/workflows/update.yml"
    assert_success

    run grep -F -- '-f new_release_threshold="$NEW_RELEASE_THRESHOLD"' "$BATS_TEST_DIRNAME/../.github/workflows/update.yml"
    assert_success

    run grep -F 'cumulative_count=' "$BATS_TEST_DIRNAME/../.github/workflows/update.yml"
    assert_failure
}
