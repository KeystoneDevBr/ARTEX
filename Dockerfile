# syntax=docker/dockerfile:1
ARG TARGETARCH

# ==============================================================================
# Stage 1: Download, validação SHA-256 e extração do Node.js Linux (arm64/amd64)
# ==============================================================================
FROM python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64 AS node-builder
ARG TARGETARCH

ENV DEBIAN_FRONTEND=noninteractive

WORKDIR /tmp/node-src

# Instala curl, ca-certificates e xz-utils apenas neste estágio para baixar,
# validar o SHA-256 conforme TARGETARCH e extrair o tarball sem deixar
# esses pacotes ou arquivos temporários na imagem final.
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    xz-utils \
    && rm -rf /var/lib/apt/lists/* \
    && case "${TARGETARCH}" in \
    arm64) \
    NODE_FILE="node-v26.14.0-linux-arm64.tar.xz" ; \
    NODE_SHA256="99064162db575e6a4cf77a6c34ea278b41d535808078766ec6ebd833915e872b" ;; \
    amd64) \
    NODE_FILE="node-v26.14.0-linux-x64.tar.xz" ; \
    NODE_SHA256="9d71dc178e15eb59247e7acfc863b1ad501d0c8feffbec81ff775d43cfb0e8f1" ;; \
    *) \
    echo "Arquitetura nao suportada: ${TARGETARCH}" && exit 1 ;; \
    esac \
    && curl -fsSL "https://nodejs.org/dist/v26.14.0/${NODE_FILE}" -o "/tmp/node-src/${NODE_FILE}" \
    && echo "${NODE_SHA256}  /tmp/node-src/${NODE_FILE}" | sha256sum -c - \
    && mkdir -p /usr/local/node \
    && tar -C /usr/local/node --strip-components=1 -xJf "/tmp/node-src/${NODE_FILE}" \
    && rm -rf /tmp/node-src

# ==============================================================================
# Stage 2: Imagem final de runtime (apenas o necessário para execução)
# ==============================================================================
FROM python:3.12-slim-bookworm@sha256:44cf1793efa7c7a476bb0f2cff81443f4a072c90c1cb127e2924933daa3e8c64 AS runtime
ARG TARGETARCH

ENV DEBIAN_FRONTEND=noninteractive \
    PATH="/usr/local/node/bin:/usr/local/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin"

# Instala todas as dependências do sistema (incluindo libatomic1 exigida pelo Node 26)
# a partir dos repositórios oficiais do Debian, sem baixar scripts externos.
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    libatomic1 \
    ripgrep \
    curl \
    wget \
    vim \
    git \
    jq \
    unzip \
    xz-utils \
    dnsutils \
    iputils-ping \
    netcat-openbsd \
    inetutils-telnet \
    whois \
    nmap \
    && rm -rf /var/lib/apt/lists/*

# Copia o Node.js / npm já extraído do estágio anterior (sem deixar o .tar.xz na imagem final)
COPY --from=node-builder /usr/local/node /usr/local/node

# Instala globalmente @playwright/mcp, @playwright/cli e playwright, valida o CLI,
# instala o Chromium com dependências do sistema e limpa caches temporários na mesma camada.
RUN npm install -g @playwright/mcp@latest @playwright/cli@latest playwright@latest \
    && playwright-cli --help >/dev/null \
    && playwright install --with-deps chromium \
    && npm cache clean --force \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

WORKDIR /app

# Copia o binário Linux pré-compilado da arquitetura alvo (dist/arm64/artex ou dist/amd64/artex),
# o script de inicialização e as skills do projeto.
COPY dist/${TARGETARCH}/artex /app/artex
COPY start.sh /app/start.sh
COPY skills/ /app/skills/

RUN chmod +x /app/artex /app/start.sh

# Diretório persistente para bancos SQLite e jwt.key
VOLUME ["/app/data"]

EXPOSE 8787 8788

ENTRYPOINT ["/app/start.sh"]
CMD ["-addr", ":8787", "-proxy", ":8788"]