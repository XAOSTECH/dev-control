#!/usr/bin/env bash
#
# Containerisation Setup Script
# Configures rootless podman/docker and creates optimised devcontainer for projects
#
# Features:
#   ✓ Interactive configuration with config file support
#   ✓ Generates complete .devcontainer (devcontainer.json, Dockerfile, .dockerignore)
#   ✓ Configurable timezone, locale, mirror, base image
#   ✓ GPG signing and GitHub profile configuration
#   ✓ Option to save selections as default config
#   ✓ Detects or prompts for project folder
#   ✓ Installs/verifies rootless podman on Ubuntu
#   ✓ Guides through VSCode devcontainer activation
#   ✓ Generates _example and _minimal config variants
#   ✓ Adds personal config files to .gitignore
#
# Usage:
#   ./containerise.sh [PROJECT_PATH] [OPTIONS]
#   ./containerise.sh                    # Interactive mode
#   ./containerise.sh --defaults         # Use saved defaults (one-click)
#   ./containerise.sh --config FILE      # Use specific config file
#   ./containerise.sh --help             # Show help
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience
################################################################################

set -e

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_CONTROL_DIR="$(dirname "$SCRIPT_DIR")"
export DEV_CONTROL_DIR # Export to avoid SC2034 warning

# Source shared libraries
source "$SCRIPT_DIR/lib/colours.sh"
source "$SCRIPT_DIR/lib/print.sh"
source "$SCRIPT_DIR/lib/validation.sh"
source "$SCRIPT_DIR/lib/container.sh"

# CLI options
MODE="" # "base" or "image"
CATEGORY_FLAG=""
CATEGORY_FLAGS=()  # All category flags (for --nest filter)
PRIORITY_VALUES=() # Folder names or categories to build first
BARE_MODE=false
USE_DEFAULTS=false
CONFIG_FILE=""
PROJECT_PATH=""
SHOW_HELP=false
NEST_MODE=false
NEST_REGEN=false
NO_CACHE=false
ASSUME_YES=false
PRUNE_MODE=false
PRUNE_ALL=false
PRUNE_IMAGES=false
EXCLUDE_DIRS=()
ONLY_DIRS=()

################################################################################
# Help
################################################################################

show_help() {
    cat <<'EOF'
Dev-Control Containerisation - Build base images or generate devcontainers

USAGE:
containerise.sh --base --CATEGORY     # Build a base image containerise.sh --img --CATEGORY      # Generate devcontainer using base image containerise.sh [PROJECT_PATH]        # Interactive mode (legacy)

MODES:
  --base    Build a category base image (e.g., devcontrol/game-dev:latest)
  --img     Generate devcontainer.json that uses a category base image
  --bare    Generate minimal devcontainer (no category, custom base image)
  --nest    Recursively rebuild all base and img containers in subdirectories
            Use --nest . to include the root directory itself
            Optionally filter to one or more categories: --nest --dev-tools
            Optionally prioritise folders or categories: --priority=FS/dev-control,WEBDEV
  --regen   Delete all .devcontainer dirs before nest rebuild (forces regeneration)
            Category filters apply here too: --nest --regen --dev-tools
  --no-cache  Build base images without layer cache (force full image rebuild)
  --exclude DIR [DIR..]  Exclude directories (and their children) from nest discovery,
                         container/volume removal, .devcontainer deletion and image prune.
                         Accepts absolute paths, paths relative to the nest root, folder names,
                         or category names. Comma-separated lists are supported.
                         Forms: --exclude dev-control, --exclude=FS/dev-control,web-dev,
                         --exclude:FS/dev-control,web-dev
  --only DIR [DIR..]     Rebuild only matching directories or categories.
                         Opposite of --exclude; accepts absolute paths, paths relative
                         to the nest root, folder names, or category names.
                         Forms: --only dev-control, --only=FS/dev-control,DATA,web-dev
  -y, --yes, --force     Assume "yes" to every confirmation prompt (non-interactive)

CATEGORIES:
  --game-dev        Godot, Vulkan, SDL2, GLFW, CUDA
  --art             Krita, GIMP, Inkscape, Blender
  --data-science    CUDA, FFmpeg, NVIDIA acceleration
  --streaming       FFmpeg+NVENC, NGINX-RTMP, ONNX Runtime
  --web-dev         Node.js, npm, Cloudflare Workers
  --dev-tools       GCC, build-essential, compilers

EXAMPLES:
  # Build base images
  cd ~/.dev-control/.devcontainer && containerise.sh --base --game-dev cd ~/projects/streaming && containerise.sh --base --streaming

  # Generate devcontainers
  cd ~/projects/my-game && containerise.sh --img --game-dev cd ~/projects/web-app && containerise.sh --img --web-dev

  # Rebuild all containers in a project tree
  cd ~/PRO && containerise.sh --nest

  # Rebuild only dev-tools containers (base + img) in a project tree
  cd ~/PRO && containerise.sh --nest --dev-tools cd ~/PRO && containerise.sh --nest --regen --dev-tools

  # Rebuild only selected folders or categories
  cd ~/PRO && containerise.sh --nest --only=FS/dev-control,DATA,web-dev

  # Rebuild multiple categories at once
  cd ~/PRO && containerise.sh --nest --web-dev --streaming

  # Prioritise folders or categories (folder prefixes are optional)
  cd ~/PRO && containerise.sh --nest --priority=FS/dev-control,WEBDEV

  # Rebuild current directory as root + all subdirectories
  cd ~/PRO/ART && containerise.sh --nest .

OPTIONS:
  --help, -h          Show this help message

LEGACY MODE (interactive):
  containerise.sh [PROJECT_PATH]
  containerise.sh --defaults
  containerise.sh --config FILE

ALIASES:
  dc-contain, dc-containerise, dc-devcontainer

EOF
}

################################################################################
# CLI Argument Parsing
################################################################################

nest_priority_parse_values() {
    local csv="${1:-}"
    local item
    IFS=',' read -ra priority_items <<<"$csv"
    for item in "${priority_items[@]}"; do
        item=$(printf '%s' "$item" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        [[ -n "$item" ]] || continue
        local duplicate=false
        local existing
        for existing in "${PRIORITY_VALUES[@]}"; do
            [[ "$existing" == "$item" ]] && duplicate=true && break
        done
        [[ "$duplicate" == false ]] && PRIORITY_VALUES+=("$item")
    done
}

nest_exclude_parse_values() {
    local csv="${1:-}"
    local item
    nest_selector_parse_values "$csv" EXCLUDE_DIRS
}

nest_only_parse_values() {
    local csv="${1:-}"
    nest_selector_parse_values "$csv" ONLY_DIRS
}

nest_selector_parse_values() {
    local csv="${1:-}"
    local target_name="${2:-}"
    local item
    local -a selector_items=()
    local -n target_array="$target_name"
    IFS=',' read -ra selector_items <<<"$csv"
    for item in "${selector_items[@]}"; do
        item=$(printf '%s' "$item" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        item="${item#--exclude}"
        item="${item#--skip}"
        item="${item#--only}"
        item="${item#=}"
        item="${item#:}"
        item="${item#./}"
        item="${item%/}"
        [[ -n "$item" ]] || continue

        local duplicate=false
        local existing
        for existing in "${target_array[@]}"; do
            [[ "$existing" == "$item" ]] && duplicate=true && break
        done
        [[ "$duplicate" == false ]] && target_array+=("$item")
    done
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h | --help)
                SHOW_HELP=true
                shift
                ;;
            --base)
                MODE="base"
                shift
                ;;
            --img)
                MODE="image"
                shift
                ;;
            --bare)
                BARE_MODE=true
                shift
                ;;
            --nest)
                NEST_MODE=true
                USE_DEFAULTS=true
                shift
                ;;
            --regen)
                NEST_REGEN=true
                shift
                ;;
            --prune)
                PRUNE_MODE=true
                USE_DEFAULTS=true
                shift
                ;;
            -a | --all)
                PRUNE_ALL=true
                shift
                ;;
            --images)
                PRUNE_IMAGES=true
                shift
                ;;
            --no-cache)
                NO_CACHE=true
                shift
                ;;
            -y | --yes | --force)
                ASSUME_YES=true
                shift
                ;;
            --exclude | --skip)
                shift
                while [[ $# -gt 0 && ! "$1" =~ ^- ]]; do
                    nest_exclude_parse_values "$1"
                    shift
                done
                ;;
            --exclude=* | --skip=*)
                nest_exclude_parse_values "${1#*=}"
                shift
                ;;
            --exclude:* | --skip:*)
                nest_exclude_parse_values "${1#*:}"
                shift
                ;;
            --only)
                shift
                while [[ $# -gt 0 && ! "$1" =~ ^- ]]; do
                    nest_only_parse_values "$1"
                    shift
                done
                ;;
            --only=*)
                nest_only_parse_values "${1#*=}"
                shift
                ;;
            --only:*)
                nest_only_parse_values "${1#*:}"
                shift
                ;;
            --priority=*)
                nest_priority_parse_values "${1#*=}"
                shift
                ;;
            --priority)
                if [[ -n "${2:-}" && "$2" != -* ]]; then
                    nest_priority_parse_values "$2"
                    shift 2
                else
                    print_error "--priority requires a folder or category"
                    exit 1
                fi
                ;;
            --game-dev | --art | --data-science | --streaming | --web-dev | --dev-tools)
                CATEGORY_FLAG="${1#--}"
                CATEGORY_FLAGS+=("$1") # Keep -- prefix for run_nest_mode passthrough
                shift
                ;;
            -d | --defaults)
                USE_DEFAULTS=true
                shift
                ;;
            -c | --config)
                if [[ -n "${2:-}" && "$2" != -* ]]; then
                    CONFIG_FILE="$2"
                    shift 2
                else
                    print_error "--config requires a file path"
                    exit 1
                fi
                ;;
            -*)
                print_error "Unknown option: $1"
                show_help
                exit 1
                ;;
            *)
                # Positional argument = project path
                if [[ -z "$PROJECT_PATH" ]]; then
                    PROJECT_PATH="$1"
                fi
                shift
                ;;
        esac
    done
}

resolve_cuda_repo_url() {
    local ubuntu_version
    if [[ -f /etc/os-release ]]; then
        ubuntu_version=$(source /etc/os-release >/dev/null 2>&1 && printf '%s' "${VERSION_ID//./}")
    fi

    if [[ -z "${ubuntu_version:-}" ]]; then
        ubuntu_version="2604"
    fi

    printf '%s\n' "https://developer.download.nvidia.com/compute/cuda/repos/ubuntu${ubuntu_version}/x86_64/"
}

resolve_cuda_package() {
    local package repo_url
    repo_url=$(resolve_cuda_repo_url)
    package=$(curl -fsSL "$repo_url" 2>/dev/null \
        | grep -oE 'cuda-toolkit-[0-9]+-[0-9]+' \
        | LC_ALL=C sort -V \
        | tail -n 1 || true)

    if [[ -n "$package" ]]; then
        printf '%s\n' "$package"
    else
        printf '%s\n' "cuda-toolkit-13-5"
    fi
}

################################################################################
# Interactive Configuration
################################################################################

