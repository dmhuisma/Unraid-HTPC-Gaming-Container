# Unraid HTPC/Gaming Container

Turn a TV connected to your NVIDIA GPU into a gaming and media desktop.
Use the TV-friendly KDE Bigscreen home screen or switch to the standard KDE Plasma desktop.

This container can run on compatible Linux systems, but it was developed with an **Unraid host** in mind.

Warning: This container was primarily vibe coded.

## Features

- **Gaming:** Steam with Big Picture, Lutris, Wine, and tools for running Windows games with Proton.
- **Gaming tools:** Gamescope, GameMode, MangoHud, Winetricks, Protontricks, and ProtonUp-Qt.
- **Media and desktop:** Firefox, Haruna/MPV, multimedia codecs, and KDE apps for files, documents, and screenshots.
- **Apps:** Discover, Flathub, and FUSE 2/3 support for installing additional software and running AppImages.
- **Home Assistant:** optional System Bridge desktop app for monitoring and controlling the container.
- **Controllers:** wired USB controllers and Xbox Wireless Adapter support, including hot-plugging.
- **Saved data:** persistent settings, saves, installed apps, and a separate games folder.


## Before you start

You need Docker Compose, an NVIDIA GPU with a connected TV or monitor, and the host's NVIDIA driver and Container Toolkit 1.20 or newer. Docker must have an `nvidia-legacy` runtime available for the supplied Compose file.

Turn on the display before starting. Another desktop or VM cannot use the same GPU's display at the same time. Other containers can still use the GPU for compute or transcoding.

## Unraid setup

Run the commands below in the Unraid terminal, from this repository's folder.

### 1. Install the drivers

