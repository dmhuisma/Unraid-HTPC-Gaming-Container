# syntax=docker/dockerfile:1.7

ARG FEDORA_VERSION=45
FROM fedora:${FEDORA_VERSION} AS xow-builder

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG XOW_COMMIT=d335d6024f8380f52767a7de67727d9b2f867871

RUN dnf -y --setopt=install_weak_deps=False install gcc-c++ git-core libusb1-devel make \
    && git clone --filter=blob:none --no-checkout https://github.com/medusalix/xow.git /tmp/xow \
    && git -C /tmp/xow fetch --depth 1 origin "${XOW_COMMIT}" \
    && git -C /tmp/xow checkout --detach FETCH_HEAD \
    && make -C /tmp/xow BUILD=RELEASE VERSION="${XOW_COMMIT}" FIRMWARE=/var/lib/xow/xow_dongle.bin \
    && install -D -m 0755 /tmp/xow/xow /out/usr/local/bin/xow \
    && install -D -m 0755 /tmp/xow/firmware.sh /out/usr/local/bin/xow-get-firmware.sh

FROM fedora:${FEDORA_VERSION}

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG FEDORA_VERSION=45
ARG S6_OVERLAY_VERSION=3.2.3.2
ARG S6_OVERLAY_NOARCH_SHA256=5379750ed30a84bbd2e2dd74847ba6b5bd29cd0b2e3ea2ec58049b57eb2eda12
ARG S6_OVERLAY_X86_64_SHA256=e6befcc96a437a3831386ecfc51808c5d3e939dc5fe3c02ae9284599e8aa2408
ARG RPMFUSION_FREE_SHA256=761100efc44f57e16dadec1780582f725028e212593740e955dbc7d5b2de81bb
ARG RPMFUSION_NONFREE_SHA256=04582bbbb8edf54cc5340d807fb57ae44fea2e8c513b1928a9637b518817328e
ARG GAME_DEVICES_UDEV_COMMIT=aaaf684043b33a330630335a3782b02ecf87a52e
ARG SYSTEM_BRIDGE_VERSION=5.6.6
ARG SYSTEM_BRIDGE_RPM_SHA256=d92bdd35bc95621ebcf10b597ab092e3684c8a4f3cc867f452bdc858ddac8f8d

ARG IMAGE_VERSION=dev

LABEL org.opencontainers.image.title="HTPC-Gaming" \
      org.opencontainers.image.description="KDE Plasma Bigscreen and Steam on a physical NVIDIA Wayland display, for Unraid" \
      org.opencontainers.image.source="https://github.com/dmhuisma/Unraid-HTPC-Gaming-Container" \
      org.opencontainers.image.url="https://github.com/dmhuisma/Unraid-HTPC-Gaming-Container" \
      org.opencontainers.image.version="${IMAGE_VERSION}" \
      org.opencontainers.image.base.name="docker.io/library/fedora:${FEDORA_VERSION}"

COPY packages/ /tmp/package-manifests/
COPY --from=xow-builder /out/ /

