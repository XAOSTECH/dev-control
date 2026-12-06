#!/usr/bin/env bash
#
# Dev-Control Shared Library: GPG Key Management
# Functions for generating and managing GPG keys for automation
#
# Usage:
#   source "${SCRIPT_DIR}/lib/git/gpg.sh"
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

# Dual-mode bootstrap. When executed directly (rather than sourced), enable strict mode and pull in the shared colour/print libs so the module's functions can be exercised standalone. When sourced by a master, skip this block — the parent owns those globals.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    set -euo pipefail
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
    DEV_CONTROL_DIR="$(dirname "$SCRIPT_DIR")"
    export DEV_CONTROL_DIR
    # shellcheck source=../colours.sh
    source "$SCRIPT_DIR/lib/colours.sh"
    # shellcheck source=../print.sh
    source "$SCRIPT_DIR/lib/print.sh"
fi

# Ensure print functions are available
if ! declare -f print_info &>/dev/null; then
    print_info() { echo "[INFO] $*"; }
    print_success() { echo "[SUCCESS] $*"; }
    print_error() { echo "[ERROR] $*"; }
    print_warning() { echo "[WARNING] $*"; }
fi

# ============================================================================
# GPG KEY GENERATION
# ============================================================================

# Generate GPG key for the repository bot from a profile
# Usage: generate_bot_gpg_key [config_file]
# Args:
#   config_file: Path to YAML config (default: config/profiles/xaos-bot[bot]_gpg.yml)
# Returns:
#   0 on success, 1 on error
# Outputs:
#   GPG_KEY_ID environment variable set to the generated key ID
#   GPG_PASSPHRASE environment variable set to the passphrase
generate_bot_gpg_key() {
    local dev_control_dir="${DEV_CONTROL_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
    local default_profile="$dev_control_dir/config/profiles/xaos-bot[bot]_gpg.yml"
    [[ -f "$default_profile" ]] || default_profile="$dev_control_dir/config/profiles/github_actions[bot]_gpg.yml"
    local config_file="${1:-$default_profile}"

    if [[ "$config_file" != /* && -f "$dev_control_dir/$config_file" ]]; then
        config_file="$dev_control_dir/$config_file"
    fi

    if [[ ! -f "$config_file" ]]; then
        print_error "Config file not found: $config_file"
        return 1
    fi

    print_info "Reading GPG configuration from: $config_file"

    # Parse YAML config (simple approach - assumes clean YAML)
    local key_type key_length name_real name_email expire_date
    key_type=$(grep "^Key-Type:" "$config_file" | awk '{print $2}')
    key_length=$(grep "^Key-Length:" "$config_file" | awk '{print $2}')
    expire_date=$(grep "^Expire-Date:" "$config_file" | awk '{print $2}')

    # Identity comes from repoVars.env, never from a profile's legacy
    # github-actions UID or BOT_ID placeholder. A profile supplies only the
    # key algorithm and expiry settings.
    local repovars="$dev_control_dir/config/profiles/repoVars.env"
    if [[ -f "$repovars" ]]; then
        # shellcheck source=/dev/null
        source "$repovars"
    fi
    name_real="${BOT_NAME:-$(grep "^Name-Real:" "$config_file" | sed 's/^Name-Real: //')}"
    name_email="${BOT_EMAIL:-$(grep "^Name-Email:" "$config_file" | awk '{print $2}')}"
    if [[ -z "$name_real" || -z "$name_email" ]]; then
        print_error "Bot identity unresolved — set BOT_NAME and BOT_EMAIL in repoVars.env"
        return 1
    fi

    # Generate secure passphrase (in memory only, never saved to file)
    local passphrase
    passphrase=$(openssl rand -base64 32)

    # Check if GPG is available
    if ! command -v gpg &>/dev/null; then
        print_error "GPG is not installed. Install with: apt install gnupg"
        return 1
    fi

    # Check if we're in a container - GPG key generation often fails in containers
    if [[ -f /.dockerenv ]] || grep -q docker /proc/1/cgroup 2>/dev/null; then
        print_warning "Running in a container/devcontainer detected"
        print_warning "GPG key generation may fail due to agent restrictions"
        echo ""
        print_info "💡 Recommended: Run this command on your HOST machine instead:"
        echo ""
        echo "  cd $(pwd)"
        echo "  dc-gpg-setup"
        echo ""
        read -rp "Continue anyway? [y/N]: " continue_choice
        if [[ ! "$continue_choice" =~ ^[Yy]$ ]]; then
            print_info "Cancelled. Please run on host machine."
            return 0
        fi
    fi

    print_info "Generating GPG key..."
    print_info "  Type: $key_type $key_length"
    print_info "  Name: $name_real"
    print_info "  Email: $name_email"
    print_info "  Expires: $expire_date"

    # Create temporary batch file (auto-deleted after use)
    local batch_file
    batch_file=$(mktemp)

    cat >"$batch_file" <<EOF
Key-Type: $key_type
Key-Length: $key_length
Name-Real: $name_real
Name-Email: $name_email
Expire-Date: $expire_date
Passphrase: $passphrase
%commit
EOF

    # Generate key with verbose error output
    print_info "Running GPG key generation (this may take a minute)..."
    local gpg_output
    gpg_output=$(gpg --batch --gen-key "$batch_file" 2>&1)

    if [[ $? -ne 0 ]]; then
        print_error "Failed to generate GPG key"
        print_error "GPG output:"
        echo "$gpg_output"
        rm -f "$batch_file"
        return 1
    fi

    echo "$gpg_output"

    # Extract the fingerprint from revocation certificate message gpg outputs: "revocation certificate stored as '/path/to/FINGERPRINT.rev'"
    local key_id
    key_id=$(echo "$gpg_output" | grep -oP 'openpgp-revocs\.d/\K[0-9A-F]{40}(?=\.rev)')

    # Fallback: get newest key matching email (sorted by creation time)
    if [[ -z "$key_id" ]]; then
        print_warning "Could not extract fingerprint from GPG output, using fallback method"
        key_id=$(gpg --list-keys --with-colons "$name_email" 2>/dev/null | awk -F: '/^pub:/{getline; if ($1=="fpr") print $10; exit}')
    fi

    # Clean up batch file immediately (passphrase was only in memory and this temp file)
    rm -f "$batch_file"

    if [[ -z "$key_id" ]]; then
        print_error "Failed to retrieve generated key ID"
        return 1
    fi

    print_success "GPG key generated successfully"

    # Export to environment for calling script
    export GPG_KEY_ID="$key_id"
    export GPG_PASSPHRASE="$passphrase"

    return 0
}

# Export GPG private key
# Usage: export_gpg_private_key <key_id> [output_file] [passphrase]
# Args:
#   key_id: GPG key ID or email
#   output_file: Optional file to write to (default: stdout)
#   passphrase: Optional passphrase for the key
export_gpg_private_key() {
    local key_id="$1"
    local output_file="${2:-}"
    local passphrase="${3:-}"

    if [[ -z "$key_id" ]]; then
        print_error "Key ID required"
        return 1
    fi

    # Build GPG command with optional passphrase
    local gpg_cmd=(gpg --armor --export-secret-keys)
    if [[ -n "$passphrase" ]]; then
        gpg_cmd+=(--pinentry-mode loopback --passphrase "$passphrase")
    fi
    gpg_cmd+=("$key_id")

    if [[ -n "$output_file" ]]; then
        # Capture both stdout and stderr
        local export_output
        export_output=$("${gpg_cmd[@]}" 2>&1)
        local export_status=$?

        # Write to output file
        echo "$export_output" >"$output_file"

        # Verify export succeeded (file should contain PGP PRIVATE KEY BLOCK)
        if [[ $export_status -ne 0 ]] || [[ ! -s "$output_file" ]] || ! grep -q "BEGIN PGP PRIVATE KEY BLOCK" "$output_file"; then
            print_error "Failed to export private key for: $key_id"
            print_error "GPG export output:"
            echo "$export_output"
            print_error ""
            print_info "Trying to list keys in keyring:"
            gpg --list-secret-keys --keyid-format LONG "$key_id" 2>&1 || true
            print_error "Key may not exist in keyring"
            rm -f "$output_file"
            return 1
        fi

        print_info "Private key exported to: $output_file"
    else
        "${gpg_cmd[@]}"
    fi
}

# ============================================================================
# GITHUB SECRETS MANAGEMENT
# ============================================================================

# Add GPG key and passphrase to GitHub repository secrets
# Usage: add_gpg_secrets_to_repo <key_id> <passphrase> [repo]
# Args:
#   key_id: GPG key ID
#   passphrase: GPG key passphrase
#   repo: Optional repo (default: current repo from git remote)
# Requires: gh CLI authenticated
add_gpg_secrets_to_repo() {
    local key_id="$1"
    local passphrase="$2"
    local repo="${3:-}"
    local dev_control_dir="${DEV_CONTROL_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
    local repovars="$dev_control_dir/config/profiles/repoVars.env"
    if [[ -f "$repovars" ]]; then
        # shellcheck source=/dev/null
        source "$repovars"
    fi
    local private_key_secret="${GPG_PRIVATE_KEY_SECRET:-GPG_PRIVATE_KEY}"
    local passphrase_secret="${GPG_PASSPHRASE_SECRET:-GPG_PASSPHRASE}"

    if [[ -z "$key_id" || -z "$passphrase" ]]; then
        print_error "Key ID and passphrase required"
        return 1
    fi

    # Check gh CLI is available
    if ! command -v gh &>/dev/null; then
        print_error "gh CLI not found. Install from: https://cli.github.com/"
        return 1
    fi

    # Check authentication
    if ! gh auth status &>/dev/null; then
        print_error "gh CLI not authenticated. Run: gh auth login"
        return 1
    fi

    # Determine repo
    if [[ -z "$repo" ]]; then
        repo=$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null)
        if [[ -z "$repo" ]]; then
            print_error "Could not determine repository. Specify manually or run from repo directory"
            return 1
        fi
    fi

    print_info "Adding GPG secrets to repository: $repo"

    # Export private key to temp file
    local temp_key
    temp_key=$(mktemp)
    if ! export_gpg_private_key "$key_id" "$temp_key" "$passphrase"; then
        rm -f "$temp_key"
        return 1
    fi

    # Add secrets using gh CLI
    print_info "Adding $private_key_secret secret..."
    if ! gh secret set "$private_key_secret" --repo "$repo" <"$temp_key"; then
        print_error "Failed to add $private_key_secret secret"
        rm -f "$temp_key"
        return 1
    fi

    print_info "Adding $passphrase_secret secret..."
    if ! echo "$passphrase" | gh secret set "$passphrase_secret" --repo "$repo"; then
        print_error "Failed to add $passphrase_secret secret"
        rm -f "$temp_key"
        return 1
    fi

    # Cleanup
    rm -f "$temp_key"

    print_success "GPG secrets added to $repo"

    # Get actual secret sizes for verification
    local key_size passphrase_size
    key_size=$(gh secret list --repo "$repo" --json name,updatedAt | jq -r ".[] | select(.name==\"$private_key_secret\") | .updatedAt" | wc -c)
    passphrase_size=${#passphrase}

    print_info "Secrets added:"
    print_info "  - $private_key_secret (exported successfully)"
    print_info "  - $passphrase_secret ($passphrase_size chars)"

    return 0
}

# ============================================================================
# FULL AUTOMATION
# ============================================================================

# Complete workflow: Generate GPG key and add to GitHub repo
# Usage: setup_bot_gpg_for_repo [config_file] [repo]
# Args:
#   config_file: Path to GPG profile YAML (optional)
#   repo: GitHub repo (optional, auto-detected from git remote)
setup_bot_gpg_for_repo() {
    local dev_control_dir="${DEV_CONTROL_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"
    local default_profile="$dev_control_dir/config/profiles/xaos-bot[bot]_gpg.yml"
    [[ -f "$default_profile" ]] || default_profile="$dev_control_dir/config/profiles/github_actions[bot]_gpg.yml"
    local config_file="${1:-$default_profile}"
    local repo="${2:-}"

    print_info "🔐 Setting up GPG bot key for GitHub Actions"
    echo ""

    # Step 1: Generate key
    if ! generate_bot_gpg_key "$config_file"; then
        return 1
    fi

    echo ""
    print_info "Generated key ID: $GPG_KEY_ID"

    # Step 2: Confirm before adding to repo
    local repo_display="$repo"
    if [[ -z "$repo_display" ]]; then
        repo_display=$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || echo "current repo")
    fi

    echo ""
    print_warning "This will add the following secrets to $repo_display:"
    local repovars="$dev_control_dir/config/profiles/repoVars.env"
    if [[ -f "$repovars" ]]; then
        # shellcheck source=/dev/null
        source "$repovars"
    fi
    echo "  - ${GPG_PRIVATE_KEY_SECRET:-GPG_PRIVATE_KEY} (private key)"
    echo "  - ${GPG_PASSPHRASE_SECRET:-GPG_PASSPHRASE} (passphrase)"
    echo ""
    read -rp "Continue? [y/N]: " confirm

    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        print_info "Cancelled. GPG key generated but not added to repo."
        return 0
    fi

    # Step 3: Add secrets
    if ! add_gpg_secrets_to_repo "$GPG_KEY_ID" "$GPG_PASSPHRASE" "$repo"; then
        return 1
    fi

    echo ""
    print_success "✅ GPG bot setup complete!"
    echo ""
    print_info "Next steps:"
    print_info "  1. Your release workflow will now sign tags automatically"
    print_info "  2. Run a release: gh workflow run release.yml -f version=X.Y.Z"
    print_info "  3. Tags will be signed with: ${BOT_NAME:-xaos-bot} <${BOT_EMAIL:-262248812+xaos-bot@users.noreply.github.com}>"
    echo ""
    print_info "Key details:"
    print_info "  Expires: $(grep "^Expire-Date:" "$config_file" | awk '{print $2}')"
    print_info "  Location: ~/.gnupg/"
    echo ""

    return 0
}

# ============================================================================
# KEY LISTING
# ============================================================================

# List GPG keys for bot identities
# Usage: list_bot_gpg_keys
list_bot_gpg_keys() {
    print_info "GPG keys for bot identities:"
    echo ""
    gpg --list-keys --with-colons | grep -A 3 "github" || {
        print_warning "No bot keys found"
        return 1
    }
}
