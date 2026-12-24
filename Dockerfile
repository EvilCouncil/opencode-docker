# Stage 1: base OS packages
FROM node:22-slim AS base

RUN apt-get update && \
    apt-get install -y bash git ripgrep curl python3 python3-pip python3-venv gh tmux unzip && \
    ln -sf /usr/bin/python3 /usr/bin/python && \
    rm -rf /var/lib/apt/lists/* && \
    usermod -l opencode -d /home/opencode -m node && \
    groupmod -n opencode node

# Stage 2: install the official Go toolchain (apt's golang-go is too old)
FROM base AS go-installer

ARG GO_VERSION=1.26.5
ARG GO_SHA256=5c2c3b16caefa1d968a94c1daca04a7ca301a496d9b086e17ad77bb81393f053

RUN curl -fsSL -o /tmp/go.tar.gz "https://go.dev/dl/go${GO_VERSION}.linux-amd64.tar.gz" && \
    echo "${GO_SHA256}  /tmp/go.tar.gz" | sha256sum -c - && \
    tar -C /usr/local -xzf /tmp/go.tar.gz && \
    rm /tmp/go.tar.gz

# Stage 3: install npm packages into an isolated prefix
FROM base AS npm-builder

ARG OPENCODE_VERSION=2.6.7
ARG PI_CODING_AGENT_VERSION=1.11.0
ARG PI_SUBAGENTS_VERSION=0.91.0
ARG PI_WEBUI_VERSION=0.12.4

RUN npm install -g --prefix /npm-global \
    @earendil-works/pi-coding-agent@${PI_CODING_AGENT_VERSION} \
    pi-subagents@${PI_SUBAGENTS_VERSION} \
    @firstpick/pi-package-webui@${PI_WEBUI_VERSION} \
    @agentmemory/mcp \
    pyright \
    @modelcontextprotocol/server-filesystem \
    mcp-ripgrep

# Install opencode v2 binary directly (meta-package postinstall unreliable in Docker)
RUN mkdir -p /npm-global/bin && \
    curl -fsSL "https://opencode.ai/files/bin/${OPENCODE_VERSION}/opencode-linux-x64.tar.gz" \
    -o /tmp/opencode.tar.gz && \
    tar -xzf /tmp/opencode.tar.gz -C /tmp && \
    mv /tmp/opencode /npm-global/bin/opencode && \
    chmod 755 /npm-global/bin/opencode && \
    rm -rf /tmp/opencode /tmp/opencode.tar.gz && \
    echo "opencode v${OPENCODE_VERSION} installed: $(/npm-global/bin/opencode --version)" && \
    test "$(/npm-global/bin/opencode --version)" = "opencode v${OPENCODE_VERSION}"

# Stage 4: runtime image
FROM base

ARG TERRAFORM_VERSION=1.16.5
ARG TERRAFORM_SHA256=2bc2fcfff033265c9e02ca0351f01794eb122f62a9b2a49a3294b9e49eaab5e4

COPY --from=npm-builder /npm-global /npm-global
COPY --from=go-installer /usr/local/go /usr/local/go
ENV PATH="/usr/local/go/bin:/npm-global/bin:$PATH"
# OPENCODE_SERVER_PASSWORD (or OPENCODE_PASSWORD / legacy UI_PASSWORD) must be supplied at runtime:
RUN mkdir -p /home/opencode/.config/opencode \
              /home/opencode/.local/share/opencode \
              /workspace && \
    chown -R opencode:opencode /home/opencode /workspace && \
    # Install Terraform
    curl -fsSL -o /tmp/terraform.zip "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_amd64.zip" && \
    echo "${TERRAFORM_SHA256}  /tmp/terraform.zip" | sha256sum -c - && \
    unzip /tmp/terraform.zip -d /tmp && \
    mv /tmp/terraform /usr/local/bin/terraform && \
    chmod +x /usr/local/bin/terraform && \
    rm -rf /tmp/terraform.zip

USER opencode
WORKDIR /workspace

EXPOSE 4096

CMD export OPENCODE_SERVER_USERNAME="${OPENCODE_SERVER_USERNAME:-opencode}" && \
    export OPENCODE_SERVER_PASSWORD="${OPENCODE_SERVER_PASSWORD:-${OPENCODE_PASSWORD:-${UI_PASSWORD:-password}}}" && \
    export OPENCODE_PASSWORD="${OPENCODE_SERVER_PASSWORD}" && \
    exec opencode serve --hostname 0.0.0.0 --port 4096
