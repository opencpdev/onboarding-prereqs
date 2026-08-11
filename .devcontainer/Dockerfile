# syntax=docker/dockerfile:1
# =============================================================================
# Reproducible dev + test workspace for the `onboarding-prereqs` monorepo
# (openCP). Covers BOTH the Pulumi track and the Terraform/OpenTofu track, plus
# the shared testing/validation tooling (pytest, OPA/Rego, CUE, yamllint).
# Everything the PRDs/Trackers reference is baked in here so no host machine
# gets polluted.
#
# Base: Debian 13 "trixie" (current stable = "latest"). We pin the release
# codename and every tool version below for reproducibility — bump the ARGs to
# upgrade. Handles both linux/amd64 and linux/arm64 (Apple Silicon).
# =============================================================================
FROM debian:trixie-slim

# ---- pinned tool versions (bump to upgrade) --------------------------------
# The `# renovate:` annotation above each ARG is the SINGLE SOURCE OF TRUTH for
# both `task deps:check` (curl+jq) and `task deps:check:full` (Renovate) to
# resolve each tool's upstream + latest version. Keep annotation directly above
# its ARG (no blank line between).
# renovate: datasource=golang-version depName=go
ARG GO_VERSION=1.26.5
# renovate: datasource=github-releases depName=hashicorp/terraform
ARG TERRAFORM_VERSION=1.15.8
# renovate: datasource=github-releases depName=opentofu/opentofu
ARG OPENTOFU_VERSION=1.12.5
# renovate: datasource=github-releases depName=pulumi/pulumi
ARG PULUMI_VERSION=3.256.0
# renovate: datasource=github-releases depName=open-policy-agent/opa
ARG OPA_VERSION=1.19.0
# renovate: datasource=github-releases depName=open-policy-agent/conftest
ARG CONFTEST_VERSION=0.69.0
# renovate: datasource=github-releases depName=cue-lang/cue
ARG CUE_VERSION=0.17.1
# renovate: datasource=github-releases depName=terraform-linters/tflint
ARG TFLINT_VERSION=0.64.0
# renovate: datasource=github-releases depName=mikefarah/yq
ARG YQ_VERSION=4.53.3
# renovate: datasource=github-releases depName=go-task/task
ARG TASK_VERSION=3.52.0
# renovate: datasource=github-releases depName=kubernetes/kubernetes
ARG KUBECTL_VERSION=1.36.3
# renovate: datasource=node-version depName=node
ARG NODE_VERSION=26.7.0
# renovate: datasource=npm depName=renovate
ARG RENOVATE_VERSION=39
# NOTE: DOTNET_VERSION is the .NET SDK version (not the runtime/product version);
# latest .NET 10 LTS SDK as of 2026-07-14 is 10.0.302 (feature band 3xx).
# renovate: datasource=dotnet-version depName=dotnet-sdk
ARG DOTNET_VERSION=10.0.302
# renovate: datasource=pypi depName=ansible
ARG ANSIBLE_VERSION=14.2.0
ARG USERNAME=vscode
ARG USER_UID=1000
ARG USER_GID=1000

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    GOPATH=/home/${USERNAME}/go \
    PATH=/home/${USERNAME}/.local/bin:/opt/venv/bin:/usr/local/go/bin:/usr/local/pulumi:/home/${USERNAME}/go/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

