#!/usr/bin/env bats
#
# Tests for the dedup nest check (scripts/lib/git/dedu.sh, driven through
# scripts/fix-history.sh). Each test runs inside a throw-away git repository
# whose history contains both a consecutive duplicate run and a non-adjacent
# ("abba abba") nest, so consecutive-only and nested resolution can be told
# apart. The root commit doubles as an untouchable boundary.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

# Commit a distinct file under a given subject so every tree differs.
_commit() {
    printf '%s @ %s\n' "$2" "$(date +%s%N)" > "$2"
    git add "$2"
    git commit --quiet -m "$1"
}

setup() {
    FIX="$BATS_TEST_DIRNAME/../scripts/fix-history.sh"
    REPO_DIR=$(mktemp -d)
    cd "$REPO_DIR"
    git init --quiet --initial-branch=main
    git config user.email "test@example.invalid"
    git config user.name "Test"
    git config commit.gpgsign false
    git config tag.gpgsign false

    _commit "base"  base.txt   # root — the untouchable boundary
    BASE=$(git rev-parse HEAD)
    _commit "alpha" a1.txt
    _commit "beta"  b1.txt
    _commit "alpha" a2.txt      # non-adjacent duplicate of "alpha"
    _commit "beta"  b2.txt      # non-adjacent duplicate of "beta"
    _commit "gamma" g1.txt
    _commit "gamma" g2.txt      # consecutive duplicate of "gamma"
    _commit "final" f1.txt      # unique tip
}

teardown() {
    cd /
    rm -rf "$REPO_DIR"
}