# Interactive configuration prompts
run_interactive_config() {
    print_header "Container Configuration"

    echo -e "${DIM}Press Enter to accept default values shown in green${NC}"

    # Container/User name
    local default_name
    default_name=$(basename "$PROJECT_PATH")
    if [[ -n "$CFG_CONTAINER_NAME" ]]; then
        default_name="$CFG_CONTAINER_NAME"
    fi
    echo ""
    echo -e "${BOLD}Container/User name:${NC}"
    echo -e "  ${DIM}Used for container name, user account, and project reference${NC}"
    read -rp "Name [$default_name]: " input
    CFG_CONTAINER_NAME="${input:-$default_name}"

    # GitHub user
    echo ""
    echo -e "${BOLD}GitHub username/organisation:${NC}"
    local gh_default="${CFG_GITHUB_USER:-$(git config --get user.name 2>/dev/null || echo "")}"
    read -rp "GitHub user [$gh_default]: " input
    CFG_GITHUB_USER="${input:-$gh_default}"

    # GPG key
    echo ""
    echo -e "${BOLD}GPG signing key ID:${NC}"
    echo -e "  ${DIM}For commit signing (leave empty to disable)${NC}"
    local gpg_default="${CFG_GPG_KEY_ID:-$(git config --get user.signingkey 2>/dev/null || echo "")}"
    if [[ -n "$gpg_default" ]]; then
        read -rp "GPG key ID [$gpg_default]: " input
        CFG_GPG_KEY_ID="${input:-$gpg_default}"
    else
        read -rp "GPG key ID (optional): " CFG_GPG_KEY_ID
    fi

    # Base image category or custom
    if [[ -n "$CATEGORY_FLAG" && -n "${BASE_IMAGE_CATEGORIES[$CATEGORY_FLAG]:-}" ]]; then
        # CLI category flags (--img/--base --dev-tools etc.) take precedence over prompts
        CFG_USE_BASE_CATEGORY="true"
        CFG_BASE_CATEGORY="$CATEGORY_FLAG"
        CFG_BASE_IMAGE="${BASE_IMAGE_CATEGORIES[$CATEGORY_FLAG]}"
        print_info "Using category from flag: $CATEGORY_FLAG (${CFG_BASE_IMAGE})"
    else
        echo ""
        echo -e "${BOLD}Base Image Selection:${NC}"
        echo -e "  ${DIM}Choose a dev-control category (pre-built) or custom image${NC}"
        echo ""
        echo -e "  ${CYAN}Dev-Control Categories:${NC}"
        for category in "${!BASE_IMAGE_CATEGORIES[@]}"; do
            local image="${BASE_IMAGE_CATEGORIES[$category]}"
            local desc="${CATEGORY_FEATURES[$category]}"
            echo -e "    ${GREEN}$category${NC} → ${YELLOW}$image${NC}"
            echo -e "      ${DIM}$desc${NC}"
        done
        echo ""

        if confirm "Use a dev-control category image?"; then
            CFG_USE_BASE_CATEGORY="true"
            local categories=("${!BASE_IMAGE_CATEGORIES[@]}")
            echo ""
            echo -e "${BOLD}Select category:${NC}"
            select category in "${categories[@]}" "Custom image..."; do
                if [[ -n "$category" && "$category" != "Custom image..." ]]; then
                    CFG_BASE_CATEGORY="$category"
                    CFG_BASE_IMAGE="${BASE_IMAGE_CATEGORIES[$category]}"
                    print_success "Selected: $category (${BASE_IMAGE_CATEGORIES[$category]})"
                    break
                elif [[ "$category" == "Custom image..." ]]; then
                    CFG_USE_BASE_CATEGORY="false"
                    CFG_BASE_IMAGE=$(select_from_list "Select custom base Docker image:" "$CFG_BASE_IMAGE" "${BASE_IMAGES[@]}")

                    # Check if the custom image matches a known category
                    for cat in "${!BASE_IMAGE_CATEGORIES[@]}"; do
                        if [[ "$CFG_BASE_IMAGE" == *"${BASE_IMAGE_CATEGORIES[$cat]}"* ]]; then
                            CFG_USE_BASE_CATEGORY="true"
                            CFG_BASE_CATEGORY="$cat"
                            print_info "Inferred category '$cat' from image name"
                            break
                        fi
                    done
                    break
                fi
            done
        else
            CFG_USE_BASE_CATEGORY="false"
            CFG_BASE_IMAGE=$(select_from_list "Select base Docker image:" "$CFG_BASE_IMAGE" "${BASE_IMAGES[@]}")

            # Check if the custom image matches a known category
            for cat in "${!BASE_IMAGE_CATEGORIES[@]}"; do
                if [[ "$CFG_BASE_IMAGE" == *"${BASE_IMAGE_CATEGORIES[$cat]}"* ]]; then
                    CFG_USE_BASE_CATEGORY="true"
                    CFG_BASE_CATEGORY="$cat"
                    print_info "Inferred category '$cat' from image name"
                    break
                fi
            done
        fi
    fi

    # Timezone
    CFG_TIMEZONE=$(select_from_list "Select timezone:" "$CFG_TIMEZONE" "${TIMEZONES[@]}")

    # Locale
    CFG_LOCALE=$(select_from_list "Select locale:" "$CFG_LOCALE" "${LOCALES[@]}")

    # Mirror
    CFG_UBUNTU_MIRROR=$(select_mirror "$CFG_UBUNTU_MIRROR")

    # Streaming/CUDA features
    # SKIPPED: Pre-built images (--img, --base, or category selected) already contain these
    if [[ "$MODE" != "image" && "$MODE" != "base" && "$CFG_USE_BASE_CATEGORY" != "true" ]]; then
        echo ""
        print_separator
        echo -e "${BOLD}Streaming & CUDA Features:${NC}"
        echo -e "  ${DIM}Enable these for video streaming, transcoding, and GPU-accelerated workflows${NC}"
        echo ""

        if confirm "Install the latest stable CUDA Toolkit? (for GPU-accelerated compute)"; then
            CFG_INSTALL_CUDA="true"
            CFG_ENABLE_NVIDIA_DEVICES="true"
        fi

        if confirm "Install FFmpeg from source with NVENC/NVDEC? (requires CUDA)"; then
            CFG_INSTALL_FFMPEG="true"
            if [[ "$CFG_INSTALL_CUDA" != "true" ]]; then
                print_warning "Enabling CUDA automatically (required for FFmpeg NVENC/NVDEC)"
                CFG_INSTALL_CUDA="true"
                CFG_ENABLE_NVIDIA_DEVICES="true"
            fi
        fi

        if confirm "Install NGINX with RTMP module? (for streaming server)"; then
            CFG_INSTALL_NGINX_RTMP="true"
        fi

        if confirm "Install streaming utilities? (mediainfo, sox, v4l-utils, imagemagick)"; then
            CFG_INSTALL_STREAMING_UTILS="true"
        fi

        if confirm "Mount Cloudflare Wrangler config? (for Workers development)"; then
            CFG_MOUNT_WRANGLER="true"
        fi
    fi

    # Show summary
    echo ""
    print_separator
    echo -e "${BOLD}Configuration Summary:${NC}"
    print_kv "Container name" "$CFG_CONTAINER_NAME"
    print_kv "GitHub user" "$CFG_GITHUB_USER"
    print_kv "GPG key" "${CFG_GPG_KEY_ID:-none}"
    print_kv "Base image" "$CFG_BASE_IMAGE"
    print_kv "Timezone" "$CFG_TIMEZONE"
    print_kv "Locale" "$CFG_LOCALE"
    print_kv "Ubuntu mirror" "$CFG_UBUNTU_MIRROR"

    # Only show these if they were prompted (not using pre-built images or categories)
    if [[ "$MODE" != "image" && "$MODE" != "base" && "$CFG_USE_BASE_CATEGORY" != "true" ]]; then
        print_kv "CUDA (latest stable)" "${CFG_INSTALL_CUDA:-false}"
        print_kv "FFmpeg (NVENC)" "${CFG_INSTALL_FFMPEG:-false}"
        print_kv "NGINX-RTMP" "${CFG_INSTALL_NGINX_RTMP:-false}"
        print_kv "Streaming utils" "${CFG_INSTALL_STREAMING_UTILS:-false}"
        print_kv "NVIDIA devices" "${CFG_ENABLE_NVIDIA_DEVICES:-false}"
        print_kv "Wrangler mount" "${CFG_MOUNT_WRANGLER:-false}"
    fi
    print_separator

    # Offer to save as defaults
    echo ""
    if confirm "Save these settings as global defaults?"; then
        save_container_config "$DC_CONTAINER_CONFIG"
    fi
}

################################################################################
# File Generation
################################################################################

# Generate .dockerignore
generate_dockerignore() {
    local devcontainer_dir="$1"
    local dockerignore_file="$devcontainer_dir/.dockerignore"

    cat >"$dockerignore_file" <<'DOCKERIGNORE_EOF'
# Git
.git/
.gitignore

# VS Code
.vscode/
*.code-workspace

# IDE/Editor
.idea/
*.swp
*.swo
*~

# Build artifacts
builds/
export/
dist/
build/
node_modules/
__pycache__/
*.pyc
*.pyo
.cache/
.npm/
.yarn/

# OS generated files
.DS_Store
Thumbs.db

# Environment/secrets
.env
.env.local
.env.*.local

# Temporary files
*.tmp
*.log
logs/

# Test coverage
coverage/
.coverage
htmlcov/

# Project-specific
.tmp/
.bak/
DOCKERIGNORE_EOF

    print_success "Created: $dockerignore_file"
}

# Generate Dockerfile
generate_dockerfile() {
    local devcontainer_dir="$1"
    local dockerfile_path="$devcontainer_dir/Dockerfile"

    # Determine if we need to customise a base ubuntu image
    local is_ubuntu_base=false
    if [[ "$CFG_BASE_IMAGE" == ubuntu:* ]]; then
        is_ubuntu_base=true
    fi

    cat >"$dockerfile_path" <<DOCKERFILE_EOF
FROM ${CFG_BASE_IMAGE}

ENV DEBIAN_FRONTEND=noninteractive
DOCKERFILE_EOF

    # For Ubuntu base images, add full customisation
    if [[ "$is_ubuntu_base" == true ]]; then
        cat >>"$dockerfile_path" <<DOCKERFILE_EOF

# Install tool development tools and dependencies
RUN apt-get update && apt-get upgrade -y && apt-get install -y \\
    git \\
    build-essential \\
    sudo \\
    locales \\
    lsb-release \\
    curl \\
    ca-certificates \\
    gnupg \\
    libsecret-tools \\
    nano \\
    && sed -i 's|http://archive.ubuntu.com/ubuntu|${CFG_UBUNTU_MIRROR}|g' /etc/apt/sources.list.d/ubuntu.sources 2>/dev/null || \\
       sed -i 's|http://archive.ubuntu.com/ubuntu|${CFG_UBUNTU_MIRROR}|g' /etc/apt/sources.list 2>/dev/null || true \\
    && sed -i '/${CFG_LOCALE%.*}/s/^# //g' /etc/locale.gen \\
    && locale-gen ${CFG_LOCALE} \\
    && update-locale LANG=${CFG_LOCALE} LC_ALL=${CFG_LOCALE} \\
    && rm -rf /var/lib/apt/lists/*

# Set locale and timezone
ENV LANG=${CFG_LOCALE} \\
    LC_ALL=${CFG_LOCALE} \\
    TZ=${CFG_TIMEZONE} \\
    EDITOR=nano

# Configure timezone
RUN ln -snf /usr/share/zoneinfo/\${TZ} /etc/localtime && echo \${TZ} > /etc/timezone
DOCKERFILE_EOF

        # Add GitHub CLI installation if enabled
        if [[ "$CFG_INSTALL_GH_CLI" == "true" ]]; then
            cat >>"$dockerfile_path" <<'DOCKERFILE_EOF'

# Install GitHub CLI
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" > /etc/apt/sources.list.d/github-cli.list \
    && apt-get update && apt-get install -y gh \
    && rm -rf /var/lib/apt/lists/*
DOCKERFILE_EOF
        fi

        # Suppress "Emulate Docker CLI using podman" advisory
        cat >>"$dockerfile_path" <<'DOCKERFILE_EOF'

# Suppress "Emulate Docker CLI using podman" advisory message
RUN mkdir -p /etc/containers && touch /etc/containers/nodocker
DOCKERFILE_EOF
        if [[ "$CFG_INSTALL_CUDA" == "true" ]]; then
            cat >>"$dockerfile_path" <<'DOCKERFILE_EOF'

# Install the latest stable CUDA Toolkit available from the NVIDIA Ubuntu repo
RUN bash -lc 'set -e; if [ -f /etc/os-release ]; then . /etc/os-release; fi; VERSION_ID="${VERSION_ID:-26.04}"; CUDA_REPO_URL="https://developer.download.nvidia.com/compute/cuda/repos/ubuntu${VERSION_ID//.}/x86_64/"; CUDA_PACKAGE="$(curl -fsSL "$CUDA_REPO_URL" 2>/dev/null | grep -oE "cuda-toolkit-[0-9]+-[0-9]+" | LC_ALL=C sort -V | tail -n 1 || echo "cuda-toolkit-13-5")"; [ -n "$CUDA_PACKAGE" ]; CUDA_NVCC_PACKAGE="${CUDA_PACKAGE/cuda-toolkit-/cuda-nvcc-}"; CUDA_LIBRARIES_PACKAGE="${CUDA_PACKAGE/cuda-toolkit-/cuda-libraries-dev-}"; CUDA_CUDART_PACKAGE="${CUDA_PACKAGE/cuda-toolkit-/cuda-cudart-dev-}"; curl -fsSL --retry 5 --retry-delay 10 "${CUDA_REPO_URL}cuda-keyring_1.1-1_all.deb" -o /tmp/cuda-keyring.deb; dpkg -i /tmp/cuda-keyring.deb; rm -f /tmp/cuda-keyring.deb; apt-get update; apt-get install -y --no-install-recommends "$CUDA_PACKAGE" "$CUDA_NVCC_PACKAGE" "$CUDA_LIBRARIES_PACKAGE" "$CUDA_CUDART_PACKAGE"; rm -rf /var/lib/apt/lists/*'

ENV PATH=/usr/local/cuda/bin:$PATH \
    LD_LIBRARY_PATH=/usr/local/cuda/lib64:$LD_LIBRARY_PATH \
    CUDA_HOME=/usr/local/cuda
DOCKERFILE_EOF
        fi

        # Add FFmpeg from source with NVENC/NVDEC if enabled
        if [[ "$CFG_INSTALL_FFMPEG" == "true" ]]; then
            cat >>"$dockerfile_path" <<'DOCKERFILE_EOF'

# Install FFmpeg build dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    autoconf automake cmake git-core libass-dev libfreetype6-dev \
    libgnutls28-dev libmp3lame-dev libtool libvorbis-dev meson ninja-build \
    pkg-config texinfo wget yasm zlib1g-dev nasm libx264-dev libx265-dev \
    libnuma-dev libvpx-dev libfdk-aac-dev libopus-dev libdav1d-dev \
    libaom-dev libwebp-dev libzmq3-dev librist-dev \
    && rm -rf /var/lib/apt/lists/*

# Build SRT from source (not in Ubuntu 24.04 repos)
RUN SRT_VERSION=$(curl -s https://api.github.com/repos/Haivision/srt/releases/latest | jq -r '.tag_name') \
    && cd /tmp && git clone --depth 1 --branch ${SRT_VERSION} https://github.com/Haivision/srt.git \
    && cd srt && mkdir build && cd build \
    && cmake .. -DCMAKE_INSTALL_PREFIX=/usr/local -DENABLE_SHARED=ON -DENABLE_STATIC=OFF \
    && make -j$(nproc) && make install && ldconfig \
    && cd / && rm -rf /tmp/srt

# Install nv-codec-headers for NVENC/NVDEC
RUN cd /tmp && git clone --depth 1 https://github.com/FFmpeg/nv-codec-headers.git \
    && cd nv-codec-headers && make install PREFIX=/usr/local \
    && cd / && rm -rf /tmp/nv-codec-headers

# Build FFmpeg from master with hardware acceleration
RUN cd /tmp && git clone --depth 1 https://github.com/FFmpeg/FFmpeg.git ffmpeg \
    && cd ffmpeg && ./configure \
        --prefix=/usr/local \
        --enable-gpl --enable-nonfree \
        --enable-libx264 --enable-libx265 --enable-libvpx \
        --enable-libfdk-aac --enable-libmp3lame --enable-libopus --enable-libvorbis \
        --enable-libass --enable-libfreetype --enable-libwebp \
        --enable-libaom --enable-libdav1d \
        --enable-libsrt --enable-librist --enable-libzmq \
        --enable-cuda-nvcc --enable-cuvid --enable-nvenc --enable-nvdec \
        --enable-ffnvcodec \
        --extra-cflags="-I/usr/local/cuda/include" \
        --extra-ldflags="-L/usr/local/cuda/lib64" \
    && make -j$(nproc) && make install && ldconfig \
    && cd / && rm -rf /tmp/ffmpeg
DOCKERFILE_EOF
        fi

        # Add NGINX with RTMP if enabled
        if [[ "$CFG_INSTALL_NGINX_RTMP" == "true" ]]; then
            cat >>"$dockerfile_path" <<'DOCKERFILE_EOF'

# Build NGINX with RTMP module (latest mainline with GPG verification)
RUN apt-get update && apt-get install -y --no-install-recommends \
    libpcre3-dev libssl-dev libgeoip-dev \
    && rm -rf /var/lib/apt/lists/* \
    && cd /tmp \
    && NGINX_VERSION=$(curl -s https://nginx.org/en/download.html | grep -oP '(?<=nginx-)[0-9]+\.[0-9]+\.[0-9]+(?=\.tar\.gz)' | sort -V | tail -1) \
    && curl -fsSL --retry 5 --retry-delay 10 -o nginx.tar.gz https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz \
    && curl -fsSL --retry 5 --retry-delay 10 -o nginx.tar.gz.asc https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz.asc \
    && gpg --batch --keyserver hkps://keyserver.ubuntu.com --recv-keys \
        B0F4253373F8F6F510D42178520A9993A1C052F8 \
        43387825DDB1BB97EC36BA5D007C8D7C15D87369 \
        D6786CE303D9A9022998DC6CC8464D549AF75C0A \
        13C82A63B603576156E30A4EA0EA981B66B0D967 \
        573BFD6B3D8FBC641079A6ABABF5BD827BD9BF62 \
    && gpg --batch --verify nginx.tar.gz.asc nginx.tar.gz \
    && tar -xzf nginx.tar.gz \
    && git clone --depth 1 https://github.com/arut/nginx-rtmp-module.git \
    && cd nginx-${NGINX_VERSION} \
    && ./configure --prefix=/usr/local/nginx \
        --with-http_ssl_module --with-http_v2_module --with-http_realip_module \
        --with-http_geoip_module --with-stream --with-stream_ssl_module \
        --add-module=../nginx-rtmp-module \
    && make -j$(nproc) && make install \
    && ln -s /usr/local/nginx/sbin/nginx /usr/local/bin/nginx \
    && cd / && rm -rf /tmp/nginx* /tmp/nginx-rtmp-module
DOCKERFILE_EOF
        fi

        # Add streaming utilities if enabled
        if [[ "$CFG_INSTALL_STREAMING_UTILS" == "true" ]]; then
            cat >>"$dockerfile_path" <<'DOCKERFILE_EOF'

# Install streaming utilities
RUN apt-get update && apt-get install -y --no-install-recommends \
    mediainfo \
    sox libsox-fmt-all \
    v4l-utils \
    imagemagick \
    && rm -rf /var/lib/apt/lists/*
DOCKERFILE_EOF
        fi

        cat >>"$dockerfile_path" <<DOCKERFILE_EOF

# Create user ${CFG_CONTAINER_NAME} with sudo privileges
RUN if id ubuntu &>/dev/null; then \\
        # Rename ubuntu user and ensure home exists
        groupmod -n ${CFG_CONTAINER_NAME} ubuntu && \\
        usermod -u 1000 -l ${CFG_CONTAINER_NAME} -d /home/${CFG_CONTAINER_NAME} ubuntu && \\
        if [ ! -d /home/${CFG_CONTAINER_NAME} ]; then mkdir -p /home/${CFG_CONTAINER_NAME}; fi && \\
        if [ -d /home/ubuntu ] && [ ! -d /home/${CFG_CONTAINER_NAME} ]; then \\
            mv /home/ubuntu /home/${CFG_CONTAINER_NAME}; \\
        fi; \\
    else \\
        useradd -m -s /bin/bash -u 1000 ${CFG_CONTAINER_NAME}; \\
    fi && \\
    usermod -aG sudo ${CFG_CONTAINER_NAME} && \\
    echo "${CFG_CONTAINER_NAME} ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers && \\
    mkdir -p /home/${CFG_CONTAINER_NAME}/.config /home/${CFG_CONTAINER_NAME}/.cache /home/${CFG_CONTAINER_NAME}/.local/share /home/${CFG_CONTAINER_NAME}/.vscode-server /home/${CFG_CONTAINER_NAME}/.bash_backups && \\
    chown -R ${CFG_CONTAINER_NAME}:${CFG_CONTAINER_NAME} /home/${CFG_CONTAINER_NAME} && \\
    chmod 775 /home/${CFG_CONTAINER_NAME}/.vscode-server && \\
    chmod 700 /home/${CFG_CONTAINER_NAME}/.bash_backups && \\
    rm -rf /root/.gnupg /home/${CFG_CONTAINER_NAME}/.gnupg.old

USER ${CFG_CONTAINER_NAME}
WORKDIR /home/${CFG_CONTAINER_NAME}
DOCKERFILE_EOF

        # AGNT scripts are mounted from the host at /opt/agnt; create the target directory in custom images.
        cat >>"$dockerfile_path" <<DOCKERFILE_EOF

USER root
RUN mkdir -p /opt/agnt

USER ${CFG_CONTAINER_NAME}
WORKDIR /home/${CFG_CONTAINER_NAME}
DOCKERFILE_EOF

        # Add hush login if enabled
        if [[ "$CFG_HUSH_LOGIN" == "true" ]]; then
            cat >>"$dockerfile_path" <<DOCKERFILE_EOF

RUN touch ~/.hushlogin
DOCKERFILE_EOF
        fi

        # Install nvm and Node.js (required for npx-dependent MCP servers)
        cat >>"$dockerfile_path" <<DOCKERFILE_EOF

# Install nvm and Node.js (required for npx-dependent MCP servers like firecrawl)
# System-wide installation (consistent with common.Dockerfile base images)
ENV NVM_DIR=/opt/nvm
RUN mkdir -p "$NVM_DIR" && \\
    curl -s -o- https://raw.githubusercontent.com/nvm-sh/nvm/\$(curl -s https://api.github.com/repos/nvm-sh/nvm/releases/latest | grep -o '"tag_name": "[^"]*' | cut -d'"' -f4)/install.sh | bash && \\
    bash -c 'source /opt/nvm/nvm.sh && nvm install --lts && nvm alias default lts/* && nvm use default && node_path="$(nvm which default)" && node_dir="$(dirname "$node_path")" && node_prefix="$(dirname "$node_dir")" && ln -sfn "$node_prefix" /opt/nvm/versions/node/default && nvm cache clear' && \\
    chmod -R a+rx $NVM_DIR

# Dynamically set PATH to latest installed Node version (supports nvm updates without rebuilds)
RUN echo 'export NVM_DIR=/opt/nvm && [ -s "\$NVM_DIR/nvm.sh" ] && source "\$NVM_DIR/nvm.sh" && export PATH=\$(ls -d \$NVM_DIR/versions/node/*/bin 2>/dev/null | head -1):\$PATH' >> /etc/profile.d/load-nvm.sh && \\
    chmod +x /etc/profile.d/load-nvm.sh