# ---- base OS packages ------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl wget git gnupg lsb-release unzip xz-utils \
      jq make build-essential openssh-client bash-completion less sudo \
      passwd \
      vim \
      zsh \
      python3 python3-venv python3-pip \
 && rm -rf /var/lib/apt/lists/* \
 && git config --system --add safe.directory '*'

# ---- non-root user (devcontainer best practice) ----------------------------
RUN groupadd --gid ${USER_GID} ${USERNAME} \
 && useradd --uid ${USER_UID} --gid ${USER_GID} -m -s /bin/bash ${USERNAME} \
 && echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/${USERNAME} \
 && chmod 0440 /etc/sudoers.d/${USERNAME}

# ---- zsh + Oh My Zsh (mirrors host shell: fino theme, git plugin) ----------
# Reproduces the maintainer's local look & feel inside the container. `fino`
# uses only plain Unicode box/glyph chars (no Nerd Font needed); LANG=C.UTF-8
# above is enough to render them. --unattended skips the interactive chsh, so
# we set the login shell explicitly with usermod.
RUN usermod --shell /usr/bin/zsh ${USERNAME} \
 && su - ${USERNAME} -c 'sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended' \
 && sed -i 's/^ZSH_THEME=.*/ZSH_THEME="fino"/' /home/${USERNAME}/.zshrc \
 && sed -i 's/^plugins=.*/plugins=(git)/' /home/${USERNAME}/.zshrc

# ---- Python dev/test tools (global venv on PATH) ---------------------------
# pytest (Pulumi unit tests), yamllint (YAML lint), pre-commit (hook runner).
RUN python3 -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir --upgrade pip \
 && /opt/venv/bin/pip install --no-cache-dir pytest pyyaml yamllint pre-commit

# ---- Azure CLI (via pip — arch-independent, no apt-repo codename coupling) --
RUN /opt/venv/bin/pip install --no-cache-dir azure-cli

# ---- Go toolchain (for Terratest) ------------------------------------------
RUN ARCH="$(dpkg --print-architecture)" \
 && curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${ARCH}.tar.gz" -o /tmp/go.tgz \
 && tar -C /usr/local -xzf /tmp/go.tgz && rm /tmp/go.tgz

# ---- Terraform + OpenTofu --------------------------------------------------
RUN ARCH="$(dpkg --print-architecture)" \
 && curl -fsSL "https://releases.hashicorp.com/terraform/${TERRAFORM_VERSION}/terraform_${TERRAFORM_VERSION}_linux_${ARCH}.zip" -o /tmp/tf.zip \
 && unzip -q /tmp/tf.zip -d /usr/local/bin && rm /tmp/tf.zip \
 && curl -fsSL "https://github.com/opentofu/opentofu/releases/download/v${OPENTOFU_VERSION}/tofu_${OPENTOFU_VERSION}_linux_${ARCH}.zip" -o /tmp/tofu.zip \
 && unzip -q /tmp/tofu.zip tofu -d /usr/local/bin && rm /tmp/tofu.zip \
 && chmod +x /usr/local/bin/terraform /usr/local/bin/tofu

# ---- tflint ----------------------------------------------------------------
RUN ARCH="$(dpkg --print-architecture)" \
 && curl -fsSL "https://github.com/terraform-linters/tflint/releases/download/v${TFLINT_VERSION}/tflint_linux_${ARCH}.zip" -o /tmp/tflint.zip \
 && unzip -q /tmp/tflint.zip -d /usr/local/bin && rm /tmp/tflint.zip

# ---- Pulumi (tarball extracts to /usr/local/pulumi) ------------------------
RUN ARCH="$(dpkg --print-architecture)"; case "$ARCH" in amd64) PARCH=x64;; arm64) PARCH=arm64;; *) echo "unsupported arch $ARCH" && exit 1;; esac \
 && curl -fsSL "https://get.pulumi.com/releases/sdk/pulumi-v${PULUMI_VERSION}-linux-${PARCH}.tar.gz" -o /tmp/pulumi.tgz \
 && tar -C /usr/local -xzf /tmp/pulumi.tgz && rm /tmp/pulumi.tgz

# ---- OPA (static binary) ---------------------------------------------------
RUN ARCH="$(dpkg --print-architecture)" \
 && curl -fsSL "https://openpolicyagent.org/downloads/v${OPA_VERSION}/opa_linux_${ARCH}_static" -o /usr/local/bin/opa \
 && chmod +x /usr/local/bin/opa