@test "history sync retries fetch and falls back to exact ls-remote verification" {
    run bash -c "
        set -e
        source '$BATS_TEST_DIRNAME/../scripts/lib/colours.sh'
        source '$BATS_TEST_DIRNAME/../scripts/lib/print.sh'
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/worktree.sh'
        root=\$(mktemp -d)
        git init --bare -q --initial-branch=main \"\$root/remote.git\"
        git clone -q \"\$root/remote.git\" \"\$root/local\"
        cd \"\$root/local\"
        git config user.email test@example.invalid
        git config user.name Test
        echo base >base.txt
        git add base.txt
        git commit -q -m base
        git push -q -u origin main

        git update-ref -d refs/remotes/origin/main
        git() {
            if [[ \"\$1\" == fetch ]]; then
                count_file=\"\$root/fetch.count\"
                count=\$(cat \"\$count_file\" 2>/dev/null || echo 0)
                count=\$((count + 1))
                echo \"\$count\" >\"\$count_file\"
                if [[ \$count -eq 1 ]]; then
                    return 1
                fi
            fi
            command git \"\$@\"
        }
        export -f git
        DRY_RUN=false
        sync_history_remote
        test \$(git rev-parse HEAD) = \$(git rev-parse refs/remotes/origin/main)

        git update-ref -d refs/remotes/origin/main
        git() {
            if [[ \"\$1\" == fetch ]]; then
                return 1
            fi
            command git \"\$@\"
        }
        export -f git
        sync_history_remote
        test \$(git rev-parse HEAD) = \$(git rev-parse refs/remotes/origin/main)
    "
    assert_success
}

@test "commit message cleaner removes duplicate lines paragraphs and provenance" {
    run bash -c "
        set -e
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/message.sh'
        f=\$(mktemp)
        cat > \"\$f\" <<'EOF'
chore: humanise hard-wrapped comments and prose
chore: humanise hard-wrapped comments and prose

Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.
Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.

PR: #43
Workflow run: https://example.invalid/run/43
PR: #43
Workflow run: https://example.invalid/run/43
EOF
        clean_commit_message_file \"\$f\"
        cp \"\$f\" \"\$f.first\"
        clean_commit_message_file \"\$f\"
        cmp -s \"\$f\" \"\$f.first\"
        test \$(grep -Fxc 'chore: humanise hard-wrapped comments and prose' \"\$f\") -eq 1
        test \$(grep -Fxc 'Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.' \"\$f\") -eq 1
        test \$(grep -Fxc 'PR: #43' \"\$f\") -eq 1
        test \$(grep -Fxc 'Workflow run: https://example.invalid/run/43' \"\$f\") -eq 1
    "
    assert_success
}

@test "message script clean-current mode is idempotent" {
    run bash -c "
        set -e
        cd '$REPO_DIR'
        git commit --allow-empty -m 'chore: humanise hard-wrapped comments and prose' -m 'chore: humanise hard-wrapped comments and prose' -m 'Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.' -m 'Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.' -q
        bash '$BATS_TEST_DIRNAME/../scripts/lib/git/message.sh' --clean-current
        before=\$(git rev-parse HEAD)
        bash '$BATS_TEST_DIRNAME/../scripts/lib/git/message.sh' --clean-current
        after=\$(git rev-parse HEAD)
        test \"\$before\" = \"\$after\"
        test \$(git show -s --format='%B' HEAD | grep -Fxc 'chore: humanise hard-wrapped comments and prose') -eq 1
        test \$(git show -s --format='%B' HEAD | grep -Fxc 'Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.') -eq 1
    "
    assert_success
}

@test "sign recreation cleans duplicate commit messages" {
    run bash -c "
        set -e
        cd '$REPO_DIR'
        git commit --allow-empty -m 'chore: humanise hard-wrapped comments and prose' -m 'chore: humanise hard-wrapped comments and prose' -m 'Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.' -m 'Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.' -q
        source '$BATS_TEST_DIRNAME/../scripts/lib/colours.sh'
        source '$BATS_TEST_DIRNAME/../scripts/lib/print.sh'
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/sign.sh'
        RANGE='HEAD~1..HEAD'
        SIGN_MODE=false
        REAUTHOR_MODE=false
        ORIGINAL_BRANCH='main'
        recreate_sign_range_commit_tree \"\$RANGE\"
        test \$(git show -s --format='%B' HEAD | grep -Fxc 'chore: humanise hard-wrapped comments and prose') -eq 1
        test \$(git show -s --format='%B' HEAD | grep -Fxc 'Rejoin editor/AI hard-wrapped comment and prose paragraphs onto single logical lines.') -eq 1
    "
    assert_success
}

@test "topology filter-branch recreation cleans duplicate commit messages" {
    run bash -c "
        set -e
        cd '$REPO_DIR'
        git commit --allow-empty -m 'chore: humanise hard-wrapped comments and prose' -m 'chore: humanise hard-wrapped comments and prose' -m 'Repeated topology line' -m 'Repeated topology line' -q
        source '$BATS_TEST_DIRNAME/../scripts/lib/colours.sh'
        source '$BATS_TEST_DIRNAME/../scripts/lib/print.sh'
        source '$BATS_TEST_DIRNAME/../scripts/lib/git/topology.sh'
        sign_commits_preserving_dates main
        test \$(git show -s --format='%B' HEAD | grep -Fxc 'chore: humanise hard-wrapped comments and prose') -eq 1
        test \$(git show -s --format='%B' HEAD | grep -Fxc 'Repeated topology line') -eq 1
        test \$(git rev-list --count HEAD) -eq 9
    "
    assert_success
}

@test "message script stdin cleaner is available to history rewrite filters" {
    run bash -c "
        set -e
        printf '%s\n\n%s\n%s\n' 'chore: humanise hard-wrapped comments and prose' 'Repeated text' 'Repeated text' |
            bash '$BATS_TEST_DIRNAME/../scripts/lib/git/message.sh' --clean-text-stdin >\"\$BATS_TMPDIR/message-cleaned.txt\"
        test \$(grep -Fxc 'Repeated text' \"\$BATS_TMPDIR/message-cleaned.txt\") -eq 1
    "
    assert_success
}

@test "cc cleans duplicate text in a unique commit" {
    local clean_base
    clean_base=$(git rev-parse HEAD)
    git commit --allow-empty -m 'fix: unique commit message' -m 'Repeated body line' -m 'Repeated body line' -q

    run bash -c "bash '$FIX' --cc --no-cleanup --range ${clean_base}..HEAD -y"
    assert_success
    test "$(git show -s --format='%B' HEAD | grep -Fxc 'Repeated body line')" -eq 1
    assert_equal "$(git rev-list --count "${clean_base}..HEAD")" "1"
}

@test "cc ignores submodule-only dirty state instead of prompting for a stash" {
    run bash -c "
        set -e
        source_dir=\$(mktemp -d)
        cd \"\$source_dir\"
        git init -q -b main
        git config user.name 'Test'
        git config user.email 'test@example.invalid'
        git commit --allow-empty -q -m 'submodule base'

        cd '$REPO_DIR'
        git -c protocol.file.allow=always submodule add -q \"\$source_dir\" nested
        git commit -q -m 'add nested submodule'
        cd \"\$source_dir\"
        git commit --allow-empty -q -m 'submodule later'
        later_sha=\$(git rev-parse HEAD)
        cd '$REPO_DIR/nested'
        git fetch -q origin
        git checkout -q \"\$later_sha\"
        cd ..

        log=\$(mktemp)
        bash '$FIX' --cc --dry-run --no-cleanup --range HEAD~1..HEAD -y >\"\$log\" 2>&1
        ! grep -Fq 'Working tree has uncommitted changes' \"\$log\"
        grep -Fq 'Preserving unstashable submodule change: nested' \"\$log\"
    "
    assert_success
}

@test "cc is separate from dedu and does not squash same-subject commits" {
    local cc_base
    cc_base=$(git rev-parse HEAD)
    git commit --allow-empty -m 'fix: same subject' -q
    git commit --allow-empty -m 'fix: same subject' -q

    run bash -c "bash '$FIX' --cc --no-cleanup --range ${cc_base}..HEAD -y"
    assert_success
    assert_equal "$(git rev-list --count "${cc_base}..HEAD")" "2"
    assert_equal "$(git log --format='%s' "${cc_base}..HEAD" | grep -c '^fix: same subject$')" "2"
}

@test "cc rejects conflicting dedu mode" {
    run bash -c "bash '$FIX' --cc --dedu --no-cleanup --range HEAD~1..HEAD -y"
    assert_failure
    assert_output --partial "--cc/--clean-commits is standalone"
}

@test "dedu does not clean a unique commit message" {
    local dedu_base
    dedu_base=$(git rev-parse HEAD)
    git commit --allow-empty -m 'fix: unique commit message' -m 'Repeated body line' -m 'Repeated body line' -q

    run bash -c "printf 'y\nn\n' | bash '$FIX' --dedu --no-cleanup --range ${dedu_base}..HEAD"
    assert_success
    test "$(git show -s --format='%B' HEAD | grep -Fxc 'Repeated body line')" -eq 2
}

@test "cc rejects ranges that do not end at HEAD" {
    local range_base
    range_base=$(git rev-parse HEAD~2)
    local range_tip
    range_tip=$(git rev-parse HEAD~1)

    run bash -c "bash '$FIX' --cc --no-cleanup --range ${range_base}..${range_tip} -y"
    assert_failure
    assert_output --partial "range ending at HEAD"
}

@test "cc accepts HEAD=3 and normalises it to HEAD~3..HEAD" {
    git commit --allow-empty -m 'fix: cc tip' -m 'Repeated cc line' -m 'Repeated cc line' -q

    run bash -c "bash '$FIX' --cc --no-cleanup --range HEAD=3 -y"
    assert_success
    assert_output --partial "Normalised relative RANGE"
    assert_equal "$(git rev-list --count HEAD~3..HEAD)" "3"
    test "$(git show -s --format='%B' HEAD | grep -Fxc 'Repeated cc line')" -eq 1
}

@test "inclusive SHA range normalises to the target parent and HEAD" {
    local target
    target=$(git rev-parse HEAD~3)

    run bash -c "cd '$REPO_DIR'; source '$BATS_TEST_DIRNAME/../scripts/lib/git/sign.sh'; RANGE='HEAD=$target'; normalize_sign_range; echo \"RANGE=\$RANGE\""
    assert_success
    assert_output --partial "RANGE=${target}^..HEAD"
}

@test "dedu (plain) previews consecutive-only collapse" {
    run bash -c "set -o pipefail; bash '$FIX' --dedu --no-cleanup --range ${BASE}..HEAD --dry-run | sed 's/\x1b\[[0-9;]*m//g'"
    assert_success
    assert_output --partial "Mode:  consecutive"
    assert_output --partial "Would squash 1 commit(s) across 1 group(s)"
}

@test "dedu x2 previews the nested (non-adjacent) plan" {
    run bash -c "set -o pipefail; bash '$FIX' --dedu x2 --no-cleanup --range ${BASE}..HEAD --dry-run | sed 's/\x1b\[[0-9;]*m//g'"
    assert_success
    assert_output --partial "nest check"
    assert_output --partial "Would squash 3 commit(s) across 3 group(s)"
}

@test "dedu x2 collapses nests and preserves the working tree" {
    local before_tree before_count
    before_tree=$(git rev-parse "HEAD^{tree}")
    before_count=$(git rev-list --count "${BASE}..HEAD")
    assert_equal "$before_count" "7"

    run bash -c "printf 'y\nn\n' | bash '$FIX' --dedu x2 --no-cleanup --range ${BASE}..HEAD"
    assert_success
    assert_output --partial "Nest check: working tree identical to original"
    assert_output --partial "converged"

    # 7 in-range commits -> 4 (alpha, beta, gamma, final each kept once)
    assert_equal "$(git rev-list --count "${BASE}..HEAD")" "4"
    # Net content is unchanged (tip tree byte-identical)
    assert_equal "$(git rev-parse "HEAD^{tree}")" "$before_tree"
    # Boundary commit is still the parent of the oldest in-range commit
    assert_equal "$(git rev-parse "$(git rev-list "${BASE}..HEAD" | tail -1)^")" "$BASE"
    # Working tree is clean
    assert_equal "$(git status --porcelain | wc -l | tr -d ' ')" "0"
}

@test "dedu (plain) leaves non-adjacent duplicates intact" {
    run bash -c "printf 'y\nn\n' | bash '$FIX' --dedu --no-cleanup --range ${BASE}..HEAD"
    assert_success
    # Only the consecutive "gamma" run collapses: 7 -> 6
    assert_equal "$(git rev-list --count "${BASE}..HEAD")" "6"
    # The two non-adjacent "alpha" commits both survive
    assert_equal "$(git log --format='%s' "${BASE}..HEAD" | grep -c '^alpha$')" "2"
}

@test "dedu x2 combines chore families whose subjects differ and aggregates messages" {
    local fam_base before_tree
    fam_base=$(git rev-parse HEAD)
    _commit "chore: update 1 submodule(s) to latest" s1.txt
    _commit "chore: update git tree visualisation"   t1.txt
    _commit "chore: update 2 submodule(s) to latest" s2.txt   # same family, different subject
    _commit "chore: update git tree visualisation"   t2.txt
    _commit "feat: real work"                         w1.txt   # untouched tip
    before_tree=$(git rev-parse "HEAD^{tree}")

    run bash -c "printf 'y\nn\n' | bash '$FIX' --dedu x2 --no-cleanup --range ${fam_base}..HEAD"
    assert_success
    assert_output --partial "Nest check: working tree identical to original"

    # Both submodule-bump commits collapse to one despite differing counts; so do the tree-viz refreshes.
    assert_equal "$(git log --format='%s' "${fam_base}..HEAD" | grep -c 'submodule')" "1"
    assert_equal "$(git log --format='%s' "${fam_base}..HEAD" | grep -c 'tree visualisation')" "1"
    # Net content is unchanged.
    assert_equal "$(git rev-parse "HEAD^{tree}")" "$before_tree"

    # The combined submodule commit lists every squashed subject in its body.
    run git log --format='%B' "${fam_base}..HEAD"
    assert_output --partial "Consolidated 2 commits:"
    assert_output --partial "- chore: update 1 submodule(s) to latest"
    assert_output --partial "- chore: update 2 submodule(s) to latest"
}

@test "dedu x2 never combines CHANGELOG commits (release anchors are pinned)" {
    local cl_base
    cl_base=$(git rev-parse HEAD)
    _commit "chore: update CHANGELOG for v1.0.0" c1.txt
    _commit "feat: work"                          cw.txt
    _commit "chore: update CHANGELOG for v1.0.0" c2.txt   # identical subject, must NOT be squashed

    run bash -c "printf 'y\nn\n' | bash '$FIX' --dedu x2 --no-cleanup --range ${cl_base}..HEAD"
    assert_success
    # Both CHANGELOG commits survive even though their subjects match.
    assert_equal "$(git log --format='%s' "${cl_base}..HEAD" | grep -c 'CHANGELOG')" "2"
}

