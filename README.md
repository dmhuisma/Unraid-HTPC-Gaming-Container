# HTPC-Gaming for Unraid

Turn a TV connected to your Unraid server's NVIDIA GPU into a gaming and media PC.
Use the TV-friendly KDE Bigscreen home screen or switch to the standard KDE Plasma desktop.

The container was developed for an **Unraid host**. It also runs on other Linux hosts with Docker Compose (see [Other Linux hosts and development](#other-linux-hosts-and-development)).

> This is an AI-assisted project; use it at your own risk. It is validated for Unraid 7.4.0-beta.1. Newer versions are not validated yet.

## Features

- **Gaming:** Steam with Big Picture, Lutris, Wine, and tools for running Windows games with Proton.
- **Gaming tools:** Gamescope, GameMode, MangoHud, Winetricks, Protontricks, and ProtonUp-Qt.
- **Media and desktop:** Firefox, Chromium, Haruna/MPV, multimedia codecs, and KDE apps for files, documents, and screenshots.
- **Apps:** Discover, Flathub, and FUSE 2/3 support for installing more software and running AppImages.
- **Home Assistant:** optional System Bridge desktop app for monitoring and controlling the container.
- **Controllers:** wired USB controllers and Xbox Wireless Adapter support, including hot-plugging.
- **Saved data:** settings, saves and installed apps persist in one appdata folder.

## What you need

- An NVIDIA GPU with a TV or monitor connected and turned on.
- No VM or other desktop using that GPU's display. Other containers can still use the GPU for transcoding or compute.
- For sound: the TV's HDMI audio through the same GPU, or a USB audio device (USB sound card, DAC or headset).

## Host setup

Do this once. The container checks every item at startup and logs a clear `[preflight] ERROR` line with the fix if one is missing.

### 1. NVIDIA driver with modesetting

1. Install **Nvidia Driver** from the Apps tab and reboot.
2. Check that modesetting is on. In the Unraid terminal:

   ```bash
   cat /sys/module/nvidia_drm/parameters/modeset
   ```

   If it prints `N`, enable it and reboot:

   ```bash
   mkdir -p /boot/config/modprobe.d
   echo 'options nvidia_drm modeset=1' > /boot/config/modprobe.d/nvidia-drm.conf
   ```

3. Note the GPU UUID shown under **Settings > Nvidia Driver** (or by `nvidia-smi -L`). You'll paste it into the template.

### 2. NVIDIA Container Toolkit override plugin

Steam's 32-bit games need NVIDIA's 32-bit libraries injected in the toolkit's legacy mode. This plugin registers the **`nvidia-legacy`** Docker runtime that the template uses; the NVIDIA Driver plugin does not provide it. Other containers keep using the normal `nvidia` runtime. If the NVIDIA Driver plugin bundles a toolkit older than 1.20, the plugin also installs 1.20; a newer bundled toolkit is left alone.

In **Plugins > Install Plugin**, paste this URL and click Install:

```
https://raw.githubusercontent.com/dmhuisma/Unraid-HTPC-Gaming-Container/main/nvidia-container-toolkit-override.plg
```

The plugin reapplies itself whenever Docker starts.

### 3. Boot commands: modeset device, controllers and the Xbox Wireless Adapter

1. Install the **Uinput** plugin from the Apps tab (needed for Steam Input and the Xbox Wireless Adapter).
2. Reserve the Xbox Wireless Adapter for the container's driver. Otherwise the kernel's `mt76x2u` Wi-Fi driver claims it. This only affects Microsoft's adapter IDs, not other Wi-Fi adapters:

   ```bash
   mkdir -p /boot/config/modprobe.d
   cat > /boot/config/modprobe.d/htpc-xbox-wireless.conf <<'EOF'
   alias usb:v045Ep02E6d*dc*dsc*dp*ic*isc*ip*in* xow_blacklist
   alias usb:v045Ep02FEd*dc*dsc*dp*ic*isc*ip*in* xow_blacklist
   alias usb:v045Ep091Ed*dc*dsc*dp*ic*isc*ip*in* xow_blacklist
   EOF
   ```

3. Add these lines to the end of `/boot/config/go` (from the web terminal, or with the Config File Editor plugin) so they run at every boot:

   ```bash
   # HTPC-Gaming
   nvidia-modprobe -m
   modprobe uinput
   modprobe xpad
   ```

4. Reboot, or run those three commands once now. If an Xbox Wireless Adapter was already plugged in, also run `modprobe -r mt76x2u` and reconnect the adapter.

If you have a checkout of this repository on the server, `scripts/setup-controller-host.sh` does step 2 and the `modprobe` lines of step 3 for you (add `nvidia-modprobe -m` yourself), and `scripts/host-preflight.sh` checks the whole host.

### 4. Sound (optional)

Unraid before 7.4.1 has no HDMI or USB audio drivers. Unraid 7.4.1 and later include them, but block the HDMI/onboard (HD Audio) driver from loading on its own. The older Sound Driver plugin is no longer maintained. Remove it if it is installed (**Plugins > Installed Plugins**), then in **Plugins > Install Plugin** paste this URL and click Install:

```
https://raw.githubusercontent.com/dmhuisma/Unraid-HTPC-Gaming-Container/main/htpc-sound-driver.plg
```

On Unraid 7.4.1 and later the plugin loads Unraid's own drivers at every boot and builds nothing. On older releases it builds the HDMI/DisplayPort, onboard and USB audio drivers for your Unraid kernel in a temporary Docker container (about a minute, plus a one-time download of roughly 500 MB that is removed afterwards) and loads them at every boot; Docker must be running when you install it. To build anyway on newer releases, for the less common codecs Unraid leaves out (Analog, SigmaTel, VIA, Conexant, Cirrus, CA0132), put `ALWAYS_BUILD=yes` in `/boot/config/plugins/htpc-sound-driver/settings.cfg`.

Unraid OS updates need nothing from you: when an update is staged, the drivers for the new kernel are built before you reboot, unless that release already includes them. If you reboot first, they are built once Docker starts, a few minutes after boot. Restart the container afterwards if it started before sound was ready. `htpc-sound-driver status` in the Unraid terminal shows what is loaded.

## Install

1. Add the template from this repository, [unraid/htpc-gaming.xml](unraid/htpc-gaming.xml), to Unraid. From the Unraid terminal, run:

   ```sh
   wget -O /boot/config/plugins/dockerMan/templates-user/my-HTPC-Gaming.xml \
     https://raw.githubusercontent.com/dmhuisma/Unraid-HTPC-Gaming-Container/main/unraid/htpc-gaming.xml
   ```

   Then go to the **Docker** tab, click **Add Container**, and select **HTPC-Gaming** from the **Template** list.
2. Fill in:

   | Field | What to set |
   | --- | --- |
   | Appdata | Where settings, saves, Steam and apps are stored. Default `/mnt/user/appdata/htpc`. A cache/SSD pool is strongly recommended. |
   | GPU UUID | The UUID from host setup step 1, e.g. `GPU-xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx`. |
   | Desktop password | Password for the `htpc` desktop account (and its `sudo`). |
   | Session | `bigscreen` (TV interface) or `plasma` (standard desktop). |
   | Keyboard layout | e.g. `us`, `gb`, `de`. |

3. Click Apply. The first pull is large. Once the desktop appears on your TV, open Steam and sign in.

ProtonUp-Qt installs on the first start and needs internet access. If it is missing, restart the container to retry.

### Games, ROMs and other shares

The container needs no media shares. To use one, edit the container, click **Add another Path, Port, Variable, Label or Device**, and map for example:

| Host path | Container path | Use |
| --- | --- | --- |
| `/mnt/user/games` | `/mnt/games` | Add in **Steam > Settings > Storage** as a library. |
| `/mnt/user/roms` | `/mnt/roms` | Point emulators or Steam ROM Manager at it. |

Make sure the shares are writable by `nobody:users` (PUID 99 / PGID 100), or change PUID/PGID.

### Network

The template uses **host** networking, so Steam Remote Play/Steam Link discovery and Home Assistant's System Bridge discovery work without configuration.

To give the container its own LAN address instead, set **Network Type** to `br0` (or another custom network) and enter a **Fixed IP address**. Do this if another service on the server already uses ports the desktop needs. For example, Home Assistant's KDE Connect integration running on the same server already takes the KDE Connect ports (1714–1764). With `br0`, the Unraid host itself can only reach the container if **Settings > Docker > Host access to custom networks** is enabled.

## Everyday use

All settings are in the container's template (Docker tab > container icon > Edit). Applying a change recreates the container; your appdata is kept.

- **Change desktops:** set **Session** to `bigscreen` or `plasma`.
- **Steam at startup:** **Steam at startup** = `true` starts Steam minimized (Big Picture with Bigscreen, desktop mode with Plasma).
- **Choose a display:** leave **Primary display** empty for automatic selection, or set a connector name such as `HDMI-A-1`. The connected outputs are listed in the container log as `[gpu] selected ... outputs: ...`.
- **Install apps:** use Discover (Flatpak). Use ProtonUp-Qt to add compatibility tools such as GE-Proton. RPM packages are not kept across updates.
- **Run AppImages:** make the file executable (`chmod +x Some.AppImage`), then open it or run it from Konsole.
- **Back up:** back up the Appdata folder. It holds settings, saves and installed user apps.
- **Saved passwords:** apps keep logins in the KDE Wallet, which opens automatically and has no password of its own. Anyone who can read the Appdata folder can read them, so don't share it over the network.
- **Status:** Docker tab > container icon > **Console**, then run `htpc-status`.
- **Updates:** a new image is built every week and on every change. Unraid shows "update ready" in the Docker tab.

## Home Assistant System Bridge

Set **System Bridge token** (advanced view) to the token Home Assistant uses, then apply. [System Bridge](https://github.com/timmo001/system-bridge) starts inside the KDE session on port `9170` and advertises itself for Home Assistant discovery (with host networking or `br0`). It is allowed through KWin's XWayland input allowlist so Home Assistant keyboard and mouse commands reach the desktop. Its settings live in the appdata home folder.

Leave the token empty to keep System Bridge off.

## Audio

By default the TV's HDMI audio is used: leave **Audio sink** and **Audio PCI device** empty and the selected GPU's HDMI audio device is detected automatically. Adjust volume from the desktop.

To use a USB audio device instead, connect it before starting and select it in KDE's audio settings.

To keep that output selected across restarts, open **Konsole** in the desktop and run:

```bash
pactl list short sinks
```

Copy the USB output's name (second column, usually starting with `alsa_output.usb-`) into **Audio sink** (advanced view) and apply.

## Controllers

**Wired USB:** connect the controller to the server with a data-capable USB cable.

**Xbox Wireless Adapter:** install its firmware once. Open the container's **Console** and run:

```bash
xbox-wireless-setup
```

Follow the prompts, then reconnect the adapter. Press its pairing button, then hold the controller's pairing button until the Xbox light flashes rapidly. You can also start pairing from the Console with `xbox-wireless-pair`.

## Troubleshooting

Check the container log (Docker tab > container icon > Logs). At startup, `[gpu]` shows the GPU and outputs that were detected and `[preflight]` lists each prerequisite. Any `ERROR` line names its fix.

| Symptom | Fix |
| --- | --- |
| Container won't create: `unknown or invalid runtime name: nvidia-legacy` | Install the toolkit override plugin ([Host setup step 2](#2-nvidia-container-toolkit-override-plugin)). |
| `HTPC_PASSWORD is empty` / `/config is not mapped` | Fill in the required template fields. |
| `[gpu] ERROR ... must name the GPU connected to the TV` | Paste one UUID from the list printed in the log into **GPU UUID**. |
| No picture | Turn on the TV, check the input, and stop any VM or desktop using that GPU's display. |
| `/dev/nvidia-modeset is missing` | Run `nvidia-modprobe -m` on the host and add it to `/boot/config/go` ([step 3](#3-boot-commands-modeset-device-controllers-and-the-xbox-wireless-adapter)). |
| `compat32 libraries are missing` / Steam graphics errors | Check the override plugin is installed and Extra Parameters contain `--runtime=nvidia-legacy`. |
| No sound | Check that the HTPC Sound Driver plugin is installed (`htpc-sound-driver status` lists the sound cards), the TV volume or USB device, and KDE's selected output. Restart the container if sound drivers were built after it started. |
| Controller missing | Check the Uinput plugin and boot commands, reconnect the device, and run `xbox-wireless-setup` for the wireless adapter. |

Set **Strict preflight** to `false` only to boot past a failing check while diagnosing.

### Local console keyboard

Keyboard input to Unraid's local login console is disabled while KDE runs and restored when the desktop stops. Avoid switching host virtual terminals while KDE is running. SSH and Unraid's web terminal remain available.

If the local keyboard stays disabled after a forced shutdown, restart the container. Recovery runs on every start. If the desktop itself won't start, set **Mode** to `recovery` (advanced view) and apply: the keyboard is restored and the container stays up without KDE so you can use its Console. Set it back to `normal` afterwards. Don't delete `console/` in the appdata folder before recovery is complete.

## Other Linux hosts and development

The host needs the NVIDIA driver with `nvidia_drm` modesetting, Docker with NVIDIA Container Toolkit 1.20 or newer and an `nvidia-legacy` runtime (`/usr/bin/nvidia-container-runtime.legacy`), plus the `uinput` and `xpad` modules.

```bash
cp .env.example .env    # set HTPC_PASSWORD and NVIDIA_VISIBLE_DEVICES
make preflight          # check the host
make up                 # pull and run the published image
```

To build from this checkout instead:

```bash
make up-dev             # docker compose -f compose.yaml -f compose.build.yaml up -d --build
make validate           # shell, s6, Compose and lint checks
```

Other commands: `make logs`, `make status`, `make shell`, `make down`. Recovery mode is `HTPC_MODE=recovery` in `.env`.

Images are built by GitHub Actions (`.github/workflows/build.yml`) and published as `ghcr.io/dmhuisma/unraid-htpc-gaming-container` with tags `latest`, `fedora45`, `YYYY.MM.DD` and `sha-<commit>`. The Unraid template is [unraid/htpc-gaming.xml](unraid/htpc-gaming.xml).
