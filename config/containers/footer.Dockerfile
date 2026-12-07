# ============================================================================
# Common footer: User setup, dev-control (appended to all categories)
# ============================================================================
#
# Expects: CATEGORY variable set by build process
# Creates: Generic category-named user for base image reusability
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

# Note: CATEGORY, CFG_GITHUB_USER, CFG_GITHUB_USER_EMAIL, CFG_GPG_KEY_ID
# are replaced by containerise.sh during generation

# Create user ${CATEGORY} with sudo privileges
RUN if id ubuntu &>/dev/null; then \
        groupmod -n ${CATEGORY} ubuntu && \
        usermod -l ${CATEGORY} -d /home/${CATEGORY} -m ubuntu; \
    else \
        useradd -m -s /bin/bash -u 1000 ${CATEGORY}; \
    fi && \
    usermod -aG sudo ${CATEGORY} && \
    echo "${CATEGORY} ALL=(ALL) NOPASSWD:ALL" >> /etc/sudoers && \
    mkdir -p /home/${CATEGORY}/.config /home/${CATEGORY}/.cache /home/${CATEGORY}/.local/share && \
    touch /home/${CATEGORY}/.hushlogin /home/${CATEGORY}/.bashrc && \
    chmod 755 /home/${CATEGORY} && \
    rm -rf /root/.gnupg /home/${CATEGORY}/.gnupg

# Configure nvm for user shell and GPG_TTY (run as root with explicit path — avoids UID name resolution instability in rootless podman layer snapshots)
RUN echo 'export NVM_DIR="/opt/nvm"' >> /home/${CATEGORY}/.bashrc && \
    echo '[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"' >> /home/${CATEGORY}/.bashrc && \
    echo 'export GPG_TTY=$(tty)' >> /home/${CATEGORY}/.bashrc

USER ${CATEGORY}
WORKDIR /home/${CATEGORY}

# Install dev-control system-wide to /opt
USER root
RUN mkdir -p /opt/dev-control \
    && { wget -q --tries=3 --waitretry=3 -O- \
             https://github.com/XAOSTECH/dev-control/archive/refs/tags/latest.tar.gz \
         || wget -q --tries=3 --waitretry=3 -O- \
             https://github.com/XAOSTECH/dev-control/archive/refs/heads/main.tar.gz; } \
       | tar -xz --strip-components=1 -C /opt/dev-control \
    && test -f /opt/dev-control/scripts/alias-loading.sh \
    && { chmod +x /opt/dev-control/scripts/*.sh /opt/dev-control/lib/*.sh /opt/dev-control/lib/git/*.sh 2>/dev/null || true; } \
    && echo 'export PATH=/opt/dev-control/scripts:$PATH' >> /etc/profile.d/dev-control.sh \
    && chmod 644 /etc/profile.d/dev-control.sh

# Install nvm and Node.js system-wide (required for npx-dependent MCP servers like firecrawl)
ENV NVM_DIR=/opt/nvm
RUN mkdir -p /opt/nvm \
    && curl -s -o- https://raw.githubusercontent.com/nvm-sh/nvm/$(curl -s https://api.github.com/repos/nvm-sh/nvm/releases/latest | grep -o '"tag_name": "[^"]*' | cut -d'"' -f4)/install.sh | bash \
    && bash -c 'source /opt/nvm/nvm.sh && nvm install --lts && nvm alias default lts/* && nvm use default && node_path="$(nvm which default)" && node_dir="$(dirname "$node_path")" && node_prefix="$(dirname "$node_dir")" && ln -sfn "$node_prefix" /opt/nvm/versions/node/default && nvm cache clear' \
    && chmod -R a+rx /opt/nvm

# Dynamically set PATH to latest installed Node version (supports nvm updates without rebuilds)
RUN echo 'export NVM_DIR=/opt/nvm && [ -s "$NVM_DIR/nvm.sh" ] && source "$NVM_DIR/nvm.sh" && export PATH=$(ls -d $NVM_DIR/versions/node/*/bin 2>/dev/null | head -1):$PATH' >> /etc/profile.d/load-nvm.sh \
    && chmod +x /etc/profile.d/load-nvm.sh

ENV PATH=/opt/nvm/versions/node/default/bin:${PATH}

# Pre-create directories to ensure proper permissions and avoid root-owned fallback paths
RUN mkdir -p \
        /home/${CATEGORY}/.vscode-server \
        /home/${CATEGORY}/.bash_backups \
        /home/${CATEGORY}/.gnupg \
        /home/${CATEGORY}/.ssh \
        /home/${CATEGORY}/.cache \
        /home/${CATEGORY}/.config \
        /home/${CATEGORY}/.devcontainer && \
    chmod 777 /home/${CATEGORY}/.vscode-server && \
    chmod 700 /home/${CATEGORY}/.bash_backups && \
    chmod 700 /home/${CATEGORY}/.gnupg && \
    chmod 700 /home/${CATEGORY}/.ssh && \
    chmod 755 /home/${CATEGORY}/.cache && \
    chmod 755 /home/${CATEGORY}/.config && \
    chmod 700 /home/${CATEGORY}/.devcontainer

# Metadata label for container discovery and category identification
LABEL dev-control.category="${CATEGORY}" \
      dev-control.type="base-image" \
      dev-control.source="https://github.com/xaostech/dev-control"

USER ${CATEGORY}

WORKDIR /workspaces

# Reproducible AGNT local-agent integration.
# Use the source-pinned scripts; never rely on a host-only `localhost/dev-agent`
# image that may not exist in a fresh Buildah/Podman/CI build environment.
USER root
RUN mkdir -p /tmp/agnt /usr/local/bin \
    && curl -fsSL --retry 3 --retry-delay 2 \
         https://raw.githubusercontent.com/XAOSTECH/AGNT/7ccfa97b528efc25bdd0db428203e3b55de24fe0/agent.sh \
         -o /tmp/agnt/agent.sh \
    && curl -fsSL --retry 3 --retry-delay 2 \
         https://raw.githubusercontent.com/XAOSTECH/AGNT/7ccfa97b528efc25bdd0db428203e3b55de24fe0/mcp_server.sh \
         -o /tmp/agnt/mcp_server.sh \
    && test -s /tmp/agnt/agent.sh \
    && test -s /tmp/agnt/mcp_server.sh \
    && install -m 0755 /tmp/agnt/agent.sh /usr/local/bin/agent \
    && install -m 0755 /tmp/agnt/mcp_server.sh /usr/local/bin/mcp_server.sh \
    && rm -rf /tmp/agnt

USER ${CATEGORY}
