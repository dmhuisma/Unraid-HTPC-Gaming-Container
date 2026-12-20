# syntax=docker/dockerfile:1.7

ARG FEDORA_VERSION=45
FROM fedora:${FEDORA_VERSION} AS xow-builder

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# xow is built from the tip of its default branch.
RUN dnf -y --setopt=install_weak_deps=False install gcc-c++ git-core libusb1-devel make \
    && git clone --depth 1 https://github.com/medusalix/xow.git /tmp/xow \
    && make -C /tmp/xow BUILD=RELEASE VERSION="$(git -C /tmp/xow rev-parse --short HEAD)" FIRMWARE=/var/lib/xow/xow_dongle.bin \
    && install -D -m 0755 /tmp/xow/xow /out/usr/local/bin/xow \
    && install -D -m 0755 /tmp/xow/firmware.sh /out/usr/local/bin/xow-get-firmware.sh

FROM fedora:${FEDORA_VERSION}

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG FEDORA_VERSION=45
ARG IMAGE_VERSION=dev

LABEL org.opencontainers.image.title="HTPC-Gaming" \
      org.opencontainers.image.description="KDE Plasma Bigscreen and Steam on a physical NVIDIA Wayland display, for Unraid" \
      org.opencontainers.image.source="https://github.com/dmhuisma/Unraid-HTPC-Gaming-Container" \
      org.opencontainers.image.url="https://github.com/dmhuisma/Unraid-HTPC-Gaming-Container" \
      org.opencontainers.image.version="${IMAGE_VERSION}" \
      org.opencontainers.image.base.name="docker.io/library/fedora:${FEDORA_VERSION}"

COPY packages/ /tmp/package-manifests/
COPY --from=xow-builder /out/ /

# Nothing third-party is pinned to a version or checksum; every build takes the
# latest release, so the weekly CI rebuild keeps the image current.
#
# RPM Fusion: its release RPMs carry the keys that verify every later RPM
# Fusion package, so they are checked against RPM Fusion's signing keys from
# Fedora's own (Fedora-signed) distribution-gpg-keys package. The output is
# matched because rpmkeys also exits 0 for an unsigned package.
#
# System Bridge, s6-overlay, game-devices-udev and xow are not in Fedora's
# repos, so their latest GitHub/Codeberg release or default branch is used.
#
# install_manifest FILE [DNF_ARGS...] installs the packages listed in FILE.
# The input-remapper sed makes its reader-service pipes /tmp/input-remapper-<user>/
# instead of embedding the home directory path; the grep fails the build if
# upstream changes that line.
RUN dnf -y upgrade --refresh \
    && dnf -y install ca-certificates curl tar xz rpm git distribution-gpg-keys \
    && for repo in free nonfree; do \
         rpmkeys --import "/usr/share/distribution-gpg-keys/rpmfusion/RPM-GPG-KEY-rpmfusion-${repo}-fedora-${FEDORA_VERSION}" \
         || exit 1; \
         curl --fail --location --retry 3 \
             --output "/tmp/rpmfusion-${repo}.rpm" \
             "https://download1.rpmfusion.org/${repo}/fedora/rpmfusion-${repo}-release-${FEDORA_VERSION}.noarch.rpm" \
         || exit 1; \
         checksig=$(rpmkeys --checksig "/tmp/rpmfusion-${repo}.rpm" 2>&1); \
         echo "$checksig"; \
         [[ $checksig == *'signatures OK'* ]] || exit 1; \
       done \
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
    && system_bridge_url=$(curl --fail --location --retry 3 --silent --show-error \
         https://api.github.com/repos/timmo001/system-bridge/releases/latest \
         | jq -r '[.assets[].browser_download_url | select(endswith(".x86_64.rpm"))][0] // empty') \
    && [[ -n $system_bridge_url ]] \
    && curl --fail --location --retry 3 --output /tmp/system-bridge.rpm "$system_bridge_url" \
    && dnf -y --setopt=install_weak_deps=False install /tmp/system-bridge.rpm \
    && rm -f /tmp/system-bridge.rpm \
    && flatpak repair --system \
    && rm -f /usr/share/dbus-1/system-services/org.freedesktop.fwupd.service \
    && git clone --depth 1 https://codeberg.org/fabiscafe/game-devices-udev.git /tmp/game-devices-udev \
    && install -m 0644 /tmp/game-devices-udev/src/*.rules /usr/lib/udev/rules.d/ \
    && for asset in s6-overlay-noarch.tar.xz s6-overlay-x86_64.tar.xz; do \
         for file in "$asset" "$asset.sha256"; do \
           curl --fail --location --retry 3 --output "/tmp/$file" \
             "https://github.com/just-containers/s6-overlay/releases/latest/download/$file" \
           || exit 1; \
         done; \
         echo "$(cut -d ' ' -f 1 "/tmp/$asset.sha256")  /tmp/$asset" | sha256sum --check --strict || exit 1; \
       done \
    && tar -C / -Jxpf /tmp/s6-overlay-noarch.tar.xz \
    && tar -C / -Jxpf /tmp/s6-overlay-x86_64.tar.xz \
    && groupadd --gid 1000 htpc \
    && useradd --uid 1000 --gid 1000 --groups audio,video,input --create-home --shell /bin/bash htpc \
    && printf 'htpc ALL=(ALL) ALL\n' > /etc/sudoers.d/htpc \
    && chmod 0440 /etc/sudoers.d/htpc \
    && printf '[General]\nsystemdBoot=false\n' > /etc/xdg/startkderc \
    && rm -f /etc/machine-id \
    && dnf clean all \
    && rm -rf /var/cache/dnf /tmp/package-manifests /tmp/game-devices-udev /tmp/s6-overlay-*.tar.xz*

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