- **NVIDIA Driver:** install through Unraid's Apps tab.
- **Input driver (`uinput`):** needed for Steam Input and wireless controllers. See the [Uinput plugin](https://ca.unraid.net/apps/uinput-0gfweph1r6pnjl) for installation instructions if it is missing from your host.
- **Sound Driver:** install the [Sound Driver plugin](https://github.com/ich777/unraid-sound-driver) and reboot.

**HDMI audio does not work with the Sound Driver on the Unraid setup used for this container. Use a USB audio device**, such as a USB sound card, DAC, or headset. HDMI still carries the picture to your TV.

### 2. Install the toolkit override

The included [NVIDIA Container Toolkit override plugin](nvidia-container-toolkit-override.plg) supplies version 1.20.0, which was needed because the host's bundled toolkit was too old. Install it once:

```bash
cp nvidia-container-toolkit-override.plg /boot/config/plugins/
installplg /boot/config/plugins/nvidia-container-toolkit-override.plg
```

The plugin reapplies the toolkit when Docker starts and registers **`nvidia-legacy`**, the runtime already selected in `compose.yaml`. Keep that runtime selected; Steam and Proton need it on this setup.

### 3. Enable controllers

```bash
./scripts/setup-controller-host.sh
```

This enables controller support and keeps it enabled after reboot. If an Xbox Wireless Adapter is connected, unplug it and reconnect it after the container starts.

## Configure and start

From the repository folder:

```bash
cp .env.example .env
mkdir -p data/home data/xbox
```

Edit `.env` before starting:

| Setting | What to set |
| --- | --- |
| `NVIDIA_VISIBLE_DEVICES` | Your GPU UUID, shown by `nvidia-smi -L`. |
| `DRM_CARD_PATH`, `DRM_RENDER_PATH` | Your GPU's `-card` and `-render` paths under `/dev/dri/by-path/`. |
| `HTPC_PASSWORD` | A new password for the desktop account, `htpc`. The default is `htpc`. |
| `HOME_PATH`, `XBOX_DATA_PATH` | Folders for settings, saves, apps, and Xbox adapter firmware. |
| `PUID`, `PGID` | File ownership IDs. Defaults `99` and `100` match Unraid's `nobody:users`. |
| `TZ`, `KEYBOARD_LAYOUT` | Your time zone and keyboard layout. |
| `SYSTEM_BRIDGE_TOKEN` | Your System Bridge API token. Leave empty to keep System Bridge disabled. |

The example GPU values belong to the original host; replace them with yours.

In `compose.yaml`, change `/mnt/user/Games/Steam/` to your host's games folder. It appears inside the container as `/mnt/games`. The current Compose file does not use `GAMES_PATH` from `.env`.

```bash
docker compose up -d --build
```

The first build takes time. Once the desktop appears on your TV, open Steam and sign in. Add `/mnt/games` as a library in **Steam > Settings > Storage**.

ProtonUp-Qt installs on first start and needs internet access. If it is missing, restart the container to retry.

## Everyday use

- **Change desktops:** set `SESSION=bigscreen` for the TV interface or `SESSION=plasma` for the standard desktop.
- **Steam at startup:** `STEAM_PRELOAD=true` starts Steam minimized, using Big Picture with Bigscreen or desktop mode with Plasma. Set it to `false` to launch Steam yourself.
- **Choose a display:** leave `PRIMARY_DISPLAY` empty for automatic selection, or set a connector name such as `HDMI-A-1`.
- **Install apps:** use Discover. Use ProtonUp-Qt to add compatibility tools such as GE-Proton.
- **Run AppImages:** make the file executable (`chmod +x Some.AppImage`), then open it or run it from Konsole. The host must provide `/dev/fuse`; `make preflight` checks this.
- **Keep your data:** back up `HOME_PATH`; it holds settings, saves, and installed user apps. Game downloads live in the separate games folder.

Apply `.env` or Compose changes with:

```bash
docker compose up -d --force-recreate
```

Manage host networking, storage, and power from Unraid or your host OS.

## Home Assistant System Bridge

Set `SYSTEM_BRIDGE_TOKEN` in `.env` and recreate the container to start [System Bridge](https://github.com/timmo001/system-bridge):

```dotenv
SYSTEM_BRIDGE_TOKEN=replace-with-your-token
```

```bash
docker compose up -d --force-recreate
```

Because the container uses host networking, System Bridge is available on its default port, `9170`, and advertises itself for Home Assistant discovery. It starts inside the KDE session so its taskbar icon is available, and it is added to KWin's XWayland input allowlist so Home Assistant keyboard and mouse commands reach the Wayland desktop. Its settings and token are stored in `HOME_PATH` with the rest of the desktop account's persistent data.

Leave `SYSTEM_BRIDGE_TOKEN` empty and recreate the container to keep System Bridge from starting. You can check its state with `docker compose exec htpc htpc-status`.

## Audio

For Unraid, connect your USB audio device to the host before starting and select it in KDE's audio settings. Adjust volume from the desktop.

To keep that output selected, open **Konsole** in the desktop and run:

```bash
pactl list short sinks
```

Copy the USB output's name (the second column, usually starting with `alsa_output.usb-`) into `AUDIO_SINK` in `.env`, then recreate the container using the command above.

On other hosts with working HDMI audio, leave `AUDIO_SINK` empty and set `AUDIO_PCI_ID` to the GPU's audio device address for automatic selection.

## Controllers

**Wired USB:** connect the controller to the host with a data-capable USB cable.

**Xbox Wireless Adapter:** install its firmware once and follow the prompts:

```bash
docker compose exec htpc xbox-wireless-setup
```

Reconnect the adapter. Press its pairing button, then hold the controller's pairing button until the Xbox light flashes rapidly. You can also start adapter pairing with:

```bash
docker compose exec htpc xbox-wireless-pair
```

## Stop, restart, and troubleshoot

```bash
docker compose stop                 # Stop
docker compose restart              # Restart
docker compose logs --tail=100 htpc  # Recent logs
docker compose exec htpc htpc-status # Display, audio, and controller status
```

- **No picture:** turn on the TV, check the input and GPU paths, and stop any other desktop or VM using that display.
- **Missing `/dev/nvidia-modeset`:** run `nvidia-modprobe -m` on the host after the NVIDIA driver loads; arrange for it to run after each host reboot.
- **Runtime or Steam graphics errors:** check that the toolkit override is installed and `compose.yaml` uses `runtime: nvidia-legacy`.
- **No sound:** check the USB device, Sound Driver, and selected KDE output. Set `AUDIO_SINK` as above to keep your output selected.
- **Controller missing:** rerun the Unraid controller setup, reconnect the device, and complete firmware setup for the wireless adapter.
- **AppImage will not mount:** run `make preflight` and confirm `/dev/fuse` is available on the host, then rebuild and recreate the container.

### Local console keyboard

Keyboard input to Unraid's local login console is automatically disabled while
KDE runs and restored when the desktop stops. Avoid switching host virtual
terminals while KDE is running. SSH and Unraid's web terminal remain available.

If the local keyboard remains disabled after a forced shutdown, restart the
container or restore it without starting KDE. From Unraid's web terminal or SSH,
run these commands in the project directory:

```bash
docker compose stop htpc
docker compose run --rm --no-deps --entrypoint /usr/local/libexec/htpc-console-guard htpc restore
```

Do not delete the `console-state` volume before recovery is complete. If console
protection prevents the desktop from starting, check `[console-guard]` in the logs.