# ---- Conftest (asset uses x86_64 for amd64) --------------------------------
RUN ARCH="$(dpkg --print-architecture)"; case "$ARCH" in amd64) CARCH=x86_64;; arm64) CARCH=arm64;; esac \
 && curl -fsSL "https://github.com/open-policy-agent/conftest/releases/download/v${CONFTEST_VERSION}/conftest_${CONFTEST_VERSION}_Linux_${CARCH}.tar.gz" -o /tmp/conftest.tgz \
 && tar -C /usr/local/bin -xzf /tmp/conftest.tgz conftest && rm /tmp/conftest.tgz

# ---- CUE -------------------------------------------------------------------
RUN ARCH="$(dpkg --print-architecture)" \
 && curl -fsSL "https://github.com/cue-lang/cue/releases/download/v${CUE_VERSION}/cue_v${CUE_VERSION}_linux_${ARCH}.tar.gz" -o /tmp/cue.tgz \
 && tar -C /usr/local/bin -xzf /tmp/cue.tgz cue && rm /tmp/cue.tgz

# ---- yq (mikefarah v4) -----------------------------------------------------
RUN ARCH="$(dpkg --print-architecture)" \
 && curl -fsSL "https://github.com/mikefarah/yq/releases/download/v${YQ_VERSION}/yq_linux_${ARCH}" -o /usr/local/bin/yq \
 && chmod +x /usr/local/bin/yq

# ---- Taskfile (task) -------------------------------------------------------
RUN sh -c "$(curl -fsSL https://taskfile.dev/install.sh)" -- -d -b /usr/local/bin "v${TASK_VERSION}"

# ---- kubectl (for connecting to the private AKS cluster) -------------------
RUN ARCH="$(dpkg --print-architecture)" \
 && curl -fsSL "https://dl.k8s.io/release/v${KUBECTL_VERSION}/bin/linux/${ARCH}/kubectl" -o /usr/local/bin/kubectl \
 && chmod +x /usr/local/bin/kubectl

# ---- Node.js + Renovate CLI (for `task deps:check:full`) -------------------
# Node is required only by the Renovate CLI; it grows the image but powers the
# authoritative all-ecosystem dependency report. `task deps:check` (curl+jq)
# needs none of this.
RUN ARCH="$(dpkg --print-architecture)"; case "$ARCH" in amd64) NARCH=x64;; arm64) NARCH=arm64;; *) echo "unsupported arch $ARCH" && exit 1;; esac \
 && curl -fsSL "https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-${NARCH}.tar.xz" -o /tmp/node.tar.xz \
 && tar -C /usr/local --strip-components=1 -xJf /tmp/node.tar.xz && rm /tmp/node.tar.xz \
 && npm install -g "renovate@${RENOVATE_VERSION}" \
 && npm cache clean --force

# ---- Ansible (redhat.ansible extension) ------------------------------------
RUN /opt/venv/bin/pip install --no-cache-dir "ansible==${ANSIBLE_VERSION}"

# ---- .NET SDK (ms-dotnettools.* extensions; dotnet-install is arch-aware) ---
# Invariant globalization avoids a hard libicu dependency on the slim base.
ENV DOTNET_ROOT=/usr/local/dotnet \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1 \
    DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=1
RUN curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh \
 && bash /tmp/dotnet-install.sh --version "${DOTNET_VERSION}" --install-dir /usr/local/dotnet \
 && rm /tmp/dotnet-install.sh \
 && ln -sf /usr/local/dotnet/dotnet /usr/local/bin/dotnet

USER ${USERNAME}

# ---- Claude Code CLI (native installer; user-local, no root) ----------------
# Installs to /home/${USERNAME}/.local/bin/claude (already on PATH above). This
# bakes the latest version at build time; the devcontainer postStartCommand
# re-runs the installer on every start so it self-updates to latest. Also add
# it to the zsh profile so `claude` resolves in interactive shells regardless
# of how PATH is inherited.
RUN curl -fsSL https://claude.ai/install.sh | bash \
 && echo 'export PATH="$HOME/.local/bin:$PATH"' >> /home/${USERNAME}/.zshrc

WORKDIR /workspaces/onboarding-prereqs
CMD ["zsh"]
