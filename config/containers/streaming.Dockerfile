# ============================================================================
# STREAMING: FFmpeg+NVENC, NGINX-RTMP, SRT, ONNX Runtime GPU, YOLOv8
# ============================================================================
#
# Category-specific layer appended after common.Dockerfile
#
# SPDX-Licence-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2025-2026 xaoscience

# Install the latest stable CUDA Toolkit from the NVIDIA Ubuntu repo
RUN bash -lc 'set -e; if [ -f /etc/os-release ]; then . /etc/os-release; fi; VERSION_ID="${VERSION_ID:-26.04}"; CUDA_REPO_URL="https://developer.download.nvidia.com/compute/cuda/repos/ubuntu${VERSION_ID//.}/x86_64/"; CUDA_PACKAGE="$(curl -fsSL "$CUDA_REPO_URL" 2>/dev/null | grep -oE "cuda-toolkit-[0-9]+-[0-9]+" | LC_ALL=C sort -V | tail -n 1 || echo "cuda-toolkit-13-5")"; [ -n "$CUDA_PACKAGE" ]; CUDA_NVCC_PACKAGE="${CUDA_PACKAGE/cuda-toolkit-/cuda-nvcc-}"; CUDA_LIBRARIES_PACKAGE="${CUDA_PACKAGE/cuda-toolkit-/cuda-libraries-dev-}"; CUDA_CUDART_PACKAGE="${CUDA_PACKAGE/cuda-toolkit-/cuda-cudart-dev-}"; curl -fsSL --retry 5 --retry-delay 10 "${CUDA_REPO_URL}cuda-keyring_1.1-1_all.deb" -o /tmp/cuda-keyring.deb; dpkg -i /tmp/cuda-keyring.deb; rm -f /tmp/cuda-keyring.deb; apt-get update; apt-get install -y --no-install-recommends "$CUDA_PACKAGE" "$CUDA_NVCC_PACKAGE" "$CUDA_LIBRARIES_PACKAGE" "$CUDA_CUDART_PACKAGE"; rm -rf /var/lib/apt/lists/*'

# Install the newest compatible CUDA runtime libraries for the active toolkit release
RUN bash -lc 'set -e; if [ -f /etc/os-release ]; then . /etc/os-release; fi; VERSION_ID="${VERSION_ID:-26.04}"; CUDA_REPO_URL="https://developer.download.nvidia.com/compute/cuda/repos/ubuntu${VERSION_ID//.}/x86_64/"; CUDA_PACKAGE="$(curl -fsSL "$CUDA_REPO_URL" 2>/dev/null | grep -oE "cuda-toolkit-[0-9]+-[0-9]+" | LC_ALL=C sort -V | tail -n 1 || echo "cuda-toolkit-13-5")"; CUDA_VERSION="${CUDA_PACKAGE/cuda-toolkit-/}"; CUDA_RUNTIME_PACKAGES=(); for pkg in cuda-cudart cuda-nvrtc libcublas libcufft libcurand libcusparse libcusolver libnvjitlink; do CUDA_RUNTIME_PACKAGES+=("${pkg}-${CUDA_VERSION}"); done; CUDA_CUDNN_PACKAGE="libcudnn9-cuda-${CUDA_VERSION%%-*}"; apt-get update; apt-get install -y --no-install-recommends "${CUDA_RUNTIME_PACKAGES[@]}" "$CUDA_CUDNN_PACKAGE"; rm -rf /var/lib/apt/lists/*'

ENV PATH=/usr/local/cuda/bin:${PATH} \
    LD_LIBRARY_PATH=/usr/local/cuda/lib64:${LD_LIBRARY_PATH} \
    CUDA_HOME=/usr/local/cuda

