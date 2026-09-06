#!/usr/bin/env bash
set -euo pipefail

repo_root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
persistent_dir=/boot/config/plugins/htpc-controller-support
loader=$persistent_dir/load-modules.sh
loader_command="/bin/bash $loader"
go_file=/boot/config/go

if ((EUID != 0)); then
    printf 'Run this script as root on the Unraid host.\n' >&2
    exit 1
fi

if [[ ! -r /etc/os-release ]] || ! grep -q '^ID="\?unraid-os"\?$' /etc/os-release; then
    printf 'This helper only supports an Unraid host.\n' >&2
    exit 1
fi

install -D -m 0644 \
    "$repo_root/config/modprobe.d/htpc-xbox-wireless.conf" \
    /boot/config/modprobe.d/htpc-xbox-wireless.conf
install -D -m 0755 \
    "$repo_root/scripts/host-load-controller-modules.sh" \
    "$loader"

if [[ ! -e $go_file ]]; then
    install -D -m 0755 /dev/null "$go_file"
    printf '#!/bin/bash\n' >"$go_file"
fi

if grep -Fxq "$loader" "$go_file"; then
    sed -i "\\|^${loader}$|c\\${loader_command}" "$go_file"
elif ! grep -Fxq "$loader_command" "$go_file"; then
    printf '\n# HTPC controller support\n%s\n' "$loader_command" >>"$go_file"
fi

mt76_was_loaded=false
[[ -d /sys/module/mt76x2u ]] && mt76_was_loaded=true

/bin/bash "$loader"

dongle_connected=false
dongle_claimed=false
for device in /sys/bus/usb/devices/*; do
    [[ -r $device/idVendor && -r $device/idProduct ]] || continue
    [[ $(<"$device/idVendor") == 045e ]] || continue
    case "$(<"$device/idProduct")" in
        02e6|02fe|091e) dongle_connected=true ;;
        *) continue ;;
    esac

    for interface in "$device":*; do
        [[ -L $interface/driver ]] || continue
        if [[ $(basename "$(readlink -f "$interface/driver")") == mt76x2u ]]; then
            dongle_claimed=true
        fi
    done
done

printf 'Controller host support installed and enabled for future boots.\n'
if [[ $dongle_claimed == true || $mt76_was_loaded == true ]]; then
    printf 'Unplug and reconnect the Xbox Wireless Adapter so xow can claim it instead of mt76x2u.\n'
elif [[ $dongle_connected == true ]]; then
    printf 'The connected Xbox Wireless Adapter is available to the container.\n'
else
    printf 'Connect the Xbox Wireless Adapter after the rebuilt container has started.\n'
fi
