FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    bc \
    bison \
    cpio \
    curl \
    device-tree-compiler \
    dfu-util \
    dosfstools \
    file \
    flex \
    gawk \
    git \
    libgmp-dev \
    libmpc-dev \
    libmpfr-dev \
    libncurses5-dev \
    libssl-dev \
    locales \
    make \
    mtools \
    patch \
    perl \
    python3 \
    python3-setuptools \
    rsync \
    unzip \
    wget \
    xz-utils \
    zip \
    && rm -rf /var/lib/apt/lists/*

RUN locale-gen en_US.UTF-8

ENV LANG=en_US.UTF-8
ENV LC_ALL=en_US.UTF-8

WORKDIR /workspace