# Install FFmpeg build dependencies
RUN apt-get update && apt-get install -y \
    nasm yasm pkg-config gpg dirmngr libmd0 cmake \
    libx264-dev libx265-dev libvpx-dev \
    libfdk-aac-dev libmp3lame-dev libopus-dev \
    libass-dev libfreetype6-dev libvorbis-dev \
    libwebp-dev libaom-dev libdav1d-dev \
    librist-dev libssl-dev libzmq3-dev libsdl2-dev \
    && rm -rf /var/lib/apt/lists/*

# Build SRT from source
RUN SRT_VERSION=$(curl -s https://api.github.com/repos/Haivision/srt/releases/latest | jq -r '.tag_name') \
    && git clone --depth 1 --branch ${SRT_VERSION} https://github.com/Haivision/srt.git /tmp/srt \
    && cd /tmp/srt && cmake -B build -DCMAKE_INSTALL_PREFIX=/usr/local \
    && cmake --build build -j$(nproc) && cmake --install build \
    && cd / && rm -rf /tmp/srt && ldconfig

# Install nv-codec-headers for NVENC/NVDEC
RUN git clone --depth 1 https://github.com/FFmpeg/nv-codec-headers.git /tmp/nv-codec-headers \
    && cd /tmp/nv-codec-headers && make install \
    && rm -rf /tmp/nv-codec-headers

# Build FFmpeg from master with NVENC/NVDEC
RUN git clone --depth 1 https://git.ffmpeg.org/ffmpeg.git /tmp/ffmpeg \
    && cd /tmp/ffmpeg && ./configure \
        --prefix=/usr/local --enable-gpl --enable-nonfree \
        --enable-cuvid --enable-nvenc --enable-nvdec \
        --enable-libx264 --enable-libx265 --enable-libvpx \
        --enable-libfdk-aac --enable-libmp3lame --enable-libopus \
        --enable-libass --enable-libfreetype --enable-libwebp \
        --enable-libaom --enable-libdav1d --enable-libsrt \
        --enable-librist --enable-libzmq \
    && make -j$(nproc) && make install \
    && rm -rf /tmp/ffmpeg && ldconfig

ENV PKG_CONFIG_PATH=/usr/local/lib/pkgconfig:${PKG_CONFIG_PATH}

# Build NGINX with RTMP module
RUN apt-get update && apt-get install -y libpcre2-dev libssl-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/* \
    && git clone --depth 1 https://github.com/arut/nginx-rtmp-module.git /tmp/nginx-rtmp \
    && curl -fsSL https://nginx.org/keys/nginx_signing.key | gpg --import \
    && NGINX_VERSION=$(curl -s https://nginx.org/en/download.html | grep -oP '(?<=nginx-)[0-9]+\.[0-9]+\.[0-9]+(?=\.tar\.gz)' | sort -V | tail -1) \
    && curl -sLO https://nginx.org/download/nginx-${NGINX_VERSION}.tar.gz \
    && tar -xzf nginx-${NGINX_VERSION}.tar.gz -C /tmp && rm nginx-${NGINX_VERSION}.tar.gz \
    && cd /tmp/nginx-${NGINX_VERSION} && ./configure \
        --prefix=/usr/local/nginx \
        --with-http_ssl_module --with-http_v2_module \
        --with-http_realip_module --with-http_stub_status_module \
        --with-stream --with-stream_ssl_module \
        --add-module=/tmp/nginx-rtmp \
    && make -j$(nproc) && make install \
    && rm -rf /tmp/nginx-* \
    && ln -sf /usr/local/nginx/sbin/nginx /usr/local/bin/nginx

# Install streaming utilities
RUN apt-get update && apt-get install -y mediainfo && rm -rf /var/lib/apt/lists/*
RUN apt-get update && apt-get install -y sox libsox-fmt-all && rm -rf /var/lib/apt/lists/*
RUN apt-get update && apt-get install -y v4l-utils && rm -rf /var/lib/apt/lists/*

# Install ONNX Runtime GPU (latest)
RUN NUGET_BASE="https://api.nuget.org/v3-flatcontainer" \
    && GPU_PKG="microsoft.ml.onnxruntime.gpu.linux" \
    && BASE_PKG="microsoft.ml.onnxruntime" \
    && ONNX_VERSION=$(curl -fsSL "${NUGET_BASE}/${GPU_PKG}/index.json" | jq -r '[.versions[] | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))] | last') \
    && curl -fsSL "${NUGET_BASE}/${GPU_PKG}/${ONNX_VERSION}/${GPU_PKG}.${ONNX_VERSION}.nupkg" -o /tmp/ort-gpu.nupkg \
    && curl -fsSL "${NUGET_BASE}/${BASE_PKG}/${ONNX_VERSION}/${BASE_PKG}.${ONNX_VERSION}.nupkg" -o /tmp/ort-base.nupkg \
    && mkdir -p /opt/onnxruntime/include /opt/onnxruntime/lib /tmp/ort-extract \
    && python3 -c "import zipfile; zipfile.ZipFile('/tmp/ort-gpu.nupkg').extractall('/tmp/ort-extract'); zipfile.ZipFile('/tmp/ort-base.nupkg').extractall('/tmp/ort-extract')" \
    && mv /tmp/ort-extract/runtimes/linux-x64/native/* /opt/onnxruntime/lib/ \
    && mv /tmp/ort-extract/build/native/include/* /opt/onnxruntime/include/ \
    && ln -sf /opt/onnxruntime/include/* /usr/local/include/ \
    && ln -sf /opt/onnxruntime/lib/libonnxruntime.so* /usr/local/lib/ \
    && ln -sf /opt/onnxruntime/lib/libonnxruntime_providers_cuda.so /usr/local/lib/ \
    && ln -sf /opt/onnxruntime/lib/libonnxruntime_providers_shared.so /usr/local/lib/ \
    && ldconfig \
    && rm -rf /tmp/ort-gpu.nupkg /tmp/ort-base.nupkg /tmp/ort-extract


ENV ONNXRUNTIME_DIR=/opt/onnxruntime \
    LD_LIBRARY_PATH=/opt/onnxruntime/lib:${LD_LIBRARY_PATH}

# Install yt-dlp
RUN YT_DLP_VERSION=$(curl -s https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest | jq -r '.tag_name') \
    && curl -fsSL "https://github.com/yt-dlp/yt-dlp/releases/download/${YT_DLP_VERSION}/yt-dlp" -o /usr/local/bin/yt-dlp \
    && chmod a+rx /usr/local/bin/yt-dlp

# Install TensorRT
RUN apt-get update \
    && TRT_VER=$(apt-cache search --names-only '^libnvinfer[0-9]+$' | sed -E 's/^libnvinfer([0-9]+).*/\1/' | sort -n | tail -n 1) \
    && apt-get install -y \
        "libnvinfer-lean${TRT_VER}" \
        "libnvinfer-vc-plugin${TRT_VER}" \
        "libnvinfer-dispatch${TRT_VER}" \
        "libnvinfer${TRT_VER}" \
        "libnvonnxparsers${TRT_VER}" \
        libnvinfer-headers-dev \
        bc sqlite3 \
    && rm -rf /var/lib/apt/lists/*