ENV PATH=/opt/nvm/versions/node/default/bin:${PATH}
DOCKERFILE_EOF

        # Add git configuration (always include safe.directory and defaultBranch, user/email/gpg if provided)
        local git_config_cmd=$(generate_git_config_dockerfile "$CFG_GITHUB_USER" "$CFG_GITHUB_USER_EMAIL" "$CFG_GPG_KEY_ID")

        cat >>"$dockerfile_path" <<DOCKERFILE_EOF

# Bake git config into image
RUN $git_config_cmd
DOCKERFILE_EOF

        cat >>"$dockerfile_path" <<DOCKERFILE_EOF

WORKDIR /workspaces
DOCKERFILE_EOF

    else
        # For devcontainer images, minimal customisation
        cat >>"$dockerfile_path" <<DOCKERFILE_EOF

# Set timezone
ENV TZ=${CFG_TIMEZONE}
RUN ln -snf /usr/share/zoneinfo/\${TZ} /etc/localtime && echo \${TZ} > /etc/timezone 2>/dev/null || true
DOCKERFILE_EOF

        local git_config_cmd
        git_config_cmd=$(generate_git_config_dockerfile "$CFG_GITHUB_USER" "$CFG_GITHUB_USER_EMAIL" "$CFG_GPG_KEY_ID")
        cat >>"$dockerfile_path" <<DOCKERFILE_EOF

# Bake git config into image
RUN $git_config_cmd
DOCKERFILE_EOF
    fi

    print_success "Created: $dockerfile_path"
}

