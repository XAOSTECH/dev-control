#!/usr/bin/env bash
#
# Dev-Control Shared Library: Commit message cleaning.
#
# Idempotently removes repeated adjacent lines, repeated paragraphs, and
# repeated provenance/trailer lines while preserving the original commit
# subject and distinct body text.
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

clean_commit_message_file() {
    local message_file="$1"
    [[ -f "$message_file" ]] || return 1

    local tmp_file
    tmp_file=$(mktemp) || return 1

    awk '
        function flush_paragraph(    key) {
            if (paragraph == "") return
            sub(/^[[:space:]]+/, "", paragraph)
            sub(/[[:space:]]+$/, "", paragraph)
            if (paragraph == "") {
                paragraph=""
                previous_line=""
                return
            }
            if (seen_paragraph[paragraph]) {
                paragraph=""
                previous_line=""
                return
            }
            seen_paragraph[paragraph]=1
            if (printed > 0) print ""
            print paragraph
            printed=1
            paragraph=""
            previous_line=""
        }
        BEGIN {
            printed=0
            paragraph=""
            previous_line=""
        }
        {
            sub(/\r$/, "", $0)
            if ($0 ~ /^[[:space:]]*$/) {
                flush_paragraph()
                next
            }

            line=$0
            lower=tolower(line)

            if (lower ~ /^[[:space:]]*(pr|tracking issue|codeql alert|copilot commit|workflow run|codeql alert set):/) {
                key="provenance:" lower
                sub(/[[:space:]].*$/, "", key)
                if (seen_provenance[key]) next
                seen_provenance[key]=1
            }

            if (lower ~ /^[[:space:]]*(co-authored-by|signed-off-by):/) {
                key="trailer:" lower
                if (seen_provenance[key]) next
                seen_provenance[key]=1
            }

            if (line == previous_line && line != "") next
            if (seen_line[line]) next
            seen_line[line]=1
            previous_line=line
            if (paragraph != "") paragraph=paragraph "\n"
            paragraph=paragraph line
        }
        END {
            flush_paragraph()
        }
    ' "$message_file" >"$tmp_file"

    mv "$tmp_file" "$message_file"
}

clean_commit_message_text() {
    local message="$1"
    local tmp_file
    tmp_file=$(mktemp) || return 1
    printf '%s' "$message" >"$tmp_file"
    clean_commit_message_file "$tmp_file"
    cat "$tmp_file"
    rm -f "$tmp_file"
}

clean_current_commit_message() {
    local sign_commit=false reset_author=false
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --sign) sign_commit=true ;;
            --reset-author) reset_author=true ;;
        esac
        shift
    done

    local original_message cleaned_message
    original_message=$(mktemp) || return 1
    cleaned_message=$(mktemp) || {
        rm -f "$original_message"
        return 1
    }

    git show -s --format=%B HEAD >"$original_message"
    cp "$original_message" "$cleaned_message"
    clean_commit_message_file "$cleaned_message"
    if cmp -s "$original_message" "$cleaned_message"; then
        rm -f "$original_message" "$cleaned_message"
        return 0
    fi

    local author_name author_email author_date committer_name committer_email committer_date
    author_name=$(git show -s --format='%an' HEAD)
    author_email=$(git show -s --format='%ae' HEAD)
    author_date=$(git show -s --format='%aI' HEAD)
    committer_name=$(git show -s --format='%cn' HEAD)
    committer_email=$(git show -s --format='%ce' HEAD)
    committer_date=$(git show -s --format='%cI' HEAD)

    if [[ "$reset_author" == "true" ]]; then
        author_name=$(git config --get user.name 2>/dev/null || echo "$author_name")
        author_email=$(git config --get user.email 2>/dev/null || echo "$author_email")
    fi

    local -a commit_args=(--amend -F "$cleaned_message" --no-verify --allow-empty)
    [[ "$sign_commit" == "true" ]] && commit_args+=(-S)
    GIT_AUTHOR_NAME="$author_name" GIT_AUTHOR_EMAIL="$author_email" GIT_AUTHOR_DATE="$author_date" \
        GIT_COMMITTER_NAME="$committer_name" GIT_COMMITTER_EMAIL="$committer_email" GIT_COMMITTER_DATE="$committer_date" \
        git commit "${commit_args[@]}" >/dev/null 2>&1

    rm -f "$original_message" "$cleaned_message"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    set -euo pipefail
    case "${1:-}" in
        --clean-current)
            shift
            clean_current_commit_message "$@"
            ;;
        --clean-text-stdin)
            [[ $# -eq 1 ]] || {
                echo "Usage: message.sh --clean-text-stdin" >&2
                exit 2
            }
            message_file=$(mktemp)
            cat >"$message_file"
            clean_commit_message_file "$message_file"
            cat "$message_file"
            rm -f "$message_file"
            ;;
        --clean-file)
            [[ $# -eq 2 ]] || {
                echo "Usage: message.sh --clean-file <message-file>" >&2
                exit 2
            }
            clean_commit_message_file "$2"
            ;;
        --clean-text)
            [[ $# -eq 2 ]] || {
                echo "Usage: message.sh --clean-text <text>" >&2
                exit 2
            }
            clean_commit_message_text "$2"
            ;;
        *)
            echo "Usage: message.sh --clean-current [--sign] [--reset-author] | --clean-text-stdin | --clean-file <file> | --clean-text <text>" >&2
            exit 2
            ;;
    esac
fi
