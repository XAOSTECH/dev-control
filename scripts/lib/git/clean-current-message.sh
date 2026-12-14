#!/usr/bin/env bash
#
# Rebase-exec wrapper for the shared commit-message cleaner.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
source "$SCRIPT_DIR/lib/git/message.sh"

clean_current_commit_message "$@"
