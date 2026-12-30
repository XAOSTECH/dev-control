#!/usr/bin/env bats
#
# Tests for file displacement from repository history
# (scripts/lib/git/displace.sh, driven through scripts/fix-history.sh --displace).
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

setup() {
    FIX="$BATS_TEST_DIRNAME/../scripts/fix-history.sh"
    REPO_DIR=$(mktemp -d)
    cd "$REPO_DIR"
    git init --quiet --initial-branch=main
    git config user.email "test@example.invalid"
    git config user.name "Test"
    git config commit.gpgsign false
    git config tag.gpgsign false

    printf 'keep me\n'    >notes.txt
    printf 'secret data\n' >secret.key
    git add notes.txt secret.key
    git commit --quiet -m "base with secret"

    printf 'more notes\n' >>notes.txt
    printf 'updated\n'    >>secret.key
    git add .
    git commit --quiet -m "update both"

    printf 'final notes\n' >>notes.txt
    git add notes.txt
    git commit --quiet -m "notes only"

    START_COUNT=$(git rev-list --count HEAD)
}

teardown() {
    cd /
    rm -rf "$REPO_DIR"
}

@test "displacing by basename removes the file from every commit" {
    REPLACE_NO_PUSH=true run bash "$FIX" --displace secret.key --range HEAD=all -y --no-cleanup
    assert_success

    for c in $(git rev-list HEAD); do
        run git ls-tree -r --name-only "$c"
        refute_output --partial "secret.key"
    done

    assert_equal "$(git rev-list --count HEAD)" "$START_COUNT"
    run git status --porcelain
    assert_output ""
}

@test "displacing by exact path spares files at other depths" {
    mkdir -p config
    printf 'db password\n' >config/secret.key
    git add config/secret.key
    git commit --quiet -m "add nested secret"

    REPLACE_NO_PUSH=true run bash "$FIX" --displace ./config/secret.key --range HEAD=all -y --no-cleanup
    assert_success

    for c in $(git rev-list HEAD); do
        run git ls-tree -r --name-only "$c"
        refute_output --partial "config/secret.key"
        # root-level secret.key must still be present in earlier commits
    done
    # root-level secret.key survives in the tip
    run git ls-tree -r --name-only HEAD
    assert_output --partial "secret.key"
}

@test "displace dry-run reports without rewriting" {
    local before
    before=$(git rev-parse HEAD)

    REPLACE_NO_PUSH=true run bash "$FIX" --displace secret.key --range HEAD=all --dry-run
    assert_success
    assert_output --partial "DRY RUN"
    assert_equal "$(git rev-parse HEAD)" "$before"
}

@test "displace no-op when file is absent from the range" {
    local before
    before=$(git rev-parse HEAD)

    REPLACE_NO_PUSH=true run bash "$FIX" --displace no-such-file.txt --range HEAD=all -y --no-cleanup
    assert_success
    assert_output --partial "nothing to do"
    assert_equal "$(git rev-parse HEAD)" "$before"
}

@test "displace fails without a pattern" {
    REPLACE_NO_PUSH=true run bash "$FIX" --displace
    assert_failure
    assert_output --partial "--displace requires a file pattern"
}
