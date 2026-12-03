#!/usr/bin/env bash
set -uo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
env_file=${ENV_FILE:-${repo_root}/.env}
compose_env_file=$env_file
failures=0
warnings=0

green='\033[0;32m'
yellow='\033[0;33m'
red='\033[0;31m'
reset='\033[0m'

pass() {
    printf "${green}OK${reset}    %s\n" "$*"
}

warn() {
    printf "${yellow}WARN${reset}  %s\n" "$*" >&2
    warnings=$((warnings + 1))
}

fail() {
    printf "${red}ERROR${reset} %s\n" "$*" >&2
    failures=$((failures + 1))
}

read_env() {
    local key=$1 fallback=$2 value=
    if [[ -r $env_file ]]; then
        value=$(awk -F= -v key="$key" '$1 == key {sub(/^[^=]*=/, ""); print; exit}' "$env_file")
    fi
    printf '%s' "${value:-$fallback}"
}

gpu_uuid=$(read_env NVIDIA_VISIBLE_DEVICES '')
if [[ -z $gpu_uuid || ${gpu_uuid,,} == all ]] && command -v nvidia-smi >/dev/null; then
    mapfile -t all_gpu_uuids < <(nvidia-smi --query-gpu=uuid --format=csv,noheader 2>/dev/null)
    ((${#all_gpu_uuids[@]} == 1)) && gpu_uuid=${all_gpu_uuids[0]}
fi

# Derive the DRM nodes from the GPU's PCI address, as the container does.
gpu_pci=
if [[ -n $gpu_uuid ]] && command -v nvidia-smi >/dev/null; then
    gpu_bus=$(nvidia-smi --query-gpu=pci.bus_id --format=csv,noheader -i "$gpu_uuid" 2>/dev/null | head -n1)
    gpu_bus=${gpu_bus,,}
    [[ $gpu_bus =~ ^[0-9a-f]+:([0-9a-f]{2}:[0-9a-f]{2}\.[0-7])$ ]] \
        && gpu_pci="0000:${BASH_REMATCH[1]}"
fi
drm_card_path=/dev/dri/by-path/pci-${gpu_pci:-unknown}-card
drm_render_path=/dev/dri/by-path/pci-${gpu_pci:-unknown}-render

printf 'HTPC container host preflight\n'
printf 'Configuration: %s\n\n' "$env_file"
if [[ ! -r $compose_env_file ]]; then
    compose_env_file=${repo_root}/.env.example
    warn ".env does not exist yet; using .env.example for Compose validation"
fi


if [[ -r /etc/os-release ]] && grep -q '^ID="\?unraid-os"\?$' /etc/os-release; then
    os_name=$(awk -F= '$1 == "PRETTY_NAME" {gsub(/"/, "", $2); print $2}' /etc/os-release)
    pass "host is ${os_name:-Unraid}"
else
    warn "host does not identify itself as Unraid; the checks still apply to a compatible Linux host"
fi

if command -v docker >/dev/null; then
    pass "Docker is installed: $(docker version --format '{{.Server.Version}}' 2>/dev/null || printf unknown)"
else
    fail "Docker is not installed"
fi

if docker info --format '{{json .Runtimes}}' 2>/dev/null | grep -q '"nvidia"'; then
    pass "Docker has the NVIDIA runtime"
else
    fail "Docker does not expose an NVIDIA runtime"
fi
toolkit_version=$(nvidia-container-cli --version 2>/dev/null | awk -F": " '$1 == "cli-version" {sub(/~.*/, "", $2); print $2; exit}' || true)
minimum_toolkit_version=1.20.0
if [[ -n $toolkit_version ]] && [[ $(printf "%s\n" "$minimum_toolkit_version" "$toolkit_version" | sort -V | head -n1) == "$minimum_toolkit_version" ]]; then
    pass "NVIDIA Container Toolkit ${toolkit_version} meets the ${minimum_toolkit_version} minimum"
else
    fail "NVIDIA Container Toolkit ${toolkit_version:-unknown} is too old; update to ${minimum_toolkit_version} or newer for Fedora graphics and compat32 injection"
fi


if command -v nvidia-smi >/dev/null \
    && nvidia-smi --query-gpu=uuid --format=csv,noheader 2>/dev/null | grep -Fxq "$gpu_uuid"; then
    gpu_name=$(nvidia-smi --query-gpu=name --format=csv,noheader -i "$gpu_uuid" 2>/dev/null | head -n1)
    pass "requested GPU is available: ${gpu_name:-$gpu_uuid}"
else
    fail "GPU ${gpu_uuid} is unavailable; check the UUID and Unraid NVIDIA Driver plugin"
fi

if [[ -r /sys/module/nvidia_drm/parameters/modeset ]] \
    && [[ $(< /sys/module/nvidia_drm/parameters/modeset) == Y ]]; then
    pass "nvidia_drm modesetting is enabled"
else
    fail "nvidia_drm modesetting is disabled"
fi

if [[ -c /dev/nvidia-modeset ]]; then
    pass "/dev/nvidia-modeset is available"
else
    fail "/dev/nvidia-modeset is missing"
    printf "      Run 'nvidia-modprobe -m' after the NVIDIA driver loads and persist it at boot.\n" >&2
fi

if ldconfig -p 2>/dev/null | grep -Fq "libGLX_nvidia.so.0 (libc6)"; then
    pass "host NVIDIA 32-bit compatibility libraries are installed"
else
    fail "host NVIDIA 32-bit compatibility libraries are missing"
fi

runtime_config=/etc/nvidia-container-runtime/config.toml
runtime_mode=$(awk '
    /^\[nvidia-container-runtime\]$/ { in_runtime = 1; next }
    /^\[/ { in_runtime = 0 }
    in_runtime && /^[[:space:]]*mode[[:space:]]*=/ {
        sub(/^[^=]*=[[:space:]]*/, "")
        gsub(/[[:space:]"]/, "")
        print
        exit
    }
' "$runtime_config" 2>/dev/null || true)
if docker info --format '{{json .Runtimes}}' 2>/dev/null | grep -q '"nvidia-legacy"'; then
    pass "Docker has the nvidia-legacy runtime used for compat32 injection"
elif [[ $runtime_mode == legacy ]]; then
    warn "Docker lacks the nvidia-legacy runtime, but the global toolkit mode is legacy; use --runtime=nvidia instead of --runtime=nvidia-legacy"
else
    fail "Docker lacks the nvidia-legacy runtime that Steam needs for 32-bit NVIDIA libraries; install the NVIDIA Container Toolkit override plugin (README, Host setup)"
fi

if [[ -c $drm_card_path ]]; then
    resolved_card=$(basename "$(readlink -f "$drm_card_path")")
    pass "DRM card resolves to ${resolved_card}"
else
    resolved_card=
    fail "DRM card path is missing or not a character device: ${drm_card_path}"
fi

if [[ -c $drm_render_path ]]; then
    pass "DRM render node is available"
else
    fail "DRM render path is missing or not a character device: ${drm_render_path}"
fi

if [[ -n $resolved_card ]]; then
    connected=()
    for status_file in /sys/class/drm/"${resolved_card}"-*/status; do
        [[ -r $status_file ]] || continue
        [[ $(< "$status_file") == connected ]] && connected+=("$(basename "$(dirname "$status_file")")")
    done
    if ((${#connected[@]})); then
        pass "connected display output: ${connected[*]}"
    else
        fail "no display is connected to ${resolved_card}; power on the TV and check HDMI"
    fi

    debug_clients=/sys/kernel/debug/dri/${resolved_card#card}/clients
    if [[ -r $debug_clients ]]; then
        drm_master=$(awk '
            NR == 1 { for (i = 1; i <= NF; i++) if ($i == "master") column = i; next }
            column && $column == "y" { print; exit }
        ' "$debug_clients")
        if [[ -n $drm_master ]]; then
            fail "another process already owns DRM master on ${resolved_card}: ${drm_master}"
        else
            pass "no existing DRM master was reported for ${resolved_card}"
        fi
    else
        warn "DRM client debug data is unavailable; exclusive display ownership will be verified when KWin starts"
    fi
fi

shopt -s nullglob
audio_controls=(/dev/snd/controlC*)
audio_pcm=(/dev/snd/pcmC*)
if ((${#audio_controls[@]} && ${#audio_pcm[@]})); then
    pass "ALSA control and PCM nodes are present"
else
    warn "No sound device is available; install the HTPC Sound Driver plugin for HDMI or USB audio (README, Host setup step 4). Startup can continue."
fi

if [[ -d /dev/input ]]; then
    pass "/dev/input is available"
else
    fail "/dev/input is unavailable"
fi

if [[ -d /dev/bus/usb ]]; then
    pass "/dev/bus/usb is available for the Xbox Wireless Adapter"
else
    fail "/dev/bus/usb is unavailable"
fi

if [[ -c /dev/fuse ]]; then
    pass "/dev/fuse is available for AppImages"
else
    fail "/dev/fuse is unavailable; load the host's fuse kernel module"
fi

if [[ -c /dev/uinput ]]; then
    pass "/dev/uinput is available"
else
    warn "/dev/uinput is absent; see README, Host setup (uinput/xpad/mt76x2u)"
fi

if [[ -d /sys/module/xpad ]]; then
    pass "xpad is loaded for wired Xbox controllers"
else
    warn "xpad is not loaded; see README, Host setup (uinput/xpad/mt76x2u)"
fi

xbox_dongles=0
xbox_dongle_conflicts=0
for usb_device in /sys/bus/usb/devices/*; do
    [[ -r $usb_device/idVendor && -r $usb_device/idProduct ]] || continue
    [[ $(<"$usb_device/idVendor") == 045e ]] || continue
    case "$(<"$usb_device/idProduct")" in
        02e6|02fe|091e) xbox_dongles=$((xbox_dongles + 1)) ;;
        *) continue ;;
    esac

    for interface in "$usb_device":*; do
        [[ -L $interface/driver ]] || continue
        if [[ $(basename "$(readlink -f "$interface/driver")") == mt76x2u ]]; then
            xbox_dongle_conflicts=$((xbox_dongle_conflicts + 1))
        fi
    done
done

if ((xbox_dongles)) && [[ -d /sys/module/mt76x2u ]]; then
    fail "mt76x2u is loaded and can reclaim the Xbox Wireless Adapter; see README, Host setup (uinput/xpad/mt76x2u), then reconnect the adapter"
elif ((xbox_dongle_conflicts)); then
    fail "an Xbox Wireless Adapter is claimed by mt76x2u; see README, Host setup (uinput/xpad/mt76x2u), then reconnect the adapter"
elif ((xbox_dongles)); then
    pass "Xbox Wireless Adapter is free for the container's xow driver"
else
    pass "no Xbox Wireless Adapter is connected; hot-plug is supported"
fi

if [[ $compose_env_file != "$env_file" ]]; then
    warn "skipped the Compose check until .env exists (Unraid template users can ignore this)"
elif command -v docker >/dev/null \
    && docker compose -f "${repo_root}/compose.yaml" --env-file "${compose_env_file}" config --quiet 2>/dev/null; then
    pass "Compose configuration is valid"
else
    fail "Compose configuration is invalid; HTPC_PASSWORD and NVIDIA_VISIBLE_DEVICES are required"
fi

printf '\nResult: %d error(s), %d warning(s)\n' "$failures" "$warnings"
((failures == 0))