# Generate devcontainer.json
generate_devcontainer_json() {
    local devcontainer_dir="$1"
    local use_image="${2:-}"                     # Optional: image tag to use instead of building
    local category="${3:-}"                      # Optional: category for header comments
    local skip_category_extensions="${4:-false}" # Optional: do not inject category extensions
    local include_agnt_mount="${5:-true}"        # Optional: omit personal host mounts in tracked variants
    local devcontainer_file="$devcontainer_dir/devcontainer.json"
    local project_name
    project_name=$(basename "${PROJECT_PATH:-$(pwd)}")

    # Determine remote user FIRST (needed for mount paths)
    local remote_user
    if [[ -n "$use_image" || -n "$category" ]]; then
        # --img and --base modes: use category name (matches user in base image)
        remote_user="${category,,}" # Force lowercase
    elif [[ "$CFG_BASE_IMAGE" == mcr.microsoft.com/* ]]; then
        remote_user="vscode"
    else
        # General mode: use folder name
        remote_user="$CFG_CONTAINER_NAME"
    fi

    # Build mounts array
    local mounts=""
    local uid
    uid=$(id -u)

    if [[ "$CFG_MOUNT_GPG" == "true" ]]; then
        if [[ -n "$mounts" ]]; then mounts+=","; fi
        # VS Code no longer auto-forwards the host gpg-agent socket; bind-mount it so GPG 2.1+ finds it at the XDG_RUNTIME_DIR path.
        mounts+="\"source=/run/user/${uid}/gnupg/S.gpg-agent,target=/run/user/${uid}/gnupg/S.gpg-agent,type=bind\""
    fi

    if [[ "$CFG_MOUNT_DOCKER_SOCKET" == "true" ]]; then
        if [[ -n "$mounts" ]]; then mounts+=","; fi
        mounts+="\"source=/run/user/${uid}/podman/podman.sock,target=/var/run/docker.sock,type=bind\""
    fi

    if [[ "$CFG_MOUNT_GH_CONFIG" == "true" ]]; then
        if [[ -n "$mounts" ]]; then mounts+=","; fi
        mounts+="\"source=\${localEnv:HOME}/.config/gh,target=/home/${remote_user}/.config/gh,type=bind,consistency=cached\""
    fi

    if [[ "$CFG_MOUNT_WRANGLER" == "true" ]]; then
        if [[ -n "$mounts" ]]; then mounts+=","; fi
        mounts+="\"source=\${localEnv:HOME}/.config/.wrangler,target=/home/${remote_user}/.config/.wrangler,type=bind,consistency=cached\""
    fi

    # Mount only the AGNT launcher scripts; the host-owned model and llama-server stay host-side.
    local agnt_dir
    agnt_dir=$(resolve_agnt_dir)
    if [[ "$include_agnt_mount" == "true" && -f "$agnt_dir/agent.sh" && -f "$agnt_dir/mcp_server.sh" ]]; then
        local agnt_agent_json agnt_server_json
        agnt_agent_json=$(json_escape_string "$agnt_dir/agent.sh")
        agnt_server_json=$(json_escape_string "$agnt_dir/mcp_server.sh")
        if [[ -n "$mounts" ]]; then mounts+=","; fi
        mounts+="\"source=${agnt_agent_json},target=/opt/agnt/agent.sh,type=bind,readonly,consistency=cached\","
        mounts+="\"source=${agnt_server_json},target=/opt/agnt/mcp_server.sh,type=bind,readonly,consistency=cached\""
    fi

    # Add Wayland/X11 mounts for NVIDIA categories
    if [[ "$CFG_ENABLE_NVIDIA_DEVICES" == "true" ]]; then
        if [[ -n "$mounts" ]]; then mounts+=","; fi
        mounts+="\"source=\${localEnv:XDG_RUNTIME_DIR}/\${localEnv:WAYLAND_DISPLAY},target=/tmp/wayland-0,type=bind,readonly\","
        mounts+="\"source=/run/user/${uid}/wayland-0.lock,target=/tmp/wayland-0.lock,type=bind\","
        mounts+="\"source=/tmp/.X11-unix,target=/tmp/.X11-unix,type=bind\","
        mounts+="\"source=/usr/lib/x86_64-linux-gnu/libcuda.so.1,target=/usr/lib/x86_64-linux-gnu/libcuda.so.1,type=bind,readonly\","
        mounts+="\"source=/usr/lib/x86_64-linux-gnu/libnvcuvid.so.1,target=/usr/lib/x86_64-linux-gnu/libnvcuvid.so.1,type=bind,readonly\""
    fi

    # Streaming category: Add NVENC encoding library mount
    if [[ "$category" == "streaming" ]]; then
        if [[ -n "$mounts" ]]; then mounts+=","; fi
        mounts+="\"source=/usr/lib/x86_64-linux-gnu/libnvidia-encode.so.1,target=/usr/lib/x86_64-linux-gnu/libnvidia-encode.so.1,type=bind,readonly\","
        # Bind host /dev so late-attached capture devices appear under /host-dev/* without a hard --device path that fails when unplugged.
        mounts+="\"source=/dev,target=/host-dev,type=bind,readonly\""
    fi

    # User-writable dirs as named volumes with U=true (chowns to container user on mount). Avoids fuse-overlayfs perm/ownership loss on NTFS graphRoot.
    # Per-project (${remote_user}-${proj_slug}-*): .vscode-server, .devcontainer, .cache — must not be shared across projects on the same base image, or restored terminal sessions point at a stale cwd and the postCreate marker leaks across containers.
    # Shared per-category (${remote_user}-*): .gnupg, .ssh — identity material is intentionally reused.
    local proj_slug
    proj_slug=$(basename "${PROJECT_PATH:-$(pwd)}" | tr '[:upper:]' '[:lower:]' | tr -c 'a-z0-9._-' '-')
    if [[ -n "$mounts" ]]; then mounts+=","; fi
    mounts+="\"source=${remote_user}-${proj_slug}-vscode-server,target=/home/${remote_user}/.vscode-server,type=volume,U=true\""
    if [[ "$CFG_MOUNT_GPG" == "true" ]]; then
        # Bind-mount host ~/.gnupg for keyring access; the agent socket is forwarded separately above.
        mounts+=",\"source=\${localEnv:HOME}/.gnupg,target=/home/${remote_user}/.gnupg,type=bind,consistency=cached\""
    else
        mounts+=",\"source=${remote_user}-gnupg,target=/home/${remote_user}/.gnupg,type=volume,U=true\""
    fi
    mounts+=",\"source=${remote_user}-ssh,target=/home/${remote_user}/.ssh,type=volume,U=true\""
    mounts+=",\"source=${remote_user}-${proj_slug}-cache,target=/home/${remote_user}/.cache,type=volume,U=true\""
    # Use disk-backed volumes for temporary files. The previous 512 MiB tmpfs
    # was host-memory backed and exhausted before the container's real storage.
    mounts+=",\"source=${remote_user}-${proj_slug}-tmp,target=/tmp,type=volume,U=true\""
    mounts+=",\"source=${remote_user}-${proj_slug}-var-tmp,target=/var/tmp,type=volume,U=true\""
    mounts+=",\"source=${remote_user}-${proj_slug}-devcontainer,target=/home/${remote_user}/.devcontainer,type=volume,U=true\""

    # Build NVIDIA device mounts if enabled.
    # --userns=keep-id is intentionally omitted: VS Code Dev Containers auto-adds it for Podman when container UID matches host UID, so including it in runArgs duplicates the flag, breaks user namespace mapping, and produces EACCES on .gnupg / .ssh / .cache at runtime.
    # /tmp and /var/tmp are disk-backed named volumes above. PostCreate fixes
    # their sticky permissions because fuse-overlayfs can strip them.
    local run_args=""
    if [[ "$CFG_ENABLE_NVIDIA_DEVICES" == "true" ]]; then
        run_args="\"--shm-size=1g\",\"--device=/dev/dri\",\"--device=/dev/nvidia0\",\"--device=/dev/nvidiactl\",\"--device=/dev/nvidia-modeset\",\"--device=/dev/nvidia-uvm\",\"--device=/dev/nvidia-uvm-tools\""
    fi

    # Streaming category: always enable NVIDIA devices and DRI/KMS access. Do not hard-require a specific USB video node at start time.
    if [[ "$category" == "streaming" ]]; then
        run_args="\"--shm-size=1g\",\"--device=/dev/dri\",\"--device=/dev/nvidia0\",\"--device=/dev/nvidiactl\",\"--device=/dev/nvidia-modeset\",\"--device=/dev/nvidia-uvm\",\"--device=/dev/nvidia-uvm-tools\",\"--group-add=video\",\"--group-add=render\",\"--security-opt=label=disable\""
    fi

    # Build extensions array (default + category-specific).
    # Built-in extensions must not be listed here, because VS Code may treat
    # them as install targets and attempt unsupported downgrades.
    local extensions=""
    local skip_builtin_extensions=false
    IFS=',' read -ra ext_array <<<"$CFG_VSCODE_EXTENSIONS"
    for ext in "${ext_array[@]}"; do
        ext=$(printf '%s' "$ext" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        [[ -z "$ext" ]] && continue
        local ext_key
        ext_key=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')
        if [[ "$ext_key" == "github.copilot-chat" ]]; then
            skip_builtin_extensions=true
            continue
        fi
        if [[ -n "$extensions" ]]; then extensions+=","; fi
        extensions+="\"${ext}\""
    done

    if [[ "$skip_builtin_extensions" == true ]]; then
        print_info "Skipping built-in VS Code extension github.copilot-chat to prevent downgrade attempts"
    fi

    # Add category-specific extensions if available
    if [[ "$skip_category_extensions" != "true" && -n "$category" && -n "${CATEGORY_EXTENSIONS[$category]:-}" ]]; then
        for ext in ${CATEGORY_EXTENSIONS[$category]}; do
            if [[ -n "$extensions" ]]; then extensions+=","; fi
            extensions+="\"${ext}\""
        done
    fi

    # Build container environment vars
    # GPG_TTY cannot be set here (tty unknown at JSON generation time); it is set at shell startup via postCreateCommand or terminal init.
    local container_env="\"GPG_KEY_ID\": \"${CFG_GPG_KEY_ID}\",
    \"GITHUB_USER\": \"${CFG_GITHUB_USER}\",
    \"DOCKER_HOST\": \"unix:///var/run/docker.sock\",
    \"DISPLAY\": \"\${localEnv:DISPLAY}\",
    \"TZ\": \"${CFG_TIMEZONE}\",
    \"LLAMA_API_URL\": \"http://host.containers.internal:9931/v1/chat/completions\""

    if [[ "$CFG_ENABLE_NVIDIA_DEVICES" == "true" || "$category" == "streaming" ]]; then
        container_env+=",
    \"NVIDIA_VISIBLE_DEVICES\": \"all\",
    \"NVIDIA_DRIVER_CAPABILITIES\": \"compute,video,utility\",
    \"__NV_PRIME_RENDER_OFFLOAD\": \"1\",
    \"__GLX_VENDOR_LIBRARY_NAME\": \"nvidia\",
    \"WAYLAND_DISPLAY\": \"wayland-0\",
    \"XDG_RUNTIME_DIR\": \"/tmp\""
    fi

    # Build runArgs
    local run_args_block=""
    if [[ -n "$run_args" ]]; then
        run_args_block="\"runArgs\": [
    ${run_args}
  ],"
    fi

    # Build git config line from saved YAML configuration (always include safe.directory and defaultBranch)
    local git_config_line=" && $(generate_git_config_postcreate "$CFG_GITHUB_USER" "$CFG_GITHUB_USER_EMAIL" "$CFG_GPG_KEY_ID")"
    local git_config_cmd="${git_config_line:4}"
    # JSON-escape double quotes so embedded " don't terminate the JSON string value
    local git_config_json="${git_config_cmd//\"/\\\"}"

    # Forward the host agent socket into container ~/.gnupg and kill any agent that auto-started
    local gpg_fwd_step=""
    if [[ "$CFG_MOUNT_GPG" == "true" ]]; then
        gpg_fwd_step="\"gpgFwd\": \"ln -sf /run/user/${uid}/gnupg/S.gpg-agent /home/${remote_user}/.gnupg/S.gpg-agent 2>/dev/null || true && gpgconf --kill gpg-agent 2>/dev/null || true\","
    fi

    # Determine image_or_build and store category metadata for README
    local image_or_build=""
    local category_metadata=""

    if [[ -n "$use_image" ]]; then
        # Using pre-built image
        image_or_build="\"image\": \"$use_image\","
        if [[ -n "$category" ]]; then
            local github_ref="${CATEGORY_GITHUB_PATHS[$category]}"
            category_metadata="{\"type\":\"image\",\"category\":\"$category\",\"base_image\":\"$use_image\",\"source\":\"$github_ref\",\"features\":\"${CATEGORY_FEATURES[$category]}\"}"
        fi
    elif [[ -n "$category" ]]; then
        # Building from Dockerfile for a category
        image_or_build="\"build\": {
    \"dockerfile\": \"Dockerfile\"
  },"
        local image_tag="${BASE_IMAGE_CATEGORIES[$category]}"
        local github_ref="${CATEGORY_GITHUB_PATHS[$category]}"
        category_metadata="{\"type\":\"build\",\"category\":\"$category\",\"image_tag\":\"$image_tag\",\"source\":\"$github_ref\",\"features\":\"${CATEGORY_FEATURES[$category]}\"}"
    else
        # Regular build mode
        image_or_build="\"build\": {
    \"dockerfile\": \"Dockerfile\"
  },"
    fi

    cat >"$devcontainer_file" <<DEVCONTAINER_EOF
{
  "name": "${project_name^^}",
  ${image_or_build}
  "remoteUser": "${remote_user}",
  "workspaceMount": "source=\${localWorkspaceFolder},target=/workspaces/${project_name},type=bind,consistency=cached",
  "workspaceFolder": "/workspaces/${project_name}",
  ${run_args_block}
  "mounts": [
    ${mounts}
  ],
  "containerEnv": {
    ${container_env}
  },
  "postCreateCommand": {
    "fixPerms": "CID=\$(cat /etc/hostname) && docker exec -u root \$CID chmod u+s /usr/bin/sudo 2>/dev/null || true && docker exec -u root \$CID chown ${uid}:${uid} /home/${remote_user} 2>/dev/null || true && docker exec -u root \$CID chmod 755 /home/${remote_user} 2>/dev/null || true && docker exec -u root \$CID chmod 1777 /tmp /var/tmp 2>/dev/null || true && docker exec -u root \$CID chmod 700 /home/${remote_user}/.gnupg /home/${remote_user}/.ssh 2>/dev/null || true && sudo chown -R ${uid}:${uid} . 2>/dev/null || true && sudo mkdir -p /run/user/${uid}/gnupg && sudo chown -R ${uid}:${uid} /run/user/${uid} 2>/dev/null || true && ln -sf /tmp/wayland-0 /run/user/${uid}/wayland-0 2>/dev/null || true",
    "gitCfg": "${git_config_json}",
    ${gpg_fwd_step}
    "ghAuth": "command -v gh >/dev/null 2>&1 && { gh auth status -h github.com 2>/dev/null || echo 'WARNING: gh credentials stale — run: gh auth login -h github.com'; } || true",
    "aliases": "echo A | bash /opt/dev-control/scripts/alias-loading.sh 2>/dev/null || echo A | bash \${containerWorkspaceFolder}/scripts/alias-loading.sh 2>/dev/null || true"
  },
  "customizations": {
    "vscode": {
      "settings": {
        "terminal.integrated.cwd": "/workspaces/${project_name}",
        "git.enableSmartCommit": true,
        "git.autofetch": true
      },
      "extensions": [
        ${extensions}
      ]
    }
  }
}
DEVCONTAINER_EOF

    # Generate category documentation as README if applicable
    if [[ -n "$category_metadata" ]]; then
        generate_category_readme "$devcontainer_dir" "$category_metadata"
    fi

    print_success "Created: $devcontainer_file"
}

# Generate category README documentation
generate_category_readme() {
    local devcontainer_dir="$1"
    local metadata="$2"

    # Parse metadata JSON (simple extraction without jq)
    local category=$(echo "$metadata" | grep -oP '(?<="category":")[^"]*')
    local type=$(echo "$metadata" | grep -oP '(?<="type":")[^"]*')
    local base_image=$(echo "$metadata" | grep -oP '(?<="base_image":")[^"]*')
    local image_tag=$(echo "$metadata" | grep -oP '(?<="image_tag":")[^"]*')
    local source=$(echo "$metadata" | grep -oP '(?<="source":")[^"]*')
    local features=$(echo "$metadata" | grep -oP '(?<="features":")[^"]*')

    local readme_file="$devcontainer_dir/README.md"
    local project_dir
    project_dir="$(dirname "$devcontainer_dir")"
    local container_name
    container_name="$(basename "$project_dir")"

    write_devcontainer_readme \
        "$readme_file" \
        "$category" \
        "$type" \
        "$base_image" \
        "$image_tag" \
        "$source" \
        "$features" \
        "$container_name"
}

# Generate all devcontainer files
generate_devcontainer() {
    local devcontainer_dir="$PROJECT_PATH/.devcontainer"

    print_info "Generating devcontainer configuration..."

    mkdir -p "$devcontainer_dir"

    generate_dockerignore "$devcontainer_dir"
    generate_dockerfile "$devcontainer_dir"
    generate_devcontainer_json "$devcontainer_dir"
    generate_container_readme "$devcontainer_dir"
    generate_config_variants "$devcontainer_dir" "" "" ""
    add_devcontainer_to_gitignore "$PROJECT_PATH"
}

################################################################################
# Output
################################################################################

generate_container_readme() {
    local devcontainer_dir="$1"
    local readme_file="$devcontainer_dir/README.md"

    # Determine container type from devcontainer.json
    local container_type="custom"
    if [[ -f "$devcontainer_dir/devcontainer.json" ]]; then
        grep -q '"build"' "$devcontainer_dir/devcontainer.json" && container_type="build"
        grep -q '"image"' "$devcontainer_dir/devcontainer.json" && container_type="image"
    fi

    # Determine category - check if we're in base/image mode
    local category="custom"
    [[ -n "$CATEGORY_FLAG" ]] && category="$CATEGORY_FLAG"

    local container_name
    container_name=$(basename "$PROJECT_PATH")

    write_devcontainer_readme \
        "$readme_file" \
        "$category" \
        "$container_type" \
        "" \
        "" \
        "" \
        "" \
        "$container_name"
}

show_activation_instructions() {
    print_header_success "Containerisation Complete!"

    print_section "Generated Files:"
    print_list_item ".devcontainer/devcontainer.json"
    print_list_item ".devcontainer/Dockerfile"
    print_list_item ".devcontainer/.dockerignore"
    echo ""

    print_section "Configuration:"
    print_kv "Container name" "$CFG_CONTAINER_NAME" 20
    print_kv "Base image" "$CFG_BASE_IMAGE" 20
    print_kv "Timezone" "$CFG_TIMEZONE" 20
    print_kv "Locale" "$CFG_LOCALE" 20
    echo ""

    print_section "Next Steps:"
    echo -e "  1. Download dev-control with: ${GREEN}gh release download latest --repo xaoscience/dev-control${NC}"
    echo -e "  2. Load aliases: ${GREEN}source ./scripts/alias-loading.sh${NC}"
    echo -e "  3. Open the project in VS Code: ${GREEN}code $PROJECT_PATH${NC}"
    echo -e "  4. Press ${CYAN}F1${NC} and run: ${CYAN}Dev Containers: Reopen in Container${NC}"
    echo ""

    print_section "One-Click Mode:"
    echo -e "  Next time, run: ${GREEN}dc-container --defaults${NC}"
    echo ""
}

################################################################################
# Config Variant Generation (_example and _minimal)
################################################################################

# Generate _example and _minimal config variants alongside personal config files
# _example: tracked reference with placeholder values (YOUR_GITHUB_USER, etc.)
# _minimal: tracked reference with all dependencies but no personal config
#
# Personal files (Dockerfile, devcontainer.json) are gitignored.
# Variant files (Dockerfile_example, devcontainer_example.json, etc.) are tracked.
generate_config_variants() {
    local devcontainer_dir="$1"
    local mode="${2:-}" # "base", "image", or "" (no-flag)
    local category="${3:-}"
    local image_tag="${4:-}"

    # Save original config
    local orig_user="$CFG_GITHUB_USER"
    local orig_email="${CFG_GITHUB_USER_EMAIL:-}"
    local orig_gpg="${CFG_GPG_KEY_ID:-}"
    local orig_timezone="${CFG_TIMEZONE:-UTC}"
    local orig_extensions="${CFG_VSCODE_EXTENSIONS:-}"
    local orig_mount_gpg="${CFG_MOUNT_GPG:-true}"
    local orig_mount_gh="${CFG_MOUNT_GH_CONFIG:-true}"
    local orig_mount_wrangler="${CFG_MOUNT_WRANGLER:-false}"

    # ─── EXAMPLE VARIANT (placeholder credentials, neutral timezone) ───
    print_info "Generating _example variant (placeholder values)..."
    CFG_GITHUB_USER="YOUR_GITHUB_USER"
    CFG_GITHUB_USER_EMAIL="YOUR_GITHUB_EMAIL"
    CFG_GPG_KEY_ID="YOUR_GPG_KEY_ID"
    CFG_TIMEZONE="UTC"
    _generate_variant "$devcontainer_dir" "$mode" "$category" "$image_tag" "_example"

    # ─── MINIMAL VARIANT (no personal config, copilot-only extension set) ───
    print_info "Generating _minimal variant (no personal config)..."
    CFG_GITHUB_USER=""
    CFG_GITHUB_USER_EMAIL=""
    CFG_GPG_KEY_ID=""
    CFG_TIMEZONE=""
    CFG_VSCODE_EXTENSIONS="github.copilot"
    CFG_MOUNT_GPG="false"
    CFG_MOUNT_GH_CONFIG="false"
    CFG_MOUNT_WRANGLER="false"
    _generate_variant "$devcontainer_dir" "$mode" "$category" "$image_tag" "_minimal"

    # ─── RESTORE original config ───
    CFG_GITHUB_USER="$orig_user"
    CFG_GITHUB_USER_EMAIL="$orig_email"
    CFG_GPG_KEY_ID="$orig_gpg"
    CFG_TIMEZONE="$orig_timezone"
    CFG_VSCODE_EXTENSIONS="$orig_extensions"
    CFG_MOUNT_GPG="$orig_mount_gpg"
    CFG_MOUNT_GH_CONFIG="$orig_mount_gh"
    CFG_MOUNT_WRANGLER="$orig_mount_wrangler"

    # Regenerate personal files (overwritten during no-flag variant generation)
    if [[ "$mode" != "base" && "$mode" != "image" ]]; then
        generate_dockerfile "$devcontainer_dir"
    fi
    if [[ "$mode" == "image" ]]; then
        generate_devcontainer_json "$devcontainer_dir" "$image_tag" "$category"
    elif [[ "$mode" == "base" ]]; then
        generate_devcontainer_json "$devcontainer_dir" "$image_tag" "$category"
    else
        generate_devcontainer_json "$devcontainer_dir"
    fi

    print_success "Config variants generated (_example + _minimal)"
}

# Internal helper: generate one variant (Dockerfile + devcontainer.json) with current config
_generate_variant() {
    local devcontainer_dir="$1"
    local mode="$2"
    local category="$3"
    local image_tag="$4"
    local suffix="$5" # "_example" or "_minimal"

    local variant_label=""
    if [[ "$suffix" == "_example" ]]; then
        variant_label="EXAMPLE: Replace YOUR_GITHUB_USER, YOUR_GITHUB_EMAIL, YOUR_GPG_KEY_ID with your values"
    elif [[ "$suffix" == "_minimal" ]]; then
        variant_label="MINIMAL: All dependencies, no personal config (git identity, GPG, host mounts)"
    fi

    # Generate Dockerfile variant (not needed for --img mode which uses pre-built image)
    if [[ "$mode" != "image" ]]; then
        if [[ "$mode" == "base" ]]; then
            # generate_category_dockerfile accepts output path directly
            generate_category_dockerfile "$category" "$devcontainer_dir/Dockerfile${suffix}"
        else
            # generate_dockerfile writes to Dockerfile, then rename
            generate_dockerfile "$devcontainer_dir"
            mv "$devcontainer_dir/Dockerfile" "$devcontainer_dir/Dockerfile${suffix}"
        fi
        # Prepend variant header
        {
            echo "# ${variant_label}"
            echo "# This is a tracked reference file. Personal config (Dockerfile) is gitignored."
            echo "#"
            cat "$devcontainer_dir/Dockerfile${suffix}"
        } >"$devcontainer_dir/Dockerfile${suffix}.tmp"
        mv "$devcontainer_dir/Dockerfile${suffix}.tmp" "$devcontainer_dir/Dockerfile${suffix}"
        print_success "Created: Dockerfile${suffix}"
    fi

    # Generate devcontainer.json variant
    local skip_category_extensions="false"
    if [[ "$suffix" == "_minimal" ]]; then
        skip_category_extensions="true"
    fi

    if [[ "$mode" == "image" ]]; then
        generate_devcontainer_json "$devcontainer_dir" "$image_tag" "$category" "$skip_category_extensions" "false"
    elif [[ "$mode" == "base" ]]; then
        generate_devcontainer_json "$devcontainer_dir" "$image_tag" "$category" "$skip_category_extensions" "false"
    else
        generate_devcontainer_json "$devcontainer_dir" "" "" "$skip_category_extensions" "false"
    fi
    mv "$devcontainer_dir/devcontainer.json" "$devcontainer_dir/devcontainer${suffix}.json"
    print_success "Created: devcontainer${suffix}.json"
}

################################################################################
# Base Image Building
################################################################################

build_base_image() {
    local category="$1"
    local image_tag="${BASE_IMAGE_CATEGORIES[$category]}"
    local github_ref="${CATEGORY_GITHUB_PATHS[$category]}"

    if [[ -z "$image_tag" ]]; then
        print_error "Unknown category: $category"
        echo "Available: ${!BASE_IMAGE_CATEGORIES[*]}"
        exit 1
    fi

    local project_dir="$(pwd)"
    local project_name=$(basename "$project_dir")
    local devcontainer_dir="$project_dir/.devcontainer"

    print_header "Generating Base Image Config: $category"
    print_kv "Category" "$category"
    print_kv "Image tag" "$image_tag"
    print_kv "Features" "${CATEGORY_FEATURES[$category]}"
    print_kv "Source" "$github_ref"
    print_kv "Output" "$devcontainer_dir"
    print_kv "GitHub User" "$CFG_GITHUB_USER"
    print_kv "GPG Key" "$CFG_GPG_KEY_ID"
    print_kv "Mount GPG" "$CFG_MOUNT_GPG"
    print_kv "Mount GH Config" "$CFG_MOUNT_GH_CONFIG"
    print_kv "Mount Docker" "$CFG_MOUNT_DOCKER_SOCKET"
    echo ""

    # Create .devcontainer directory
    mkdir -p "$devcontainer_dir"

    # Generate Dockerfile with all category features
    print_info "Generating Dockerfile with $category features..."
    generate_category_dockerfile "$category" "$devcontainer_dir/Dockerfile"
    print_success "Created: $devcontainer_dir/Dockerfile"

    # Generate .dockerignore
    generate_dockerignore "$devcontainer_dir"

    # Generate devcontainer.json referencing the built image so VS Code never re-runs the Dockerfile
    PROJECT_PATH="$project_dir" generate_devcontainer_json "$devcontainer_dir" "$image_tag" "$category"

    # Add personal config to .gitignore
    add_devcontainer_to_gitignore "$project_dir"

    # Generate tracked config variants (_example + _minimal)
    PROJECT_PATH="$project_dir" generate_config_variants "$devcontainer_dir" "base" "$category" "$image_tag"
    echo ""

    print_header_success "Base Image Config Generated!"
    echo ""
    print_kv "Dockerfile" "$devcontainer_dir/Dockerfile"
    print_kv "Config" "$devcontainer_dir/devcontainer.json"
    echo ""

    echo -e "${BOLD}Build now?${NC}"
    echo -e "  ${CYAN}Y${NC}) Build image with podman (may take 10-30 minutes)"
    echo -e "  ${CYAN}N${NC}) Skip - use 'Open in Container' in VS Code instead"
    echo ""

    if confirm "Build $image_tag now?"; then
        print_info "Building image (this may take several minutes)..."
        echo ""

        cd "$devcontainer_dir"
        local build_args=(--pull=true)
        [[ "$NO_CACHE" == "true" ]] && build_args+=("--no-cache")

        check_build_storage
        configure_build_tmpdir

        if podman build "${build_args[@]}" --format=docker -t "$image_tag" .; then
            echo ""
            print_header_success "Base Image Built Successfully!"
            print_kv "Image" "$image_tag"
            echo ""
            print_info "Verify: ${CYAN}podman images | grep ${image_tag%%:*}${NC}"
            print_info "Use in other projects: ${CYAN}dc-contain --img --$category${NC}"
            echo ""
            # Prune stale VS Code UID-wrapper images (vsc-*-uid). VS Code names these by a hash of devcontainer.json content, not the image digest, so Podman's layer cache resolves the FROM mutable tag to the old digest on rebuild and the wrapper is silently built from the pre-fix base. Pruning forces VS Code to rebuild the wrapper from the new base on next open (~5s).
            if [[ "$NESTED" != "true" ]]; then
                local stale_wrappers=()
                mapfile -t stale_wrappers < <(
                    podman images --format "{{.Repository}}" 2>/dev/null \
                        | grep "^localhost/vsc-" || true
                )
                if [[ ${#stale_wrappers[@]} -gt 0 ]]; then
                    print_info "Pruning orphaned VS Code UID-wrapper image(s) (in-use wrappers are skipped by Podman)..."
                    for wrapper in "${stale_wrappers[@]}"; do
                        podman rmi "$wrapper" 2>/dev/null || true
                    done
                    print_success "Pruned orphaned wrappers. VS Code rebuilds them from the new base on next open."
                fi
            fi
        else
            echo ""
            print_error "Build failed"
            exit 1
        fi
    else
        echo ""
        print_info "Skipped building. To build later:"
        echo -e "  ${CYAN}cd $devcontainer_dir && podman build -t $image_tag .${NC}"
        echo ""
        print_info "Or open in VS Code and use 'Reopen in Container'"
    fi
}

################################################################################
# Image-based Devcontainer Generation
################################################################################

generate_image_devcontainer() {
    local category="$1"
    local image_tag="${BASE_IMAGE_CATEGORIES[$category]}"
    local github_ref="${CATEGORY_GITHUB_PATHS[$category]}"

    if [[ -z "$image_tag" ]]; then
        print_error "Unknown category: $category"
        echo "Available: ${!BASE_IMAGE_CATEGORIES[*]}"
        exit 1
    fi

    local project_name=$(basename "$(pwd)")
    local devcontainer_dir=".devcontainer"

    print_header "Generating Devcontainer: $project_name"
    print_kv "Category" "$category"
    print_kv "Base image" "$image_tag"
    print_kv "Features" "${CATEGORY_FEATURES[$category]}"
    print_kv "GitHub User" "$CFG_GITHUB_USER"
    print_kv "GPG Key" "$CFG_GPG_KEY_ID"
    print_kv "Mount GPG" "$CFG_MOUNT_GPG"
    print_kv "Mount GH Config" "$CFG_MOUNT_GH_CONFIG"
    print_kv "Mount Docker" "$CFG_MOUNT_DOCKER_SOCKET"
    echo ""

    # Check if image exists (podman adds localhost/ prefix)
    if ! podman images --format "{{.Repository}}:{{.Tag}}" | grep -E "(localhost/)?${image_tag}$"; then
        print_warning "Base image not found locally: $image_tag"
        echo ""
        echo "Build it first:"
        echo "  ${CYAN}cd ~/.dev-control/.devcontainer/$category${NC}"
        echo "  ${CYAN}dc-contain --base --$category${NC}"
        echo ""
        if ! confirm "Continue anyway (will fail when opening devcontainer)?"; then
            exit 1
        fi
    fi

    mkdir -p "$devcontainer_dir"

    # Generate devcontainer.json using the standard function
    PROJECT_PATH="$(pwd)" generate_devcontainer_json "$devcontainer_dir" "$image_tag" "$category"

    # Add personal config to .gitignore
    add_devcontainer_to_gitignore "$(pwd)"

    # Generate tracked config variants (_example + _minimal)
    PROJECT_PATH="$(pwd)" generate_config_variants "$devcontainer_dir" "image" "$category" "$image_tag"
    echo ""
    print_header_success "Devcontainer Generated!"
    echo ""
    print_section "Next Steps:"
    echo -e "  1. Open in VS Code: ${GREEN}code $(pwd)${NC}"
    echo -e "  2. Press ${CYAN}F1${NC} → ${CYAN}Dev Containers: Reopen in Container${NC}"
    echo ""
}

################################################################################
# Nest Mode - Recursively rebuild all base and img containers
################################################################################

nest_priority_normalise() {
    local value="${1:-}"
    value="${value#--}"
    value="${value#./}"
    value="${value%/}"
    printf '%s' "${value,,}"
}

nest_priority_alphanumeric() {
    local value="${1:-}"
    printf '%s' "$value" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9]//g'
}

# Match one candidate against the shared selector syntax used by priority,
# --exclude and --only.
nest_selector_matches() {
    local candidate="${1%/}"
    local start_dir="${2%/}"
    local category="${3:-}"
    local selector="${4:-}"

    selector="${selector#--}"
    selector="${selector#./}"
    selector="${selector%/}"
    [[ -n "$selector" ]] || return 1

    if [[ -n "$start_dir" && "$candidate" != /* ]]; then
        candidate="${candidate#./}"
        if [[ "$candidate" == "." ]]; then
            candidate="$start_dir"
        else
            candidate="$start_dir/$candidate"
        fi
    fi
    candidate="${candidate%/}"

    local candidate_basename="${candidate##*/}"
    local candidate_key category_key selector_key selector_basename
    candidate_key=$(nest_priority_alphanumeric "$candidate_basename")
    selector_basename="${selector##*/}"

    if [[ -n "$category" ]]; then
        category_key=$(nest_priority_alphanumeric "$category")
        selector_key=$(nest_priority_alphanumeric "$selector")
        [[ "$category_key" == "$selector_key" ]] && return 0
    fi

    if [[ "$selector" == /* ]]; then
        [[ "$candidate" == "$selector" || "$candidate" == "$selector/"* ]] && return 0
        return 1
    fi

    local relative=""
    if [[ -n "$start_dir" && "$candidate" == "$start_dir/"* ]]; then
        relative="${candidate#"$start_dir"/}"
    fi

    [[ "$candidate_basename" == "$selector" || "$candidate_basename" == "$selector_basename" ]] && return 0
    [[ "$candidate_key" == "$(nest_priority_alphanumeric "$selector_basename")" ]] && return 0
    [[ -n "$relative" && ( "$relative" == "$selector" || "$relative" == "$selector/"* ) ]] && return 0

    if [[ -n "$start_dir" ]]; then
        local absolute_selector="${start_dir}/${selector}"
        absolute_selector="${absolute_selector%/}"
        [[ "$candidate" == "$absolute_selector" || "$candidate" == "$absolute_selector/"* ]] && return 0
    fi

    return 1
}

nest_priority_matches_project() {
    local path="${1:-}"
    local category="${2:-}"
    local selector="${3:-}"
    nest_selector_matches "$path" "" "$category" "$selector"
}

nest_priority_build_order() {
    local -a projects=("$@")
    local -a category_order=()
    local -a seen_categories=()
    local proj path type category selector cat

    # Categories touched by priority selectors lead the build.
    for selector in "${PRIORITY_VALUES[@]}"; do
        for proj in "${projects[@]}"; do
            IFS='|' read -r path type category <<<"$proj"
            if nest_priority_matches_project "$path" "$category" "$selector"; then
                cat="${category,,}"
                local duplicate=false
                local seen
                for seen in "${seen_categories[@]}"; do
                    [[ "$seen" == "$cat" ]] && duplicate=true && break
                done
                [[ "$duplicate" == false ]] && {
                    seen_categories+=("$cat")
                    category_order+=("$cat")
                }
            fi
        done
    done

    # Preserve the remaining categories in discovery order.
    for proj in "${projects[@]}"; do
        IFS='|' read -r path type category <<<"$proj"
        cat="${category,,}"
        local duplicate=false
        local seen
        for seen in "${seen_categories[@]}"; do
            [[ "$seen" == "$cat" ]] && duplicate=true && break
        done
        [[ "$duplicate" == false ]] && {
            seen_categories+=("$cat")
            category_order+=("$cat")
        }
    done

    # Within each category, priority entries lead and all BASE entries precede the IMG entries. This keeps category base images reused before projects that depend on them.
    for cat in "${category_order[@]}"; do
        local -a priority_bases=()
        local -a remaining_bases=()
        local -a priority_images=()
        local -a remaining_images=()

        for proj in "${projects[@]}"; do
            IFS='|' read -r path type category <<<"$proj"
            [[ "${category,,}" != "$cat" ]] && continue

            local prioritised=false
            for selector in "${PRIORITY_VALUES[@]}"; do
                if nest_priority_matches_project "$path" "$category" "$selector"; then
                    prioritised=true
                    break
                fi
            done

            if [[ "$type" == "BASE" ]]; then
                [[ "$prioritised" == true ]] && priority_bases+=("$proj") || remaining_bases+=("$proj")
            else
                [[ "$prioritised" == true ]] && priority_images+=("$proj") || remaining_images+=("$proj")
            fi
        done

        [[ ${#priority_bases[@]} -gt 0 ]] && printf '%s\n' "${priority_bases[@]}"
        [[ ${#remaining_bases[@]} -gt 0 ]] && printf '%s\n' "${remaining_bases[@]}"
        [[ ${#priority_images[@]} -gt 0 ]] && printf '%s\n' "${priority_images[@]}"
        [[ ${#remaining_images[@]} -gt 0 ]] && printf '%s\n' "${remaining_images[@]}"
    done
}

nest_category_for_path() {
    local candidate="${1%/}"
    local start_dir="${2%/}"

    if [[ "$candidate" != /* ]]; then
        candidate="${candidate#./}"
        if [[ "$candidate" == "." ]]; then
            candidate="$start_dir"
        else
            candidate="$start_dir/$candidate"
        fi
    fi
    candidate="${candidate%/}"

    local nest_json="$start_dir/.devcontainer/nest.json"
    [[ -f "$nest_json" ]] || nest_json="$SCRIPT_DIR/../config/containers/nest.json"
    if [[ -f "$nest_json" ]]; then
        local project_obj path rel category
        while IFS= read -r project_obj; do
            path=$(printf '%s' "$project_obj" | grep -oP '"path":\s*"\K[^"]+' 2>/dev/null)
            category=$(printf '%s' "$project_obj" | grep -oP '"category":\s*"\K[^"]+' 2>/dev/null)
            [[ -n "$path" && -n "$category" ]] || continue

            rel="${candidate#"$start_dir"/}"
            [[ "$rel" == "$candidate" ]] && rel="$path"
            if [[ "$path" == "$rel" || "$candidate" == "$path" || "$candidate" == "$start_dir/$path" ]]; then
                printf '%s' "$category"
                return 0
            fi
        done < <(grep -oP '\{"path"[^}]+\}' "$nest_json" 2>/dev/null)
    fi

    if [[ -f "$candidate/.devcontainer/README.md" ]]; then
        local readme_category
        readme_category=$(grep -oP '(?<=^- \*\*Category\*\*: `)[^`]*' "$candidate/.devcontainer/README.md" 2>/dev/null | head -1)
        [[ -n "$readme_category" ]] && {
            printf '%s' "$readme_category"
            return 0
        }
    fi
    if [[ -f "$candidate/.devcontainer/devcontainer.json" ]]; then
        local dc_category
        dc_category=$(grep -oiP '//\s*category:\s*\K[a-z0-9-]+' "$candidate/.devcontainer/devcontainer.json" 2>/dev/null | head -1)
        [[ -n "$dc_category" ]] && {
            printf '%s' "${dc_category,,}"
            return 0
        }
    fi
    [[ "$candidate" == "$start_dir" ]] && {
        printf 'dev-tools'
        return 0
    }
    printf 'unknown'
}

nest_selectors_match() {
    local candidate="${1%/}"
    local start_dir="${2%/}"
    local category="${3:-}"
    local selectors_name="${4:-}"
    local selector
    local -n selectors="$selectors_name"

    for selector in "${selectors[@]}"; do
        nest_selector_matches "$candidate" "$start_dir" "$category" "$selector" && return 0
    done
    return 1
}

# Return 0 if candidate project path or category matches any --exclude selector.
# Reuses the same matcher used by --only and priority selectors.
nest_path_is_excluded() {
    nest_selectors_match "$1" "$2" "${3:-}" EXCLUDE_DIRS
}

nest_path_is_only_selected() {
    [[ ${#ONLY_DIRS[@]} -eq 0 ]] && return 0
    nest_selectors_match "$1" "$2" "${3:-}" ONLY_DIRS
}

nest_path_should_process() {
    nest_path_is_excluded "$1" "$2" "${3:-}" && return 1
    nest_path_is_only_selected "$1" "$2" "${3:-}"
}

nest_path_should_preserve() {
    nest_path_is_excluded "$1" "$2" "${3:-}" && return 0
    if [[ ${#ONLY_DIRS[@]} -gt 0 ]]; then
        nest_path_is_only_selected "$1" "$2" "${3:-}" && return 1
        return 0
    fi
    return 1
}

nest_excluded_project_basenames() {
    local start_dir="${1%/}"
    local -a basenames=()
    local _excl project_obj path category candidate

    if [[ ${#EXCLUDE_DIRS[@]} -gt 0 ]]; then
        for _excl in "${EXCLUDE_DIRS[@]}"; do
            _excl="${_excl%/}"
            [[ -n "$_excl" ]] || continue
            basenames+=("${_excl##*/}")
        done
    fi

    local nest_json="$start_dir/.devcontainer/nest.json"
    [[ -f "$nest_json" ]] || nest_json="$SCRIPT_DIR/../config/containers/nest.json"
    if [[ -f "$nest_json" ]]; then
        while IFS= read -r project_obj; do
            path=$(printf '%s' "$project_obj" | grep -oP '"path":\s*"\K[^"]+' 2>/dev/null)
            category=$(printf '%s' "$project_obj" | grep -oP '"category":\s*"\K[^"]+' 2>/dev/null)
            [[ -n "$path" && -n "$category" ]] || continue
            candidate="$start_dir"
            [[ "$path" != "." ]] && candidate="$start_dir/${path#./}"
            if nest_path_should_preserve "$candidate" "$start_dir" "$category"; then
                basenames+=("${candidate##*/}")
            fi
        done < <(grep -oP '\{"path"[^}]+\}' "$nest_json" 2>/dev/null)
    fi

    if nest_path_should_preserve "$start_dir" "$start_dir" "dev-tools"; then
        basenames+=("${start_dir##*/}")
    fi

    local devcontainer_dir project_dir
    while IFS= read -r devcontainer_dir; do
        project_dir="$(dirname "$devcontainer_dir")"
        category=$(nest_category_for_path "$project_dir" "$start_dir")
        [[ "$category" == "unknown" ]] && continue
        if nest_path_should_preserve "$project_dir" "$start_dir" "$category"; then
            basenames+=("${project_dir##*/}")
        fi
    done < <(find "$start_dir" -type d -name ".devcontainer" 2>/dev/null | sort)

    local base seen
    local -a seen_basenames=()
    for base in "${basenames[@]}"; do
        [[ -n "$base" ]] || continue
        base="${base,,}"
        local duplicate=false
        for seen in "${seen_basenames[@]}"; do
            [[ "$seen" == "$base" ]] && duplicate=true && break
        done
        [[ "$duplicate" == false ]] && {
            seen_basenames+=("$base")
            printf '%s\n' "$base"
        }
    done
}

run_prune_mode() {
    local start_dir="${1:-$(pwd)}"
    print_header "Prune Mode"

    # Prune devcontainers under this start_dir
    local -a all_container_ids
    mapfile -t all_container_ids < <(
        docker ps -q -a --filter "label=devcontainer.local_folder" 2>/dev/null | grep -v "^$" || true
    )

    local -a container_ids=()
    local -a kept_container_ids=()
    local container_id
    for container_id in "${all_container_ids[@]}"; do
        local folder
        folder=$(docker inspect "$container_id" --format='{{index .Config.Labels "devcontainer.local_folder"}}' 2>/dev/null || echo "")

        # In prune mode, -a implies we prune ALL dev-control containers across the system, unless excluded.
        if [[ "$PRUNE_ALL" != true && -n "$folder" && "$folder" != "$start_dir"* && "$folder" != "$start_dir" ]]; then
            continue
        fi

        if [[ -n "$folder" ]] && { [[ ${#EXCLUDE_DIRS[@]} -gt 0 ]] || [[ ${#ONLY_DIRS[@]} -gt 0 ]]; }; then
            local folder_category
            folder_category=$(nest_category_for_path "$folder" "$start_dir")
        fi
        if [[ -n "$folder" ]] && nest_path_should_preserve "$folder" "$start_dir" "${folder_category:-unknown}"; then
            kept_container_ids+=("$container_id")
        else
            container_ids+=("$container_id")
        fi
    done

    if [[ ${#kept_container_ids[@]} -gt 0 ]]; then
        if [[ ${#ONLY_DIRS[@]} -gt 0 ]]; then
            print_info "Preserving ${#kept_container_ids[@]} container(s) not matched by --only:"
        else
            print_info "Excluding ${#kept_container_ids[@]} container(s) matched by --exclude (kept):"
        fi
        for container_id in "${kept_container_ids[@]}"; do
            local folder
            folder=$(docker inspect "$container_id" --format='{{index .Config.Labels "devcontainer.local_folder"}}' 2>/dev/null || echo "")
            echo "  - ${folder:-unknown} (${container_id:0:12})"
        done
        echo ""
    fi

    if [[ ${#container_ids[@]} -gt 0 ]]; then
        print_info "Found ${#container_ids[@]} dev-control containers to delete:"
        for container_id in "${container_ids[@]}"; do
            local folder
            folder=$(docker inspect "$container_id" --format='{{index .Config.Labels "devcontainer.local_folder"}}' 2>/dev/null || echo "")
            echo "  - ${folder:-unknown} (${container_id:0:12})"
        done
        echo ""

        if confirm "Delete these containers and associated volumes?"; then
            echo ""
            local -a keep_vol_names=()
            for container_id in "${kept_container_ids[@]}"; do
                mapfile -t -O "${#keep_vol_names[@]}" keep_vol_names < <(
                    docker inspect "$container_id" \
                        --format='{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}}{{"\n"}}{{end}}{{end}}' \
                        2>/dev/null | grep -v "^$" || true
                )
            done

            local -a all_vol_names=()
            for container_id in "${container_ids[@]}"; do
                mapfile -t -O "${#all_vol_names[@]}" all_vol_names < <(
                    docker inspect "$container_id" \
                        --format='{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}}{{"\n"}}{{end}}{{end}}' \
                        2>/dev/null | grep -v "^$" || true
                )
            done

            for container_id in "${container_ids[@]}"; do
                print_info "Stopping container ${container_id:0:12}..."
                docker stop "$container_id" 2>/dev/null || true
                print_info "Removing container ${container_id:0:12}..."
                docker rm "$container_id" 2>/dev/null || true
            done
            print_success "Deleted ${#container_ids[@]} containers"

            local -a vols_to_remove=()
            local vol keep_vol is_kept
            for vol in "${all_vol_names[@]}"; do
                is_kept=false
                for keep_vol in "${keep_vol_names[@]}"; do
                    [[ "$vol" == "$keep_vol" ]] && {
                        is_kept=true
                        break
                    }
                done
                [[ "$is_kept" == false ]] && vols_to_remove+=("$vol")
            done

            if [[ ${#vols_to_remove[@]} -gt 0 ]]; then
                print_info "Removing ${#vols_to_remove[@]} associated volume(s)..."
                docker volume rm "${vols_to_remove[@]}" 2>/dev/null || true
                print_success "Removed volumes: ${vols_to_remove[*]}"
            fi
        fi
    else
        print_info "No dev-control containers found to delete."
        echo ""
    fi

    if [[ "$PRUNE_IMAGES" == true ]]; then
        local -a excl_basenames=()
        mapfile -t excl_basenames < <(nest_excluded_project_basenames "$start_dir")

        # Prune wrapper images (localhost/vsc-*)
        local stale_wrappers=()
        mapfile -t stale_wrappers < <(
            podman images --format "{{.Repository}}" 2>/dev/null \
                | grep "^localhost/vsc-" || true
        )
        if [[ ${#stale_wrappers[@]} -gt 0 ]]; then
            local -a wrappers_to_prune=()
            local wrapper _bn keep_wrapper
            for wrapper in "${stale_wrappers[@]}"; do
                keep_wrapper=false
                for _bn in "${excl_basenames[@]}"; do
                    [[ -n "$_bn" && "$wrapper" == "localhost/vsc-$_bn-"* ]] && {
                        keep_wrapper=true
                        break
                    }
                done
                if [[ "$keep_wrapper" == true ]]; then
                    print_info "Excluding wrapper image (kept): $wrapper"
                else
                    wrappers_to_prune+=("$wrapper")
                fi
            done

            if [[ ${#wrappers_to_prune[@]} -gt 0 ]]; then
                if confirm "Prune ${#wrappers_to_prune[@]} VS Code UID-wrapper image(s)?"; then
                    for wrapper in "${wrappers_to_prune[@]}"; do
                        podman rmi "$wrapper" 2>/dev/null || true
                    done
                    print_success "Pruned VS Code UID-wrapper images."
                fi
            fi
        fi

        if [[ "$PRUNE_ALL" == true ]]; then
            if confirm "Run podman system prune -a --volumes (Warning: deletes all stopped containers and unused images globally)?"; then
                # Graceful state awareness: start kept containers to protect them and their images from global prune
                local -a started_for_protection=()
                if [[ ${#kept_container_ids[@]} -gt 0 ]]; then
                    print_info "Temporarily starting ${#kept_container_ids[@]} excluded container(s) to protect them from global prune..."
                    for container_id in "${kept_container_ids[@]}"; do
                        local state
                        state=$(docker inspect "$container_id" --format='{{.State.Running}}' 2>/dev/null || echo "false")
                        if [[ "$state" != "true" ]]; then
                            docker start "$container_id" >/dev/null 2>&1 && started_for_protection+=("$container_id") || true
                        fi
                    done
                fi

                print_info "Running global podman system prune..."
                podman system prune -a --volumes -f
                print_success "Global prune complete."

                if [[ ${#started_for_protection[@]} -gt 0 ]]; then
                    print_info "Stopping temporarily started containers..."
                    for container_id in "${started_for_protection[@]}"; do
                        docker stop "$container_id" >/dev/null 2>&1 || true
                    done
                fi
            fi
        fi
    fi
    print_header_success "Prune complete"
}

nest_set_terminal_title() {
    [[ -n "${TERM:-}" && "$TERM" != "dumb" ]] || return 0
    printf '\033]0;%s\007' "$1" >&2
}

run_nest_mode() {
    local start_dir="${1:-$(pwd)}"
    local include_root=false
    shift || true # Remove first argument

    # Check if first arg is "." to include root directory
    if [[ "$start_dir" == "." ]]; then
        include_root=true
        start_dir="$(pwd)"
    fi
    nest_set_terminal_title "dc-contain: Nest | Scanning $start_dir"

    # Route buildah/podman layer writes to the real filesystem.
    check_build_storage
    configure_build_tmpdir
    # Collect allowed categories from remaining args (--art, --game-dev, etc.)
    local allowed_cats=""
    for arg in "$@"; do
        case "$arg" in
            --game-dev | --art | --data-science | --streaming | --web-dev | --dev-tools)
                allowed_cats+="${arg#--}|"
                ;;
        esac
    done
    allowed_cats="${allowed_cats%|}" # Remove trailing |

    local file1="$start_dir/.devcontainer/nest.json"
    [ -f "$file1" ] && local nest_json="$file1" || local nest_json="$SCRIPT_DIR/../config/containers/nest.json"

    print_header "Nest Mode: Scanning for containers"
    print_kv "Starting from" "$start_dir"
    if [[ -n "$allowed_cats" ]]; then
        print_kv "Filter to categories" "$allowed_cats"
    fi
    if [[ ${#PRIORITY_VALUES[@]} -gt 0 ]]; then
        print_kv "Priority" "${PRIORITY_VALUES[*]}"
    fi
    [[ "$include_root" == true ]] && print_kv "Include root" "yes"
    if [[ ${#EXCLUDE_DIRS[@]} -gt 0 ]]; then
        print_kv "Excluding" "${EXCLUDE_DIRS[*]}"
    fi
    if [[ ${#ONLY_DIRS[@]} -gt 0 ]]; then
        print_kv "Only" "${ONLY_DIRS[*]}"
    fi
    echo ""

    # Check if nest.json exists - use it as source of truth
    if [[ -f "$nest_json" ]]; then
        print_info "Using existing nest.json as source of truth"
        echo ""

        # Extract projects from nest.json using grep/sed
        # Each line: {"path": "...", "type": "...", "category": "..."}
        grep -oP '\{"path"[^}]+\}' "$nest_json" | while read -r project_obj; do
            # Extract values from JSON object
            local path=$(echo "$project_obj" | grep -oP '"path":\s*"\K[^"]+')
            local type=$(echo "$project_obj" | grep -oP '"type":\s*"\K[^"]+')
            local category=$(echo "$project_obj" | grep -oP '"category":\s*"\K[^"]+')

            [[ -z "$path" || -z "$type" || -z "$category" ]] && continue

            # NOTE: --exclude is intentionally NOT applied here. Excluded projects
            # must remain recorded in nest.json; they are skipped at build time only.
            # Filter by allowed categories if specified
            if [[ -n "$allowed_cats" ]]; then
                local match=0
                for allowed in ${allowed_cats//|/ }; do
                    [[ "$category" == "$allowed" ]] && match=1 && break
                done
                [[ $match -eq 0 ]] && continue
            fi

            echo "$path|$type|$category"
        done >"$nest_json.tmp"
    else
        # No nest.json - scan for .devcontainer dirs and extract categories from README.md
        print_info "No nest.json found. Scanning for containers..."
        echo ""

        # Find all .devcontainer dirs and build projects list (exclude .tmp and .bak)
        local find_prune_args=(-name ".tmp" -o -name ".bak" -o -name "*.tmp" -o -name "*.bak")
        for _excl in "${EXCLUDE_DIRS[@]}"; do
            _excl="${_excl%/}"
            find_prune_args+=(-o -name "$_excl")
        done
        find "$start_dir" \( "${find_prune_args[@]}" \) -prune -o -type d -name ".devcontainer" -print 2>/dev/null | sort | while read -r devcontainer_dir; do
            local project_dir="$(dirname "$devcontainer_dir")"
            local rel_path="${project_dir#"$start_dir"/}"
            [[ "$rel_path" == "$project_dir" ]] && rel_path="."

            # Root is handled separately as a dedicated scaffold (see the include_root block after the build loop); never record it as a tracked nest project.
            if [[ "$rel_path" == "." ]]; then
                continue
            fi

            local dcjson="$devcontainer_dir/devcontainer.json"
            [[ ! -f "$dcjson" ]] && continue

            # Extract category from README.md first
            local category="unknown"
            local readme_file="$devcontainer_dir/README.md"
            if [[ -f "$readme_file" ]]; then
                category=$(grep -oP '(?<=^- \*\*Category\*\*: `)[^`]*' "$readme_file" 2>/dev/null | head -1)
                category="${category:-unknown}"
            fi

            # Fallback: try comment in devcontainer.json
            if [[ "$category" == "unknown" ]]; then
                category=$(grep -oiP '//\s*category:\s*\K[a-z0-9-]+' "$dcjson" 2>/dev/null | head -1)
                category="${category:-unknown}"
            fi

            # Filter by allowed categories if specified
            if [[ -n "$allowed_cats" ]]; then
                local match=0
                for allowed in ${allowed_cats//|/ }; do
                    [[ "$category" == "$allowed" ]] && match=1 && break
                done
                [[ $match -eq 0 ]] && continue
            fi

            local type=""
            [[ $(grep -c '"build"' "$dcjson" 2>/dev/null) -gt 0 ]] && type="BASE"
            [[ $(grep -c '"image"' "$dcjson" 2>/dev/null) -gt 0 ]] && type="IMG"
            [[ -z "$type" ]] && continue

            echo "$rel_path|$type|$category"
        done >"$nest_json.tmp"
    fi

    # Handle --regen: delete existing .devcontainer directories (except root)
    if [[ "$NEST_REGEN" == true ]]; then
        print_kv "Regenerate mode" "DELETE existing containers and .devcontainer dirs (keeping root)"
        echo ""
        print_warning "This will DELETE all dev-control containers and .devcontainer directories under $start_dir (except root)"

        # First, delete any matching containers
        local -a all_container_ids
        mapfile -t all_container_ids < <(
            docker ps -q -a --filter "label=devcontainer.local_folder" 2>/dev/null | grep -v "^$" || true
        )

        # Partition containers into those to delete and those kept by --exclude.
        # NOTE: the label key is dotted ("devcontainer.local_folder"), so it must be read with {{index .Config.Labels "..."}} — the {{.Config.Labels.devcontainer.local_folder}} form treats the dots as nested fields and always yields "<no value>".
        local -a container_ids=()
        local -a kept_container_ids=()
        local container_id
        for container_id in "${all_container_ids[@]}"; do
            local folder
            folder=$(docker inspect "$container_id" --format='{{index .Config.Labels "devcontainer.local_folder"}}' 2>/dev/null || echo "")
            if [[ -n "$folder" ]] && { [[ ${#EXCLUDE_DIRS[@]} -gt 0 ]] || [[ ${#ONLY_DIRS[@]} -gt 0 ]]; }; then
                local folder_category
                folder_category=$(nest_category_for_path "$folder" "$start_dir")
            fi
            if [[ -n "$folder" ]] && nest_path_should_preserve "$folder" "$start_dir" "${folder_category:-unknown}"; then
                kept_container_ids+=("$container_id")
            else
                container_ids+=("$container_id")
            fi
        done

        if [[ ${#kept_container_ids[@]} -gt 0 ]]; then
            if [[ ${#ONLY_DIRS[@]} -gt 0 ]]; then
                print_info "Preserving ${#kept_container_ids[@]} container(s) not matched by --only:"
            else
                print_info "Excluding ${#kept_container_ids[@]} container(s) matched by --exclude (kept):"
            fi
            for container_id in "${kept_container_ids[@]}"; do
                local folder
                folder=$(docker inspect "$container_id" --format='{{index .Config.Labels "devcontainer.local_folder"}}' 2>/dev/null || echo "")
                echo "  - ${folder:-unknown} (${container_id:0:12})"
            done
            echo ""
        fi

        if [[ ${#container_ids[@]} -gt 0 ]]; then
            echo ""
            print_info "Found ${#container_ids[@]} dev-control containers to delete:"
            for container_id in "${container_ids[@]}"; do
                local folder
                folder=$(docker inspect "$container_id" --format='{{index .Config.Labels "devcontainer.local_folder"}}' 2>/dev/null || echo "")
                echo "  - ${folder:-unknown} (${container_id:0:12})"
            done
            echo ""

            if confirm "Delete these containers?"; then
                echo ""
                # Volumes belonging to kept (excluded) containers must be preserved even if a soon-to-be-deleted container happens to share them.
                local -a keep_vol_names=()
                for container_id in "${kept_container_ids[@]}"; do
                    mapfile -t -O "${#keep_vol_names[@]}" keep_vol_names < <(
                        docker inspect "$container_id" \
                            --format='{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}}{{"\n"}}{{end}}{{end}}' \
                            2>/dev/null | grep -v "^$" || true
                    )
                done

                # Collect all associated volume names upfront before any removal
                local -a all_vol_names=()
                for container_id in "${container_ids[@]}"; do
                    mapfile -t -O "${#all_vol_names[@]}" all_vol_names < <(
                        docker inspect "$container_id" \
                            --format='{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}}{{"\n"}}{{end}}{{end}}' \
                            2>/dev/null | grep -v "^$" || true
                    )
                done

                for container_id in "${container_ids[@]}"; do
                    print_info "Stopping container ${container_id:0:12}..."
                    docker stop "$container_id" 2>/dev/null || true
                    print_info "Removing container ${container_id:0:12}..."
                    docker rm "$container_id" 2>/dev/null || true
                    print_success "Removed container ${container_id:0:12}"
                done
                echo ""
                print_success "Deleted ${#container_ids[@]} containers"

                # Filter out any volume that a kept container still depends on.
                local -a vols_to_remove=()
                local vol keep_vol is_kept
                for vol in "${all_vol_names[@]}"; do
                    is_kept=false
                    for keep_vol in "${keep_vol_names[@]}"; do
                        [[ "$vol" == "$keep_vol" ]] && {
                            is_kept=true
                            break
                        }
                    done
                    [[ "$is_kept" == false ]] && vols_to_remove+=("$vol")
                done

                # Remove associated volumes in one batch (clears stale postCreateCommandMarker)
                if [[ ${#vols_to_remove[@]} -gt 0 ]]; then
                    print_info "Removing ${#vols_to_remove[@]} associated volume(s)..."
                    docker volume rm "${vols_to_remove[@]}" 2>/dev/null || true
                    print_success "Removed volumes: ${vols_to_remove[*]}"
                fi
                if [[ ${#keep_vol_names[@]} -gt 0 ]]; then
                    print_info "Preserved ${#keep_vol_names[@]} volume(s) for excluded container(s)"
                fi
            else
                print_info "Skipped container deletion"
            fi
        fi

        local -a regen_dirs
        mapfile -t regen_dirs < <(
            find "$start_dir" -type d -name ".devcontainer" 2>/dev/null \
                | grep -v "^$start_dir/.devcontainer$" \
                | grep -vE '/(\.tmp|\.bak)/' \
                | sort
        )

        # Drop only .devcontainer dirs selected for regeneration.
        if { [[ ${#EXCLUDE_DIRS[@]} -gt 0 ]] || [[ ${#ONLY_DIRS[@]} -gt 0 ]]; } && [[ ${#regen_dirs[@]} -gt 0 ]]; then
            local -a filtered_regen_dirs=()
            local _rd
            for _rd in "${regen_dirs[@]}"; do
                local regen_project_dir
                regen_project_dir="$(dirname "$_rd")"
                local regen_category
                regen_category=$(nest_category_for_path "$regen_project_dir" "$start_dir")
                if nest_path_should_preserve "$regen_project_dir" "$start_dir" "$regen_category"; then
                    print_info "Preserving: ${_rd#"$start_dir"/}"
                else
                    filtered_regen_dirs+=("$_rd")
                fi
            done
            regen_dirs=("${filtered_regen_dirs[@]}")
        fi

        if [[ ${#regen_dirs[@]} -eq 0 ]]; then
            print_info "No .devcontainer directories found to delete"
            echo ""
        else
            print_info "Found ${#regen_dirs[@]} .devcontainer directories to delete:"
            local dc_dir
            for dc_dir in "${regen_dirs[@]}"; do
                echo "  - ${dc_dir#"$start_dir"/}"
            done
            echo ""
        fi

        if confirm "Are you ABSOLUTELY sure?"; then
            local count=0
            local dc_dir
            echo ""

            # Temporarily disable set -e for deletion loop (rm might fail on some dirs)
            set +e
            for dc_dir in "${regen_dirs[@]}"; do
                print_info "Deleting: ${dc_dir#"$start_dir"/}"
                rm -rf "$dc_dir"
                if [[ $? -eq 0 ]]; then
                    print_success "Deleted: ${dc_dir#"$start_dir"/}"
                else
                    print_warning "Failed to delete: ${dc_dir#"$start_dir"/}"
                fi
                ((count++))
            done
            set -e

            echo ""
            print_success "Deleted $count .devcontainer directories"
            echo ""
            print_info "Continuing with rebuild of recognised projects..."
            echo ""
        else
            print_info "Aborted"
            rm -f "$nest_json.tmp"
            return 0
        fi
    fi

    echo ""

    # Read results
    if [[ ! -f "$nest_json.tmp" ]] || [[ ! -s "$nest_json.tmp" ]]; then
        print_error "No valid projects detected"
        rm -f "$nest_json.tmp"
        nest_set_terminal_title "dc-contain: Nest | No projects detected"
        return 1
    fi

    # Separate unknown and known categories
    local -a unknown_projects
    local -a known_projects

    while IFS='|' read -r path type category; do
        if [[ "$category" == "unknown" ]]; then
            unknown_projects+=("$path|$type|$category")
        else
            known_projects+=("$path|$type|$category")
        fi
    done <"$nest_json.tmp"

    # Display unknown projects first
    echo ""
    if [[ ${#unknown_projects[@]} -gt 0 ]]; then
        print_header "⚠️  Unknown Category (will NOT be regenerated)"
        echo ""
        local idx=1
        for proj in "${unknown_projects[@]}"; do
            IFS='|' read -r path type category <<<"$proj"
            printf "  ${CYAN}%d.${NC} %-30s ${YELLOW}%s${NC}\n" "$idx" "$path" "$type"
            ((idx++))
        done
        echo ""
        print_section "To regenerate these containers:"
        echo -e "  1. Cd into each project directory"
        echo -e "  2. Run: ${GREEN}containerise.sh --${type,,} --CATEGORY${NC}"
        echo -e "     (where CATEGORY is one of: art, game-dev, data-science, streaming, web-dev, dev-tools)"
        echo -e "  3. Or add them to ${CYAN}$nest_json${NC} manually"
        echo ""
    fi

    # Display recognised projects
    print_header "Recognised Projects (will be regenerated)"
    echo ""

    if [[ ${#known_projects[@]} -eq 0 ]]; then
        print_warning "No recognised category projects found"
        rm -f "$nest_json.tmp"
        nest_set_terminal_title "dc-contain: Nest | No recognised projects"
        return 1
    fi

    # build_projects is the priority-derived execution order.
    # known_projects remains the discovery source for nest.json.
    local -a build_projects
    mapfile -t build_projects < <(nest_priority_build_order "${known_projects[@]}")

    local idx=1
    for proj in "${build_projects[@]}"; do
        IFS='|' read -r path type category <<<"$proj"
        printf "  ${CYAN}%d.${NC} %-30s ${YELLOW}%s${NC} ${GREEN}(%s)${NC}\n" "$idx" "$path" "$type" "$category"
        ((idx++))
    done
    echo ""

    # Save nest.json in discovery order (only known projects).
    # The runtime priority is a one-off build-order overlay, not a nest.json rewrite.
    mkdir -p "$start_dir/.devcontainer"
    {
        echo "{"
        echo "  \"start_dir\": \"$start_dir\","
        echo "  \"detected_at\": \"$(date -Iseconds)\","
        echo "  \"projects\": ["
        local first=true
        for proj in "${known_projects[@]}"; do
            IFS='|' read -r path type category <<<"$proj"
            if [[ "$first" != true ]]; then echo ","; fi
            printf "    {\"path\": \"%s\", \"type\": \"%s\", \"category\": \"%s\"}" "$path" "$type" "$category"
            first=false
        done
        echo ""
        echo "  ]"
        echo "}"
    } >"$nest_json"

    print_success "Saved configuration to $nest_json"
    echo ""

    # ASK FOR CONFIRMATION FOR RECOGNISED PROJECTS
    # Skip if --regen was used (user already confirmed delete operation)
    if [[ "$NEST_REGEN" != true ]]; then
        print_warning "Regenerate ${#known_projects[@]} recognised containers?"
        if ! confirm "Proceed?"; then
            print_info "Aborted - no changes made"
            rm -f "$nest_json.tmp"
            nest_set_terminal_title "dc-contain: Nest | Cancelled"
            return 0
        fi
        echo ""
    else
        # With --regen, auto-proceed after deletion confirmation
        print_info "Auto-proceeding with rebuild of ${#known_projects[@]} containers..."
        echo ""
    fi

    # Prune stale VS Code UID-wrapper images (vsc-*-uid) ONCE here, before any base is built, for both --nest and --nest --regen. The per-build prune in build_base_image() is suppressed during nest via NESTED=true, so this is the single prune for the whole tree. --force only under --regen (which deleted the containers first); plain --nest relies on Podman skipping wrappers still in use by an active container.
    local -a excl_basenames=()
    mapfile -t excl_basenames < <(nest_excluded_project_basenames "$start_dir")

    local -a rmi_force=()
    [[ "$NEST_REGEN" == true ]] && rmi_force=(--force)

    local stale_wrappers=()
    mapfile -t stale_wrappers < <(
        podman images --format "{{.Repository}}" 2>/dev/null \
            | grep "^localhost/vsc-" || true
    )
    if [[ ${#stale_wrappers[@]} -gt 0 ]]; then
        local -a wrappers_to_prune=()
        local wrapper _bn keep_wrapper
        for wrapper in "${stale_wrappers[@]}"; do
            keep_wrapper=false
            for _bn in "${excl_basenames[@]}"; do
                [[ -n "$_bn" && "$wrapper" == "localhost/vsc-$_bn-"* ]] && {
                    keep_wrapper=true
                    break
                }
            done
            if [[ "$keep_wrapper" == true ]]; then
                print_info "Excluding wrapper image (kept): $wrapper"
            else
                wrappers_to_prune+=("$wrapper")
            fi
        done

        if [[ ${#wrappers_to_prune[@]} -gt 0 ]]; then
            print_info "Pruning ${#wrappers_to_prune[@]} stale VS Code UID-wrapper image(s) before rebuild..."
            for wrapper in "${wrappers_to_prune[@]}"; do
                podman rmi "${rmi_force[@]}" "$wrapper" 2>/dev/null || true
            done
            print_success "Pruned. VS Code will rebuild wrappers from new base images."
            echo ""
        fi
    fi

    # Execute builds (only known projects)
    print_header "Building recognised containers"
    echo ""

    local nest_total=0
    local count_proj count_full_path count_path count_type count_category
    for count_proj in "${build_projects[@]}"; do
        IFS='|' read -r count_path count_type count_category <<<"$count_proj"
        count_full_path="$start_dir/$count_path"
        [[ "$count_path" == "." ]] && count_full_path="$start_dir"
        [[ -d "$count_full_path" ]] || continue
        if ! nest_path_should_process "$count_full_path" "$start_dir" "$count_category"; then
            continue
        fi
        nest_total=$((nest_total + 1))
    done
    if [[ "$include_root" == true ]]; then
        if nest_path_should_process "$start_dir" "$start_dir" "dev-tools"; then
            nest_total=$((nest_total + 1))
        fi
    fi
    local nest_index=0

    for proj in "${build_projects[@]}"; do
        IFS='|' read -r path type category <<<"$proj"
        local full_path="$start_dir/$path"
        [[ "$path" == "." ]] && full_path="$start_dir"

        # Verify project directory exists
        [[ ! -d "$full_path" ]] && continue

        # Skip excluded or unselected projects; both remain recorded in nest.json.
        if ! nest_path_should_process "$full_path" "$start_dir" "$category"; then
            if [[ ${#ONLY_DIRS[@]} -gt 0 ]]; then
                print_info "Only filter (kept in nest.json): $path"
            else
                print_info "Excluding (kept in nest.json): $path"
            fi
            continue
        fi

        nest_index=$((nest_index + 1))
        echo ""
        print_info "$type: $path ($category)"
        nest_set_terminal_title "dc-contain: Nest $nest_index/$nest_total | $path | $category"
        (cd "$full_path" && NESTED=true "$SCRIPT_DIR/containerise.sh" --defaults --"${type,,}" --"$category" <<<y)
        nest_set_terminal_title "dc-contain: Nest $nest_index/$nest_total complete | $path"
    done

    # Regenerate the root scaffold
    if [[ "$include_root" == true ]]; then
        if ! nest_path_should_process "$start_dir" "$start_dir" "dev-tools"; then
            echo ""
            print_info "Skipping root scaffold (--exclude or --only)"
        else
            echo ""
            print_info "Root scaffold: $start_dir (dev-tools img)"
            nest_index=$((nest_index + 1))
            nest_set_terminal_title "dc-contain: Nest $nest_index/$nest_total | $start_dir | dev-tools"
            (cd "$start_dir" && NESTED=true "$SCRIPT_DIR/containerise.sh" --defaults --img --dev-tools <<<y)
            nest_set_terminal_title "dc-contain: Nest $nest_index/$nest_total complete | root"
        fi
    fi

    rm -f "$nest_json.tmp"
    echo ""
    nest_set_terminal_title "dc-contain: Nest complete | $nest_index/$nest_total containers"
    print_header_success "Nest Mode Complete"
}

################################################################################
# Main
################################################################################

main() {
    # Parse arguments
    parse_args "$@"

    # Propagate the auto-confirm switch to the shared confirm() helper and to any child containerise.sh invocations spawned during --nest rebuilds.
    if [[ "$ASSUME_YES" == true ]]; then
        export DC_ASSUME_YES=true
    fi

    # Suppress "Emulate Docker CLI using podman" advisory on the host.
    # The VS Code Dev Containers extension probes the Docker socket (docker version, docker buildx version) on the host machine, which triggers this message when podman is emulating the Docker CLI.  The presence of either the system-wide or user-level sentinel file is the documented opt-out mechanism.
    # Only run on the host (not inside a devcontainer) to avoid redundant work.
    if [[ -z "${REMOTE_CONTAINERS:-}" && -z "${CODESPACES:-}" && ! -f /.dockerenv ]]; then
        local _nodocker_sys=/etc/containers/nodocker
        local _nodocker_usr="${XDG_CONFIG_HOME:-$HOME/.config}/containers/nodocker"
        if [[ ! -f "$_nodocker_sys" && ! -f "$_nodocker_usr" ]]; then
            if sudo -n true 2>/dev/null; then
                sudo mkdir -p /etc/containers && sudo touch "$_nodocker_sys"
            else
                mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/containers"
                touch "$_nodocker_usr"
            fi
        fi
    fi

    # Show help if requested
    if [[ "$SHOW_HELP" == true ]]; then
        show_help
        exit 0
    fi

    # Always set project path first
    if [[ -z "$PROJECT_PATH" ]]; then
        PROJECT_PATH="$(pwd)"
    fi

    # Load categories from YAML
    load_categories

    # Handle --nest mode early and exit
    if [[ "$NEST_MODE" == true ]]; then
        run_nest_mode "$PROJECT_PATH" "${CATEGORY_FLAGS[@]}"
        exit 0
    fi

    if [[ "$PRUNE_MODE" == true ]]; then
        run_prune_mode "$PROJECT_PATH"
        exit 0
    fi

    # Handle --bare mode
    if [[ "$BARE_MODE" == true ]]; then
        print_header "Dev-Control Containerisation (Bare Mode)"
        print_info "Setting up minimal devcontainer (custom base image only)"
        # Bare mode: don't require defaults, continue to interactive config
    fi

    # Always load user configuration (GPG, mounts, GitHub user, etc.)
    load_container_config

    # Ensure container name is set from folder if not in config
    if [[ -z "$CFG_CONTAINER_NAME" ]]; then
        CFG_CONTAINER_NAME=$(basename "$PROJECT_PATH")
    fi

    # Check if already in devcontainer
    if is_in_devcontainer; then
        print_warning "Already running inside a devcontainer"
        print_info "This script is meant to be run on the host machine"
        exit 0
    fi

    # Run interactive config unless using --defaults
    if [[ "$USE_DEFAULTS" != true ]]; then
        # Only run full interactive mode if no MODE specified
        if [[ -z "$MODE" ]]; then
            print_header "Dev-Control Containerisation"
            detect_project_path "$PROJECT_PATH"
            load_container_config # Reload if path changed
        fi
        run_interactive_config
    else
        print_info "Using saved defaults from configuration"
    fi

    # Handle MODE-based workflows (--base or --img)
    if [[ -n "$MODE" ]]; then
        if [[ -z "$CATEGORY_FLAG" ]]; then
            print_error "Category required. Use --game-dev, --art, --streaming, etc."
            echo ""
            show_help
            exit 1
        fi

        # Auto-enable NVIDIA for categories that use CUDA
        case "$CATEGORY_FLAG" in
            streaming | data-science | game-dev | art)
                CFG_ENABLE_NVIDIA_DEVICES="true"
                ;;
        esac

        if [[ "$MODE" == "base" ]]; then
            build_base_image "$CATEGORY_FLAG"
            exit 0
        elif [[ "$MODE" == "image" ]]; then
            generate_image_devcontainer "$CATEGORY_FLAG"
            exit 0
        fi
    fi

    # Bare mode requires defaults or will use interactive config
    if [[ "$BARE_MODE" == true ]]; then
        if [[ "$USE_DEFAULTS" != true ]]; then
            print_warning "Bare mode with interactive config not fully supported"
            print_info "Use --defaults flag with --bare for one-shot setup"
            exit 1
        fi
    fi

    # Check/install podman (optional)
    if ! check_podman; then
        if confirm "Install rootless podman?"; then
            install_rootless_podman
        else
            print_warning "Continuing without podman verification"
        fi
    fi

    # Generate devcontainer
    if [[ -d "$PROJECT_PATH/.devcontainer" ]]; then
        if confirm "Devcontainer directory exists. Overwrite?"; then
            generate_devcontainer
        else
            print_info "Keeping existing configuration"
        fi
    else
        generate_devcontainer
    fi

    show_activation_instructions
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
