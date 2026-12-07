#!/usr/bin/env bats
#
# Tests for nest priority ordering
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

setup() {
    source "$BATS_TEST_DIRNAME/../scripts/containerise.sh"
}

@test "priority parses folder and category selectors" {
    PRIORITY_VALUES=()
    parse_args --nest --priority=FS/dev-control,WEBDEV --dev-tools
    assert_equal "${PRIORITY_VALUES[0]}" "FS/dev-control"
    assert_equal "${PRIORITY_VALUES[1]}" "WEBDEV"
}

@test "folder priority keeps the category base before its image" {
    PRIORITY_VALUES=("dev-control")
    mapfile -t build_order < <(
        nest_priority_build_order \
            "SYS|IMG|dev-tools" \
            "WEB|BASE|web-dev" \
            "FS/dev-control|BASE|dev-tools"
    )
    assert_equal "${build_order[0]}" "FS/dev-control|BASE|dev-tools"
    assert_equal "${build_order[1]}" "SYS|IMG|dev-tools"
    assert_equal "${build_order[2]}" "WEB|BASE|web-dev"
}

@test "priority folder prefix is optional at every depth" {
    PRIORITY_VALUES=("UNRELATED/PREFIX/dev-control")
    mapfile -t build_order < <(
        nest_priority_build_order \
            "SYS|IMG|dev-tools" \
            "WEB|BASE|web-dev" \
            "ANY/DEPTH/dev-control|BASE|dev-tools"
    )
    assert_equal "${build_order[0]}" "ANY/DEPTH/dev-control|BASE|dev-tools"
    assert_equal "${build_order[1]}" "SYS|IMG|dev-tools"
    assert_equal "${build_order[2]}" "WEB|BASE|web-dev"
}

@test "category priority places matching category first with bases first" {
    PRIORITY_VALUES=("WEBDEV")
    mapfile -t build_order < <(
        nest_priority_build_order \
            "SYS|IMG|dev-tools" \
            "WEB|BASE|web-dev" \
            "FS/dev-control|BASE|dev-tools"
    )
    assert_equal "${build_order[0]}" "WEB|BASE|web-dev"
    assert_equal "${build_order[1]}" "FS/dev-control|BASE|dev-tools"
    assert_equal "${build_order[2]}" "SYS|IMG|dev-tools"
}
