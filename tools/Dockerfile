FROM ubuntu:22.04

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        binutils \
        ca-certificates \
        gcc-aarch64-linux-gnu \
        git \
        make \
        patch \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /work

CMD ["bash"]
