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

@test "post-push interrupts do not trigger automatic rollback" {
    run bash -c "
        cd '$TEST_REPO'
        source '$COLOURS'
        source '$PRINT'
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/drop.sh'
        FIX_HISTORY_PRE_PUSH_HEAD=\$(git rev-parse HEAD)
        mark_fix_history_push_succeeded main backup/main-pre-drop-20261223T173115Z
        [[ \"\$FIX_HISTORY_PUSH_SUCCEEDED\" == 'true' ]]
        [[ \"\$FIX_HISTORY_PUSH_BRANCH\" == 'main' ]]
        [[ \"\$FIX_HISTORY_BACKUP_TAG\" == 'backup/main-pre-drop-20261223T173115Z' ]]
    "
    assert_success
    assert_output --partial 'interrupts will not trigger automatic rollback'
    assert_output --partial 'git fetch origin'
    assert_output --partial 'refs/tags/backup/main-pre-drop-20261223T173115Z'
}

@test "fix-history defaults to retaining backup refs and suppressing cleanup" {
    run grep -F 'NO_CLEANUP=true' "$BATS_TEST_DIRNAME/../scripts/fix-history.sh"
    assert_success
    run grep -F 'if [[ "${FIX_HISTORY_PUSH_SUCCEEDED:-false}" == "true" ]]' "$BATS_TEST_DIRNAME/../scripts/fix-history.sh"
    assert_success
    run grep -F 'automatic rollback disabled' "$BATS_TEST_DIRNAME/../scripts/fix-history.sh"
    assert_success
    run grep -F 'refs/tags/${_restore_tag}' "$BATS_TEST_DIRNAME/../scripts/fix-history.sh"
    assert_success
    run grep -F -- '--cleanup' "$BATS_TEST_DIRNAME/../scripts/fix-history.sh"
    assert_success
}

@test "history restore resolver accepts full, short and timestamp backup tag forms" {
    git tag "backup/main-pre-sign-20261211T174943Z"

    run bash -c "
        cd '$TEST_REPO'
        source '$COLOURS'
        source '$PRINT'
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/restore.sh'
        for candidate in \
            'backup/main-pre-sign-20261211T174943Z' \
            'main-pre-sign-20261211T174943Z' \
            '20261211T174943Z'; do
            resolve_backup_restore_ref \"\$candidate\"
            [[ \"\$RESTORE_RESOLVED_REF\" == 'backup/main-pre-sign-20261211T174943Z' ]]
            [[ \"\$RESTORE_RESOLVED_TARGET\" == 'main' ]]
        done
    "
    assert_success
}

@test "commit recreation preserves original author and committer identities" {
    git config user.name "xaos-bot"
    git config user.email "262248812+xaos-bot@users.noreply.github.com"
    GIT_AUTHOR_NAME="xaoscience" GIT_AUTHOR_EMAIL="69734795+xaoscience@users.noreply.github.com" \
        GIT_COMMITTER_NAME="xaos-bot" GIT_COMMITTER_EMAIL="262248812+xaos-bot@users.noreply.github.com" \
        git commit --allow-empty --quiet -m "fix(server): preserve identity"

    run bash -c "
        cd '$TEST_REPO'
        source '$COLOURS'
        source '$PRINT'
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/sign.sh'
        ORIGINAL_BRANCH='main'
        RANGE='HEAD~1..HEAD'
        SIGN_MODE=false
        REAUTHOR_MODE=false
        normalize_sign_range
        recreate_sign_range_commit_tree '$RANGE'
        [[ \"\$(git log -1 --format='%an')\" == 'xaoscience' ]]
        [[ \"\$(git log -1 --format='%ae')\" == '69734795+xaoscience@users.noreply.github.com' ]]
        [[ \"\$(git log -1 --format='%cn')\" == 'xaos-bot' ]]
        [[ \"\$(git log -1 --format='%ce')\" == '262248812+xaos-bot@users.noreply.github.com' ]]
    "
    assert_success
}

@test "sign preflight defaults to omitting superseded bot committer from message" {
    local gnupg_home="$TEST_REPO/gpg"
    mkdir -p "$gnupg_home"
    chmod 700 "$gnupg_home"

    run bash -c "
        set -e
        export GNUPGHOME='$gnupg_home'
        gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key \
            'xaoscience <69734795+xaoscience@users.noreply.github.com>' rsa2048 sign 0 >/dev/null 2>&1
        cd '$TEST_REPO'
        git config user.name 'xaoscience'
        git config user.email '69734795+xaoscience@users.noreply.github.com'
        git config commit.gpgsign false
        git config tag.gpgsign false

        git config user.signingkey \"\$(gpg --with-colons --list-secret-keys 69734795+xaoscience@users.noreply.github.com 2>/dev/null | awk -F: '/^sec:/{print \$5; exit}')\"

        GIT_AUTHOR_NAME='xaoscience' GIT_AUTHOR_EMAIL='69734795+xaoscience@users.noreply.github.com' \
            GIT_COMMITTER_NAME='xaostech[bot]' GIT_COMMITTER_EMAIL='260314499+xaostech[bot]@users.noreply.github.com' \
            git commit --allow-empty -m 'fix(bot): preserve bot provenance' -q
        bot_commit=\$(git rev-parse HEAD)

        GIT_AUTHOR_NAME='xaoscience' GIT_AUTHOR_EMAIL='69734795+xaoscience@users.noreply.github.com' \
            GIT_COMMITTER_NAME='xaoscience' GIT_COMMITTER_EMAIL='69734795+xaoscience@users.noreply.github.com' \
            git commit --allow-empty -m 'fix(user): preserve personal provenance' -q

        source '$COLOURS'
        source '$PRINT'
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/sign.sh'
        ORIGINAL_BRANCH='main'
        RANGE='HEAD~2..HEAD'
        SIGN_MODE=true
        REAUTHOR_MODE=false
        BOT_NAME='xaos-bot'
        BOT_EMAIL='262248812+xaos-bot@users.noreply.github.com'
        BOT_APP_LOGIN='xaostech[bot]'
        PRESERVE_SUPERSEDED_COMMITTER=false
        normalize_sign_range
        preflight_signing_keys \"\$RANGE\"
        recreate_sign_range_commit_tree \"\$RANGE\"
        [[ \"\$SIGN_RANGE_IDENTITY_RESULT\" == 'override' ]]

        [[ \"\$(git log -1 --format='%an')\" == 'xaoscience' ]]
        [[ \"\$(git log -1 --format='%cn')\" == 'xaoscience' ]]

        bot_new=\$(git rev-parse HEAD~1)
        [[ \"\$(git show -s --format='%cn' \"\$bot_new\")\" == 'xaoscience' ]]
        [[ \"\$(git show -s --format='%ce' \"\$bot_new\")\" == '69734795+xaoscience@users.noreply.github.com' ]]
        [[ \"\$(git show -s --format='%G?' \"\$bot_new\")\" == 'G' ]]
        [[ \"\$(git show -s --format='%G?' HEAD)\" == 'G' ]]
        personal_fingerprint=\$(gpg --with-colons --list-secret-keys 69734795+xaoscience@users.noreply.github.com 2>/dev/null | awk -F: '/^fpr:/{print \$10; exit}')
        [[ \"\$(git show -s --format='%GF' \"\$bot_new\")\" == \"\$personal_fingerprint\" ]]
        [[ \"\$(git show -s --format='%GF' HEAD)\" == \"\$personal_fingerprint\" ]]
        ! git show -s --format='%B' \"\$bot_new\" | grep -Fq 'Co-authored-by: xaostech[bot] <260314499+xaostech[bot]@users.noreply.github.com>'
    "
    assert_success
}

@test "sign preflight preserves superseded bot committer when explicitly enabled" {
    local gnupg_home="$TEST_REPO/gpg-no-bot"
    mkdir -p "$gnupg_home"
    chmod 700 "$gnupg_home"

    run bash -c "
        set -e
        export GNUPGHOME='$gnupg_home'
        gpg --batch --pinentry-mode loopback --passphrase '' --quick-generate-key \
            'xaoscience <69734795+xaoscience@users.noreply.github.com>' rsa2048 sign 0 >/dev/null 2>&1
        cd '$TEST_REPO'
        git config user.name 'xaoscience'
        git config user.email '69734795+xaoscience@users.noreply.github.com'
        git config commit.gpgsign false
        git config tag.gpgsign false
        GIT_AUTHOR_NAME='xaoscience' GIT_AUTHOR_EMAIL='69734795+xaoscience@users.noreply.github.com' \
            GIT_COMMITTER_NAME='xaostech[bot]' GIT_COMMITTER_EMAIL='260314499+xaostech[bot]@users.noreply.github.com' \
            git commit --allow-empty -m 'fix(bot): requires bot key' -q
        before=\$(git rev-parse HEAD)

        source '$COLOURS'
        source '$PRINT'
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/sign.sh'
        RANGE='HEAD~1..HEAD'
        SIGN_MODE=true
        BOT_NAME='xaos-bot'
        BOT_EMAIL='262248812+xaos-bot@users.noreply.github.com'
        BOT_APP_LOGIN='xaostech[bot]'
        PRESERVE_SUPERSEDED_COMMITTER=true
        normalize_sign_range
        preflight_signing_keys \"\$RANGE\"
        [[ \"\$(git rev-parse HEAD)\" == \"\$before\" ]]
        recreate_sign_range_commit_tree \"\$RANGE\"
        [[ \"\$SIGN_RANGE_IDENTITY_RESULT\" == 'preserved' ]]
        [[ \"\$(git show -s --format='%cn' HEAD)\" == 'xaoscience' ]]
        [[ \"\$(git show -s --format='%ce' HEAD)\" == '69734795+xaoscience@users.noreply.github.com' ]]
        [[ \"\$(git show -s --format='%G?' HEAD)\" == 'G' ]]
        [[ \"\$(git show -s --format='%GF' HEAD)\" == \"\$(gpg --with-colons --list-secret-keys 69734795+xaoscience@users.noreply.github.com 2>/dev/null | awk -F: '/^fpr:/{print \$10; exit}')\" ]]
        git show -s --format='%B' HEAD | grep -Fq 'Co-authored-by: xaostech[bot] <260314499+xaostech[bot]@users.noreply.github.com>'
    "
    assert_success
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

@test "non-forced object repair fails promptly without an interactive terminal" {
    local commit_sha
    commit_sha=$(git rev-parse HEAD)
    local object_file=".git/objects/${commit_sha:0:2}/${commit_sha:2}"

    chmod u+w "$object_file"
    printf 'corrupt' > "$object_file"

    local stderr_file="$TEST_REPO/non-forced.stderr"
    run bash -c "cd '$TEST_REPO'; source '$COLOURS'; source '$PRINT'; source '$BACKUP'; ASSUME_YES=false; FORCE_REPAIR=false; DRY_RUN=false; check_backup_object_integrity </dev/null 2>'$stderr_file'"

    assert_failure
    run grep -F "No interactive terminal available" "$stderr_file"
    assert_success
}

@test "object repair quarantines corruption and re-fetches from origin" {
    local remote="$TEST_REPO/remote.git"
    git init --bare --quiet --initial-branch=main "$remote"
    git remote add origin "$remote"
    git push --quiet -u origin main

    local commit_sha object_file
    commit_sha=$(git rev-parse HEAD)
    object_file=".git/objects/${commit_sha:0:2}/${commit_sha:2}"

    assert [ -f "$object_file" ]
    chmod u+w "$object_file"
    printf 'corrupt' > "$object_file"

    local stderr_file="$TEST_REPO/repair.stderr"
    run bash -c "cd '$TEST_REPO'; source '$COLOURS'; source '$PRINT'; source '$BACKUP'; ASSUME_YES=true; FORCE_REPAIR=false; DRY_RUN=false; check_backup_object_integrity 2>'$stderr_file'"

    assert_success

    run git -C "$TEST_REPO" fsck --full --no-reflogs --no-dangling --no-progress
    assert_success

    run grep -F "Repository object integrity restored" "$stderr_file"
    assert_success

    run grep -F "Repair 1/5" "$stderr_file"
    assert_success
    run grep -F "Repair 5/5" "$stderr_file"
    assert_success
}

@test "object repair quarantines corrupted packs and re-fetches from origin" {
    local remote="$TEST_REPO/remote-pack.git"
    git init --bare --quiet --initial-branch=main "$remote"
    git remote add origin "$remote"
    git push --quiet -u origin main
    git gc --quiet --prune=now

    local pack
    pack=$(find "$TEST_REPO/.git/objects/pack" -type f -name '*.pack' | head -1)
    assert [ -n "$pack" ]
    chmod u+w "$pack"
    printf 'corrupt-pack' > "$pack"

    local stderr_file="$TEST_REPO/pack-repair.stderr"
    run bash -c "cd '$TEST_REPO'; source '$COLOURS'; source '$PRINT'; source '$BACKUP'; ASSUME_YES=true; FORCE_REPAIR=false; DRY_RUN=false; check_backup_object_integrity 2>'$stderr_file'"

    assert_success

    run git -C "$TEST_REPO" fsck --full --no-reflogs --no-dangling --no-progress
    assert_success

    run grep -F "Repository object integrity restored" "$stderr_file"
    assert_success
}

@test "object repair quarantines refs that point to missing objects" {
    local remote="$TEST_REPO/remote-ref.git"
    git init --bare --quiet --initial-branch=main "$remote"
    git remote add origin "$remote"
    git push --quiet -u origin main

    mkdir -p "$TEST_REPO/.git/refs/heads/feat"
    printf '1342156931137e0aac1e02a2280c2fe8026ca754\n' > "$TEST_REPO/.git/refs/heads/feat/gum-tui-themes"

    local stderr_file="$TEST_REPO/ref-repair.stderr"
    run bash -c "cd '$TEST_REPO'; source '$COLOURS'; source '$PRINT'; source '$BACKUP'; ASSUME_YES=true; FORCE_REPAIR=false; DRY_RUN=false; check_backup_object_integrity 2>'$stderr_file'"

    assert_success
    assert [ ! -e "$TEST_REPO/.git/refs/heads/feat/gum-tui-themes" ]

    run git -C "$TEST_REPO" fsck --full --no-reflogs --no-dangling --no-progress
    assert_success

    run grep -F "Quarantined" "$stderr_file"
    assert_success
}

@test "reachable integrity rejects a broken HEAD graph gap" {
    local commit1 commit2 commit3
    echo "one" > "$TEST_REPO/one.txt"
    git add one.txt
    git commit --quiet -m "one"
    commit1=$(git rev-parse HEAD)

    echo "two" > "$TEST_REPO/two.txt"
    git add two.txt
    git commit --quiet -m "two"
    commit2=$(git rev-parse HEAD)

    echo "three" > "$TEST_REPO/three.txt"
    git add three.txt
    git commit --quiet -m "three"
    commit3=$(git rev-parse HEAD)

    local middle_object=".git/objects/${commit2:0:2}/${commit2:2}"
    rm -f "$middle_object"

    local stderr_file="$TEST_REPO/graph-gap.stderr"
    run bash -c "cd '$TEST_REPO'; source '$COLOURS'; source '$PRINT'; source '$BACKUP'; check_backup_reachable_integrity 2>'$stderr_file'"

    assert_failure
    run grep -F "HEAD ancestry traversal failed" "$stderr_file"
    assert_success

    run git cat-file -e "HEAD^{commit}"
    assert_success
}

@test "recycler creates a regenerated corrupted fixture" {
    local fixture_root="$TEST_REPO/recycle-fixtures"
    mkdir -p "$fixture_root"

    run env TEST_REPO_DIR="$fixture_root" TEST_GNUPGHOME="$fixture_root/.gnupg" \
        bash "$BATS_TEST_DIRNAME/../scripts/recycle-test-repo.sh" --only corrupted --no-gpg

    assert_success
    assert [ -d "$fixture_root/corrupted/.git" ]
    assert [ -d "$fixture_root/corrupted-origin.git" ]
    assert [ -f "$fixture_root/corrupted/.git/CORRUPTION.txt" ]
    assert [ -f "$fixture_root/corrupted/.git/refs/heads/feat/gum-tui-themes" ]

    run git -C "$fixture_root/corrupted" rev-list --parents HEAD
    assert_failure

    run git -C "$fixture_root/corrupted" cat-file -e "HEAD^{commit}"
    assert_success
}