# install_manifest FILE [DNF_ARGS...] installs the packages listed in FILE.
# The input-remapper sed makes its reader-service pipes /tmp/input-remapper-<user>/
# instead of embedding the home directory path; the grep fails the build if
# upstream changes that line.
RUN dnf -y upgrade --refresh \
    && dnf -y install ca-certificates curl tar xz rpm git \
    && curl --fail --location --retry 3 \
        --output /tmp/rpmfusion-free.rpm \
        "https://download1.rpmfusion.org/free/fedora/rpmfusion-free-release-${FEDORA_VERSION}.noarch.rpm" \
    && curl --fail --location --retry 3 \
        --output /tmp/rpmfusion-nonfree.rpm \
        "https://download1.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${FEDORA_VERSION}.noarch.rpm" \
    && echo "${RPMFUSION_FREE_SHA256}  /tmp/rpmfusion-free.rpm" | sha256sum --check --strict \
    && echo "${RPMFUSION_NONFREE_SHA256}  /tmp/rpmfusion-nonfree.rpm" | sha256sum --check --strict \
    && dnf -y install /tmp/rpmfusion-free.rpm /tmp/rpmfusion-nonfree.rpm \
    && rm -f /tmp/rpmfusion-*.rpm \
    && install_manifest() { \
         manifest=$1; shift; \
         sed -E 's/[[:space:]]*#.*$//; /^[[:space:]]*$/d' "$manifest" \
           | xargs dnf -y --setopt=install_weak_deps=False install "$@"; \
       } \
    && install_manifest /tmp/package-manifests/base.txt \
    && install_manifest /tmp/package-manifests/desktop.txt \
    && install_manifest /tmp/package-manifests/gaming.txt \
    && sed -i 's@input-remapper-{UserUtils.home}@input-remapper-{UserUtils.user}@g' /usr/lib/python*/site-packages/inputremapper/gui/reader_service.py \
    && grep -Fq 'input-remapper-{UserUtils.user}' /usr/lib/python*/site-packages/inputremapper/gui/reader_service.py \
    && install_manifest /tmp/package-manifests/audio.txt \
    && install_manifest /tmp/package-manifests/media.txt --allowerasing \
    && curl --fail --location --retry 3 \
        --output /tmp/system-bridge.rpm \
        "https://github.com/timmo001/system-bridge/releases/download/${SYSTEM_BRIDGE_VERSION}/system-bridge-${SYSTEM_BRIDGE_VERSION}-1.x86_64.rpm" \
    && echo "${SYSTEM_BRIDGE_RPM_SHA256}  /tmp/system-bridge.rpm" | sha256sum --check --strict \
    && dnf -y --setopt=install_weak_deps=False install /tmp/system-bridge.rpm \
    && rm -f /tmp/system-bridge.rpm \
    && flatpak repair --system \
    && rm -f /usr/share/dbus-1/system-services/org.freedesktop.fwupd.service \
    && git clone --filter=blob:none --no-checkout https://codeberg.org/fabiscafe/game-devices-udev.git /tmp/game-devices-udev \
    && git -C /tmp/game-devices-udev fetch --depth 1 origin "${GAME_DEVICES_UDEV_COMMIT}" \
    && git -C /tmp/game-devices-udev checkout --detach FETCH_HEAD \
    && install -m 0644 /tmp/game-devices-udev/src/*.rules /usr/lib/udev/rules.d/ \
    && curl --fail --location --retry 3 \
        --output /tmp/s6-overlay-noarch.tar.xz \
        "https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-noarch.tar.xz" \
    && curl --fail --location --retry 3 \
        --output /tmp/s6-overlay-x86_64.tar.xz \
        "https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-x86_64.tar.xz" \
    && echo "${S6_OVERLAY_NOARCH_SHA256}  /tmp/s6-overlay-noarch.tar.xz" | sha256sum --check --strict \
    && echo "${S6_OVERLAY_X86_64_SHA256}  /tmp/s6-overlay-x86_64.tar.xz" | sha256sum --check --strict \
    && tar -C / -Jxpf /tmp/s6-overlay-noarch.tar.xz \
    && tar -C / -Jxpf /tmp/s6-overlay-x86_64.tar.xz \
    && groupadd --gid 1000 htpc \
    && useradd --uid 1000 --gid 1000 --groups audio,video,input --create-home --shell /bin/bash htpc \
    && printf 'htpc ALL=(ALL) ALL\n' > /etc/sudoers.d/htpc \
    && chmod 0440 /etc/sudoers.d/htpc \
    && printf '[General]\nsystemdBoot=false\n' > /etc/xdg/startkderc \
    && rm -f /etc/machine-id \
    && dnf clean all \
    && rm -rf /var/cache/dnf /tmp/package-manifests /tmp/game-devices-udev /tmp/s6-overlay-*.tar.xz

COPY rootfs/ /

# All persistent state lives under the single /config appdata mount. xow's
# firmware path is compiled in and the console guard's state path is fixed,
# so point both at /config. /home/htpc is bind-mounted from /config/home by
# htpc-init.
RUN rm -rf /var/lib/xow /var/lib/htpc-console \
    && ln -s /config/xow /var/lib/xow \
    && ln -s /config/console /var/lib/htpc-console \
    && chmod 0755 \
      /usr/local/bin/* \
      /usr/local/libexec/htpc-* \
      /etc/s6-overlay/s6-rc.d/*/run \
      /etc/s6-overlay/s6-rc.d/*/finish \
      /etc/s6-overlay/s6-rc.d/*/up \
    && find /etc/s6-overlay/s6-rc.d -type f \( -name type -o -path '*/dependencies.d/*' -o -path '*/contents.d/*' \) -exec chmod 0644 {} +

ENV HOME=/home/htpc \
    USER=htpc \
    LOGNAME=htpc \
    HTPC_MODE=normal \
    SESSION=bigscreen \
    STEAM_PRELOAD=true \
    PRIMARY_DISPLAY= \
    PUID=99 \
    PGID=100 \
    TZ=UTC \
    LANG=en_US.UTF-8 \
    LANGUAGE=en_US:en \
    LC_ALL=en_US.UTF-8 \
    KEYBOARD_LAYOUT=us \
    AUDIO_PCI_ID= \
    AUDIO_SINK= \
    NVIDIA_DRIVER_CAPABILITIES=all \
    KWIN_DRM_DEVICES=/dev/dri/nvidia-card \
    KWIN_RENDER_DEVICE=/dev/dri/nvidia-render \
    S6_CMD_WAIT_FOR_SERVICES_MAXTIME=0 \
    S6_BEHAVIOUR_IF_STAGE2_FAILS=2 \
    S6_VERBOSITY=1

HEALTHCHECK --interval=15s --timeout=10s --start-period=90s --retries=4 \
    CMD ["/usr/local/bin/htpc-healthcheck"]

STOPSIGNAL SIGTERM

ENTRYPOINT ["/init"]
