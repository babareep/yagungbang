# Yagungbang KBO Hybrid Baseball Sim — Godot 4.7.2 Headless Test & CI Container
FROM ubuntu:24.04

ARG GODOT_VERSION=4.7.2
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    unzip \
    libfontconfig1 \
    libfreetype6 \
    libx11-6 \
    libxcursor1 \
    libxinerama1 \
    libxi6 \
    libxrandr2 \
    && rm -rf /var/lib/apt/lists/*

# Godot 4.7.2 Linux x86_64 공식 바이너리 설치
RUN curl -fSL "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" -o /tmp/godot.zip \
    && unzip /tmp/godot.zip -d /usr/local/bin \
    && mv "/usr/local/bin/Godot_v${GODOT_VERSION}-stable_linux.x86_64" /usr/local/bin/godot \
    && chmod +x /usr/local/bin/godot \
    && rm -f /tmp/godot.zip

WORKDIR /workspace
COPY . /workspace
RUN sed -i 's/\r$//' /workspace/scripts/ci_run_tests.sh && chmod +x /workspace/scripts/ci_run_tests.sh

CMD ["bash", "/workspace/scripts/ci_run_tests.sh", "/workspace"]
