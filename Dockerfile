# uv comes from PyPI, whose upload times let Dependabot apply its cooldown;
# ghcr.io returns no publication date for the uv image.
FROM public.ecr.aws/ubuntu/ubuntu:26.04@sha256:7087815535cf58d44cf9cfd89b7d24d51ed4b0e267216bae24cccef765598e96 AS uv

RUN apt-get update && apt-get install -y --no-install-recommends \
    python3-venv \
    && rm -rf /var/lib/apt/lists/*

COPY docker/requirements.txt /tmp/requirements.txt
RUN python3 -m venv /opt/uv \
    && /opt/uv/bin/pip install --no-cache-dir --require-hashes --no-deps --only-binary :all: -r /tmp/requirements.txt

FROM public.ecr.aws/ubuntu/ubuntu:26.04@sha256:7087815535cf58d44cf9cfd89b7d24d51ed4b0e267216bae24cccef765598e96

# Amplify required packages: curl, git, openssh, bash
# Plus: libvips for image optimization, python3 for uv
# Plus: libffi-dev for cffi (required by pyvips)
# Plus: libheif-dev and rav1e for AVIF support (AV1 compression)
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    gcc \
    git \
    libffi-dev \
    libheif-dev \
    libheif-plugin-aomdec \
    libheif-plugin-aomenc \
    libheif-plugin-rav1e \
    librav1e0.8 \
    libvips-dev \
    libvips-tools \
    openssh-client \
    pkg-config \
    python3 \
    python3-dev \
    rav1e \
    && rm -rf /var/lib/apt/lists/*

# Copy only the uv binaries, installed from hash-pinned wheels, so pip and the
# venv stay out of the final image.
COPY --from=uv /opt/uv/bin/uv /opt/uv/bin/uvx /usr/local/bin/
