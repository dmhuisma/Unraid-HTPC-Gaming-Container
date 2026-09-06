#!/usr/bin/env bash
set -euo pipefail

persistent_config=/boot/config/modprobe.d/htpc-xbox-wireless.conf
runtime_config=/etc/modprobe.d/htpc-xbox-wireless.conf

if [[ -r $persistent_config ]]; then
    install -D -m 0644 "$persistent_config" "$runtime_config"
fi

if [[ -d /sys/module/mt76x2u ]]; then
    mt76_interfaces=()
    mt76_has_other_devices=false
    shopt -s nullglob
    for interface in /sys/bus/usb/drivers/mt76x2u/*:*; do
        interface_name=$(basename "$interface")
        device_name=${interface_name%%:*}
        device=/sys/bus/usb/devices/$device_name
        [[ -r $device/idVendor && -r $device/idProduct ]] || continue
        vendor=$(<"$device/idVendor")
        product=$(<"$device/idProduct")
        case "${vendor}:${product}" in
            045e:02e6|045e:02fe|045e:091e) mt76_interfaces+=("$interface_name") ;;
            *) mt76_has_other_devices=true ;;
        esac
    done
    shopt -u nullglob

    if [[ $mt76_has_other_devices == true ]]; then
        printf 'Cannot unload mt76x2u because a non-Xbox USB device is using it.\n' >&2
        exit 1
    fi

    for interface_name in "${mt76_interfaces[@]}"; do
        printf '%s\n' "$interface_name" > /sys/bus/usb/drivers/mt76x2u/unbind
    done

    if modprobe -r mt76x2u; then
        printf 'Unloaded mt76x2u so it cannot reclaim the Xbox Wireless Adapter.\n'
    else
        printf 'Could not unload mt76x2u; stop its users and rerun this helper.\n' >&2
        exit 1
    fi
fi

for module in uinput xpad; do
    modprobe "$module"
done
