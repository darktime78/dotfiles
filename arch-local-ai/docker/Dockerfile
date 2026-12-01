# Claude Code on a local LLM, with no network access at run time.
#
# The image is built once with network (Arch packages, googletest sources, Claude Code).
# claude-local then runs it with --network none: the only channel out of the container is
# a Unix socket to the local llama.cpp router on the host.
FROM archlinux:latest

# C++ toolchain so Claude Code can build and test inside the container
RUN pacman -Syu --noconfirm --needed \
      base-devel git cmake ninja clang gdb \
      ripgrep fd jq socat curl iproute2 less vim which python \
 && pacman -Scc --noconfirm

# googletest source for CMake FetchContent: projects that download googletest at configure
# time build offline through offline.cmake (CMAKE_TOOLCHAIN_FILE below)
ARG GTEST_VERSION=1.17.0
RUN mkdir -p /opt/offline/src \
 && curl -fsSL "https://github.com/google/googletest/archive/refs/tags/v${GTEST_VERSION}.tar.gz" \
    | tar -xz -C /opt/offline/src \
 && mv "/opt/offline/src/googletest-${GTEST_VERSION}" /opt/offline/src/googletest
COPY offline.cmake /opt/offline/offline.cmake

COPY cpp-report /usr/local/bin/cpp-report
COPY entrypoint.sh /usr/local/bin/claude-entrypoint
RUN chmod 755 /usr/local/bin/cpp-report /usr/local/bin/claude-entrypoint

# Same UID/GID as you on the host: files Claude creates in your project stay yours,
# and the host socket (mode 600) is accessible
ARG UID=1000
ARG GID=1000
RUN groupadd -g "${GID}" dev 2>/dev/null || true \
 && useradd -m -u "${UID}" -g "${GID}" -s /bin/bash claude

USER claude
WORKDIR /home/claude

# Claude Code, native installer. CLAUDE_CODE_VERSION: stable | latest | a version like 2.1.330
ARG CLAUDE_CODE_VERSION=stable
RUN curl -fsSL https://claude.ai/install.sh | bash -s "${CLAUDE_CODE_VERSION}" \
 && /home/claude/.local/bin/claude --version

COPY --chown=${UID}:${GID} settings.json /opt/claude-defaults/settings.json
COPY --chown=${UID}:${GID} claude.json   /opt/claude-defaults/claude.json
RUN cp /opt/claude-defaults/claude.json /home/claude/.claude.json

ENV PATH=/home/claude/.local/bin:/usr/local/bin:/usr/bin \
    CLAUDE_CONFIG_DIR=/home/claude/.claude-config \
    CMAKE_TOOLCHAIN_FILE=/opt/offline/offline.cmake

# The local model, reached through the socket bridge on 127.0.0.1:8080 (see entrypoint.sh)
ENV ANTHROPIC_BASE_URL=http://127.0.0.1:8080 \
    ANTHROPIC_AUTH_TOKEN=local \
    ANTHROPIC_MODEL=qwen-code \
    ANTHROPIC_DEFAULT_OPUS_MODEL=qwen-code \
    ANTHROPIC_DEFAULT_SONNET_MODEL=qwen-code \
    ANTHROPIC_DEFAULT_HAIKU_MODEL=qwen-code \
    CLAUDE_CODE_SUBAGENT_MODEL=qwen-code

# Claude Code assumes 200K for models it doesn't know; compact at the 100K minimum instead
# (the qwen-code preset has 128K) and keep output requests small
ENV CLAUDE_CODE_AUTO_COMPACT_WINDOW=100000 \
    CLAUDE_CODE_MAX_OUTPUT_TOKENS=8192

# Identical system prompt between requests so llama.cpp reuses its prompt cache;
# no pre-release API fields llama.cpp doesn't know
ENV CLAUDE_CODE_ATTRIBUTION_HEADER=0 \
    CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1

# CPU inference reads long prompts slowly: allow 30 minutes per request
ENV API_TIMEOUT_MS=1800000

# Nothing tries to reach the internet (there is no network anyway)
ENV CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
    DISABLE_TELEMETRY=1 \
    DISABLE_ERROR_REPORTING=1 \
    DISABLE_AUTOUPDATER=1 \
    DISABLE_UPDATES=1 \
    CLAUDE_CODE_DISABLE_OFFICIAL_MARKETPLACE_AUTOINSTALL=1

ENTRYPOINT ["/usr/local/bin/claude-entrypoint"]
CMD ["claude"]
