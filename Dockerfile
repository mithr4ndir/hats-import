# syntax=docker/dockerfile:1.7

# Multi-stage Dockerfile for hats-import.
#
# Build targets:
#   --target slim   ->  base deps only (smaller image, recommended default)
#   --target full   ->  adds healpy + fsspec[full] for hipscat conversion
#                       and remote filesystems (S3, GCS, ABFS, etc.)
#
# Build args:
#   PYTHON_VERSION    base python image tag (default: 3.12)
#   VERSION           setuptools_scm version override; CI passes the git tag
#                     so the image carries a real version even without .git
#                     in the build context.
#
# Examples (single-arch, local):
#   docker build --target slim -t hats-import:slim .
#   docker build --target full -t hats-import:full .

ARG PYTHON_VERSION=3.12

# ---- builder base ----------------------------------------------------------
FROM python:${PYTHON_VERSION}-slim-bookworm AS builder-base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_ROOT_USER_ACTION=ignore

# Build deps kept in this stage only; runtime images do not inherit them.
# gcc/g++/cmake are a fallback for source builds when a wheel is unavailable
# for the target arch (e.g. older healpy on linux/arm64).
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        gcc \
        g++ \
        cmake \
        pkg-config \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /build
RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

# setuptools_scm needs either a real .git or a pretend-version. CI passes
# VERSION=<tag>; local builds without .git fall back to 0.0.0+docker.
ARG VERSION=0.0.0+docker
ENV SETUPTOOLS_SCM_PRETEND_VERSION=${VERSION}

COPY pyproject.toml README.md LICENSE MANIFEST.in requirements.txt ./
COPY src/ ./src/

RUN python -m pip install --upgrade pip setuptools wheel

# ---- builder: slim ---------------------------------------------------------
FROM builder-base AS builder-slim
RUN pip install .

# ---- builder: full ---------------------------------------------------------
FROM builder-base AS builder-full
RUN pip install '.[full]'

# ---- runtime base ----------------------------------------------------------
FROM python:${PYTHON_VERSION}-slim-bookworm AS runtime-base

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH" \
    HOME=/home/hats

# Non-root user, fixed uid/gid 1000 for predictable K8s SecurityContext mapping.
RUN groupadd --gid 1000 hats \
 && useradd --uid 1000 --gid hats \
        --create-home --home-dir /home/hats \
        --shell /usr/sbin/nologin hats

WORKDIR /home/hats
USER hats:hats

# Default: print the installed version. Users override via `docker run ...`
# or a Kubernetes Job command/args.
ENTRYPOINT ["python"]
CMD ["-c", "import hats_import; print(f'hats-import {hats_import.__version__}')"]

# ---- final: slim -----------------------------------------------------------
FROM runtime-base AS slim
COPY --from=builder-slim /opt/venv /opt/venv

LABEL org.opencontainers.image.title="hats-import" \
      org.opencontainers.image.description="HATS Import (slim) - generate HATS-partitioned catalogs" \
      org.opencontainers.image.licenses="BSD-3-Clause" \
      org.opencontainers.image.source="https://github.com/astronomy-commons/hats-import" \
      org.opencontainers.image.documentation="https://hats-import.readthedocs.io/" \
      org.opencontainers.image.vendor="LINCC Frameworks"

# ---- final: full -----------------------------------------------------------
FROM runtime-base AS full
COPY --from=builder-full /opt/venv /opt/venv

LABEL org.opencontainers.image.title="hats-import" \
      org.opencontainers.image.description="HATS Import (full) - includes healpy and fsspec[full] for hipscat conversion and remote filesystems" \
      org.opencontainers.image.licenses="BSD-3-Clause" \
      org.opencontainers.image.source="https://github.com/astronomy-commons/hats-import" \
      org.opencontainers.image.documentation="https://hats-import.readthedocs.io/" \
      org.opencontainers.image.vendor="LINCC Frameworks"
