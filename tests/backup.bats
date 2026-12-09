#!/usr/bin/env bats
#
# Tests for the shared Git backup utilities.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

setup() {
    COLOURS="$BATS_TEST_DIRNAME/../scripts/lib/colours.sh"
    PRINT="$BATS_TEST_DIRNAME/../scripts/lib/print.sh"
    BACKUP="$BATS_TEST_DIRNAME/../scripts/lib/git/backup.sh"

    TEST_REPO=$(mktemp -d)
    cd "$TEST_REPO"
    git init --quiet --initial-branch=main
    git config user.email "test@example.invalid"
    git config user.name "Test"

    echo "base" > base.txt
    git add base.txt
    git commit --quiet -m "base"
}

teardown() {
    cd /
    rm -rf "$TEST_REPO"
}

@test "create_backup_bundle returns only the bundle path and produces a valid bundle" {
    local bundle="$TEST_REPO/test-backup.bundle"
    local stderr_file="$TEST_REPO/bundle.stderr"

    run bash -c "cd '$TEST_REPO'; source '$COLOURS'; source '$PRINT'; source '$BACKUP'; create_backup_bundle '$bundle' 2>'$stderr_file'"

    assert_success
    assert_output "$bundle"
    assert [ -f "$bundle" ]

    run git -C "$TEST_REPO" bundle verify "$bundle"
    assert_success
}

@test "create_backup_tag returns only the tag name" {
    local stderr_file="$TEST_REPO/tag.stderr"

    run bash -c "cd '$TEST_REPO'; source '$COLOURS'; source '$PRINT'; source '$BACKUP'; create_backup_tag main-pre-sign backup HEAD 2>'$stderr_file'"

    assert_success
    assert_output --regexp '^backup/main-pre-sign-'
    assert [ "$(git tag --list 'backup/main-pre-sign-*' | wc -l | tr -d ' ')" -eq 1 ]
}

@test "backup creation refuses corrupted object databases" {
    local commit_sha
    commit_sha=$(git rev-parse HEAD)
    local object_file
    object_file=".git/objects/${commit_sha:0:2}/${commit_sha:2}"

    chmod u+w "$object_file"
    printf 'corrupt' > "$object_file"

    local stderr_file="$TEST_REPO/corrupt.stderr"
    run bash -c "cd '$TEST_REPO'; source '$COLOURS'; source '$PRINT'; source '$BACKUP'; create_backup_bundle '$TEST_REPO/corrupt-backup.bundle' 2>'$stderr_file'"

    assert_failure
    run grep -F "Repository object integrity check failed" "$stderr_file"
    assert_success
    assert [ ! -e "$TEST_REPO/corrupt-backup.bundle" ]
}
