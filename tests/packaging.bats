#!/usr/bin/env bats
#
# Integration tests for scripts/packaging.sh
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'

setup() {
    PROJECT_DIR=$(mktemp -d)
    PACKAGING="$BATS_TEST_DIRNAME/../scripts/packaging.sh"
    cat >"$PROJECT_DIR/.dc-package.yaml" <<'EOF'
name: checksum-fixture
version: 1.2.3
description: "Checksum fixture"
homepage: https://example.invalid/checksum-fixture
licence: GPL-3.0-or-later
maintainer: "Fixture <fixture@example.invalid>"
entry_point:
include:
  - payload.txt
dependencies:
  - bash
EOF
    printf 'release payload\n' >"$PROJECT_DIR/payload.txt"
}

teardown() {
    rm -rf "$PROJECT_DIR"
}

@test "tarball checksum sidecar is directly verifiable with sha256sum" {
    run bash -c "cd '$PROJECT_DIR' && bash '$PACKAGING' --tarball"
    assert_success

    run bash -c "cd '$PROJECT_DIR/dist' && sha256sum -c checksum-fixture-1.2.3.tar.gz.sha256"
    assert_success
    assert_output "checksum-fixture-1.2.3.tar.gz: OK"
}

@test "Homebrew formula reads only the digest from a standard sidecar" {
    run bash -c "cd '$PROJECT_DIR' && bash '$PACKAGING' --tarball --homebrew"
    assert_success

    EXPECTED_SHA=$(awk '{print $1}' "$PROJECT_DIR/dist/checksum-fixture-1.2.3.tar.gz.sha256")
    run grep "sha256 \"$EXPECTED_SHA\"" "$PROJECT_DIR/dist/homebrew/checksum-fixture.rb"
    assert_success
}