# Install a persistent Ultralytics environment and export the default YOLO model.
# This is deliberately late in the image: only runtime/model changes rebuild
# these layers, while the heavier OS and media-toolchain layers remain cached.
RUN apt-get update && apt-get install -y --no-install-recommends python3-pip python3-venv \
    && python3 -m venv /opt/venvs/ultralytics \
    && /opt/venvs/ultralytics/bin/pip install --no-cache-dir ultralytics onnx onnxslim \
    && mkdir -p /opt/models /opt/ultralytics \
    && cd /opt/models \
    && ULTRALYTICS_HOME=/opt/ultralytics /opt/venvs/ultralytics/bin/python -c "from ultralytics import YOLO; model = YOLO('yolo26n.pt'); model.export(format='onnx', imgsz=640, opset=17, simplify=True)" \
    && chmod 755 /opt/venvs/ultralytics /opt/venvs/ultralytics/bin /opt/models /opt/ultralytics \
    && chmod 755 /opt/venvs/ultralytics/bin/* \
    && chmod 644 /opt/models/yolo26n.* \
    && rm -rf /root/.cache/pip /tmp/yolo-export \
    && apt-get clean && rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*

ENV PATH=/opt/venvs/ultralytics/bin:${PATH} \
    ULTRALYTICS_HOME=/opt/ultralytics

ENV PATH=/usr/local/nginx/sbin:$PATH

# ============================================================================
# Streaming: Create video and render groups for DRI/KMS device access
# ============================================================================

RUN groupadd -f -g 44 video && groupadd -f -g 109 render
