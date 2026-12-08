#!/usr/bin/env bats
#
# Tests for nest exclude selector parsing and matching
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

setup() {
    source "$BATS_TEST_DIRNAME/../scripts/containerise.sh"
    EXCLUDE_DIRS=()
}

@test "exclude colon form parses comma-separated path and category" {
    parse_args --nest --exclude:FS/dev-control,web-dev
    assert_equal "${EXCLUDE_DIRS[0]}" "FS/dev-control"
    assert_equal "${EXCLUDE_DIRS[1]}" "web-dev"
}

@test "exclude equals form parses comma-separated values" {
    parse_args --nest --exclude=FS/dev-control,web-dev
    assert_equal "${EXCLUDE_DIRS[0]}" "FS/dev-control"
    assert_equal "${EXCLUDE_DIRS[1]}" "web-dev"
}

@test "exclude separate and repeated forms accumulate values" {
    parse_args --nest --exclude dev-control web-dev --exclude FS/dev-control
    assert_equal "${EXCLUDE_DIRS[0]}" "dev-control"
    assert_equal "${EXCLUDE_DIRS[1]}" "web-dev"
    assert_equal "${EXCLUDE_DIRS[2]}" "FS/dev-control"
}

@test "skip alias uses the same exclude parser" {
    parse_args --nest --skip=dev-control,web-dev
    assert_equal "${EXCLUDE_DIRS[0]}" "dev-control"
    assert_equal "${EXCLUDE_DIRS[1]}" "web-dev"
}

@test "exclude matches the last folder name in a prefixed path" {
    EXCLUDE_DIRS=("FS/dev-control")
    run nest_path_is_excluded "/srv/nest/ANY/DEPTH/dev-control" "/srv/nest" "dev-tools"
    assert_success
}

@test "exclude matches a direct folder name" {
    EXCLUDE_DIRS=("dev-control")
    run nest_path_is_excluded "/srv/nest/FS/dev-control" "/srv/nest" "dev-tools"
    assert_success
}

@test "exclude category matches base and image project types" {
    EXCLUDE_DIRS=("web-dev")
    run nest_path_is_excluded "/srv/nest/WEB" "/srv/nest" "web-dev"
    assert_success
    run nest_path_is_excluded "/srv/nest/WEB-2" "/srv/nest" "web-dev"
    assert_success
}

@test "exclude category accepts normalised category variants" {
    EXCLUDE_DIRS=("WEBDEV")
    run nest_path_is_excluded "/srv/nest/WEB" "/srv/nest" "web-dev"
    assert_success
}

@test "exclude mixed path and category list matches either selector" {
    EXCLUDE_DIRS=("FS/dev-control" "web-dev")
    run nest_path_is_excluded "/srv/nest/FS/dev-control" "/srv/nest" "dev-tools"
    assert_success
    run nest_path_is_excluded "/srv/nest/WEB" "/srv/nest" "web-dev"
    assert_success
}
