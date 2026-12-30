#!/usr/bin/env bats
#
# Tests for repository-wide text replacement and excision across history
# (scripts/lib/git/replace.sh, driven through scripts/fix-history.sh --replace or --excise).
#
# Each test runs inside a throw-away git repository whose history repeatedly
# edits a single shared file, so rewriting an early commit forces conflicts in
# the later commits – the exact "hunt a string through an array of rebases"
# scenario the mode is meant to collapse into one pass.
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

    # A shared file carrying the token, re-edited by every commit so replaying a
    # rewritten early commit conflicts in the later ones.
    printf 'service old.example.com\nkeep me\n' >notes.txt
    git add notes.txt
    git commit --quiet -m "base notes"

    printf 'service old.example.com\nkeep me\nline two\n' >notes.txt
    git add notes.txt
    git commit --quiet -m "extend notes"

    # A second file that also carries the token in a different commit.
    printf 'endpoint = old.example.com\n' >config.ini
    git add config.ini
    git commit --quiet -m "add config"

    printf 'service old.example.com\nkeep me\nline two\nline three\n' >notes.txt
    git add notes.txt
    git commit --quiet -m "more notes"

    START_COUNT=$(git rev-list --count HEAD)
}

teardown() {
    cd /
    rm -rf "$REPO_DIR"
}

# Collect every commit tree in HEAD history for assertions.
_all_commits() {
    git rev-list HEAD
}

@test "literal replacement rewrites the token across all history in one pass" {
    REPLACE_NO_PUSH=true run bash "$FIX" --replace "old.example.com" "new.example.com" --range HEAD=all -y --no-cleanup
    assert_success

    # No commit tree still carries the old token.
    for c in $(_all_commits); do
        run git grep -F -- "old.example.com" "$c"
        assert_failure
    done

    # The new token is present at the tip in both files.
    run grep -F "new.example.com" notes.txt
    assert_success
    run grep -F "new.example.com" config.ini
    assert_success

    # Commit count is preserved and the working tree is clean.
    assert_equal "$(git rev-list --count HEAD)" "$START_COUNT"
    run git status --porcelain
    assert_output ""
}

@test "literal excise removes the token across all history in one pass" {
    REPLACE_NO_PUSH=true run bash "$FIX" --excise "old.example.com" --range HEAD=all -y --no-cleanup
    assert_success

    for c in $(_all_commits); do
        run git grep -F -- "old.example.com" "$c"
        assert_failure
    done

    run grep -F "old.example.com" notes.txt
    assert_failure
    run grep -F "old.example.com" config.ini
    assert_failure

    assert_equal "$(git rev-list --count HEAD)" "$START_COUNT"
    run git status --porcelain
    assert_output ""
}

@test "regex excise removes all matched substrings across history" {
    printf 'version v1.4 shipped\nversion v12.30 shipped\n' >versions.txt
    git add versions.txt
    git commit --quiet -m "add versions"

    REPLACE_NO_PUSH=true run bash "$FIX" --excise 'v[0-9]+\.[0-9]+' --regex --range HEAD=all -y --no-cleanup
    assert_success

    run grep -E "v[0-9]+\.[0-9]+" versions.txt
    assert_failure
}

@test "excise requires a search string" {
    REPLACE_NO_PUSH=true run bash "$FIX" --excise --range HEAD=all -y --no-cleanup
    assert_failure
    assert_output --partial "--excise requires a search string"
}

@test "conflicting successive edits are auto-resolved by accepting incoming" {
    # notes.txt is edited by three separate commits; rewriting the first forces
    # conflicts in the later two, which the theirs-then-replace loop resolves.
    REPLACE_NO_PUSH=true run bash "$FIX" --replace "old.example.com" "new.example.com" --range HEAD=all -y --no-cleanup
    assert_success

    # Every incremental line added by the later commits survived the rewrite.
    run grep -F "line two" notes.txt
    assert_success
    run grep -F "line three" notes.txt
    assert_success
    run grep -F "keep me" notes.txt
    assert_success

    # No rebase was left in progress.
    assert [ ! -d .git/rebase-merge ]
    assert [ ! -d .git/rebase-apply ]
}

@test "literal mode treats regex metacharacters as plain text" {
    printf 'match v1.0/beta here\ndecoy v1a0/beta here\n' >release.txt
    git add release.txt
    git commit --quiet -m "add release notes"

    REPLACE_NO_PUSH=true run bash "$FIX" --replace "v1.0/beta" "v2.0/stable" --range HEAD=all -y --no-cleanup
    assert_success

    # The literal match is replaced; the regex-only decoy ('.' as any char) is not.
    run grep -F "v2.0/stable" release.txt
    assert_success
    run grep -F "v1a0/beta" release.txt
    assert_success
    run grep -F "v2.0/beta" release.txt
    assert_failure
}

@test "regex mode replaces with a sed -E pattern" {
    printf 'version v1.4 shipped\nversion v12.30 shipped\n' >versions.txt
    git add versions.txt
    git commit --quiet -m "add versions"

    REPLACE_NO_PUSH=true run bash "$FIX" --replace 'v[0-9]+\.[0-9]+' 'vX.Y' --regex --range HEAD=all -y --no-cleanup
    assert_success

    run grep -F "version vX.Y shipped" versions.txt
    assert_success
    run grep -E "v[0-9]+\.[0-9]+" versions.txt
    assert_failure
}

@test "dry-run reports occurrences without rewriting history" {
    local before
    before=$(git rev-parse HEAD)

    REPLACE_NO_PUSH=true run bash "$FIX" --replace "old.example.com" "new.example.com" --range HEAD=all --dry-run
    assert_success
    assert_output --partial "DRY RUN"

    # HEAD is unchanged and the token is untouched.
    assert_equal "$(git rev-parse HEAD)" "$before"
    run git grep -F -- "old.example.com" HEAD
    assert_success
}

@test "no occurrences in range is a clean no-op" {
    local before
    before=$(git rev-parse HEAD)

    REPLACE_NO_PUSH=true run bash "$FIX" --replace "string-that-is-absent" "whatever" --range HEAD=all -y --no-cleanup
    assert_success
    assert_output --partial "No occurrences"
    assert_equal "$(git rev-parse HEAD)" "$before"
}
