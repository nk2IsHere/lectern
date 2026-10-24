# The Linux player's build and unattended runs in a container: Flutter's
# Linux desktop packages, Rust (the native hooks: mixer, decoders, Lua
# compiler), ALSA's headers (cpal), Xvfb and Mesa (llvmpipe, software GL).
# Flutter itself is mounted (MCSM_FLUTTER), not installed.
#   docker build -t mcsm-linux-player apps/mcsm_player/tool/linux
FROM ubuntu:24.04
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libstdc++-12-dev \
    libasound2-dev libudev-dev libasound2-plugins pulseaudio \
    xvfb xauth libgl1-mesa-dri libegl1 libgles2 mesa-utils \
    git curl unzip xz-utils ca-certificates file rsync zsh \
 && rm -rf /var/lib/apt/lists/*
# Rust as CI pins it (.github/workflows/native.yml).
ENV RUSTUP_HOME=/opt/rustup CARGO_HOME=/opt/cargo PATH=/opt/cargo/bin:$PATH
RUN curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain 1.88.0 \
 && chmod -R a+rwX /opt/rustup /opt/cargo \
 && ln -s /opt/rustup /root/.rustup && ln -s /opt/cargo /root/.cargo
# (Flutter runs build hooks with a filtered environment, without RUSTUP_HOME:
# rustup then looks in the user's home.)
# No sound card in a container: ALSA's default device is PulseAudio, whose
# null sink plays nothing but keeps real time, so cpal opens it and the
# mixer runs in a paced device callback as on a desktop. (ALSA's own `null`
# device takes samples as fast as they come: 25 s of play consumed 1,484 s
# of audio.) Start the daemon first: `pulseaudio -D --exit-idle-time=-1`.
RUN printf 'pcm.!default { type pulse }\nctl.!default { type pulse }\n' > /etc/asound.conf
