# Fixes for MacBook 12" 2016 (MacBook9,1 / A1534) on Omarchy 4.6.2

Hardware fixes, configuration drop-ins, and investigation notes for getting the
**12-inch Retina MacBook (Early 2016, `MacBook9,1`)** working cleanly on **Omarchy 4.6.2+**:
keyboard backlight across sleep, suspend & hibernation, internal speakers, and Bluetooth.

## Purpose & Target Hardware

This repository tracks minimal, upgrade-safe fixes specifically for **`MacBook9,1`** on **Omarchy 4**.

| | |
|---|---|
| **Model** | **MacBook9,1** — MacBook (Retina, 12-inch, Early 2016) |
| **Board ID** | `Mac-9AE82516C7C6B903` |
| **CPU** | Intel Core m3-6Y30 (Skylake-Y), 2C/4T |
| **RAM / SSD** | 8 GB · Apple S3X NVMe 256 GB (`106b:2003`) at **`01:00.0`** |
| **GPU** | Intel HD Graphics 515 (`8086:191e`) |
| **Topcase** | Apple SPI `APP000D` via Sunrise Point-LP SPI #1 (`8086:9d2a`) at **`00:1e.3`** (`intel_lpss_pci`) |
| **Wi-Fi** | Broadcom BCM4350 (`14e4:43a3`) at **`02:00.0`** |
| **Camera** | Broadcom 720p FaceTime HD (`14e4:1570`) at **`03:00.0`** |
| **Audio** | Intel Sunrise Point-LP HD Audio (`8086:9d70`) at **`00:1f.3`** · Cirrus Logic CS4208, SSID **`106b:6500`** |
| **Boot ROM** | `529.120.1.0.0` |
| **OS / Kernel** | **Omarchy 4.6.2**, kernel **`7.3.10-5-omarchy`**, limine + UKI, LUKS + btrfs |

> **Not for `MacBook8,1` (Early 2015).** Despite sharing the 12-inch chassis, `MacBook8,1`
> (Broadwell-Y) and `MacBook9,1` (Skylake-Y) differ in PCI bus layout, SPI controller, and audio
> codec SSID:
> - On `MacBook9,1`, `01:00.0` is the **NVMe SSD** (not Wi-Fi) and `02:00.0` is **Wi-Fi**.
> - `MacBook9,1` uses `intel_lpss_pci` at `00:1e.3` — it does **not** need `MacBook8,1`'s
>   `initcall_blacklist=dw_pci_driver_init` workaround.
> - Audio codec SSID is `106b:6500` (vs `106b:6400` on `MacBook8,1`).

## Status on Omarchy 4.6.2

| Subsystem | Status | Notes |
|---|---|---|
| Built-in keyboard & touchpad | 📦 Works out of the box | In-tree `applespi` + `intel_lpss_pci` in initramfs |
| NVMe suspend (`01:00.0`) | 📦 Handled by Omarchy | `omarchy-nvme-suspend-fix.service` sets `d3cold_allowed=0` |
| Wi-Fi (BCM4350) | 📦 Works out of the box | Omarchy sets `options brcmfmac feature_disable=0x82000` (WPA2; 2015 firmware lacks WPA3/SAE) |
| FaceTime HD camera | 📦 Works out of the box | `facetimehd-dkms` + firmware + hibernate unload guard; optional on-demand top-bar toggle via [`omarchy-facetimehd-toggle`](https://github.com/anderskavcic/omarchy-facetimehd-toggle) |
| Suspend (S3 `deep`) | 📦 Works out of the box | Native S3 (`deep`) verified; no `mem_sleep_default=s2idle` needed |
| Bluetooth (`BCM2E7C`) | 📦 Works out of the box | Apple EFI pre-loads `BCM4350C0` build 1532; scanning, pairing & A2DP audio verified (even after S3/S4) |
| **Keyboard backlight (sleep)** | ✅ **Fixed & verified** | [`conf/macbook91-kbd-backlight`](conf/macbook91-kbd-backlight) — verified on S3 suspend & S4 hibernate |
| **Hibernation (S4 `disk`)** | ✅ **Fixed & verified** | [`conf/omarchy-brcmfmac.conf`](conf/omarchy-brcmfmac.conf) + [`conf/10-macbook91-hibernate-shutdown.conf`](conf/10-macbook91-hibernate-shutdown.conf) (`HibernateMode=shutdown`) — verified across full power-off & resume |
| **Internal speakers (CS4208)** | ✅ **Fixed & verified** | `leifliddy/macbook12-audio-driver` DKMS + [`macbook91-jack-switch`](tools/audio/macbook91-jack-switch) (Speakers ↔ Headphones ↔ Bluetooth) + [`52-macbook91-audio-names.conf`](conf/52-macbook91-audio-names.conf) — verified across S3 & S4 |
| **Performance tuning** | ⚡ **Documented & applied** | AC `performance` / battery `balanced`, Hyprland blur/animations off, Chrome GPU rasterization + H.264, optional `lzo-rle` zram |

---

## 1. Keyboard Backlight (Suspend & Hibernate)

### Symptoms & Root Cause

- Live keyboard backlight control works through `/sys/class/leds/spi::kbd_backlight` and
  `omarchy-brightness-keyboard` (bound to `XF86KbdBrightnessUp/Down` and
  `CTRL+XF86MonBrightnessUp/Down`).
- However, the in-tree `applespi` driver registers the backlight LED without
  `LED_CORE_SUSPENDRESUME`, and `applespi_suspend()` only clears the caps-lock LED. Nothing in
  the kernel blanks or restores the keyboard backlight across sleep:
  - Under `s2idle`, the topcase stays powered and the keyboard stays lit throughout suspend.
  - Under `deep` / `hibernate`, brightness is not reliably restored on wake.
- Omarchy 4.6.2 ships an executable `/usr/lib/systemd/system-sleep/keyboard-backlight` hook, but it
  only zeros the LED on `pre` + `hibernate` and never restores it (and ignores `suspend`).

### The Fix

Install [`conf/macbook91-kbd-backlight`](conf/macbook91-kbd-backlight) with mode `0755`, and
remove Omarchy's stock `keyboard-backlight` hook so the two do not race in parallel on hibernate:

```sh
sudo install -m 0755 conf/macbook91-kbd-backlight /usr/lib/systemd/system-sleep/macbook91-kbd-backlight
sudo rm -f /usr/lib/systemd/system-sleep/keyboard-backlight
```

- **No reboot needed** — takes effect on the next suspend or hibernate.
- Restores the brightness level you had before sleep (if it was `0`, it stays `0` on wake).
- Writes only a brightness value; it does **not** unbind or unload `applespi`, so
  wake-on-built-in-keyboard remains intact.

### Verify

```sh
ls -l /usr/lib/systemd/system-sleep/macbook91-kbd-backlight   # must be -rwxr-xr-x (0755)
test ! -e /usr/lib/systemd/system-sleep/keyboard-backlight && echo "stock hook removed"
brightnessctl -d spi::kbd_backlight get                       # verify live reading
```

Then test interactively:
1. Raise keyboard backlight brightness (`F6` or `omarchy-brightness-keyboard up`).
2. Suspend (`systemctl suspend`) — confirm the keyboard backlight turns off during suspend.
3. Wake with the built-in keyboard — confirm the keyboard backlight returns to its previous level.

### Rollback

```sh
sudo rm -f /usr/lib/systemd/system-sleep/macbook91-kbd-backlight
# Optionally restore Omarchy's default hibernate-only hook:
sudo install -m 0755 /usr/share/omarchy/default/systemd/system-sleep/keyboard-backlight /usr/lib/systemd/system-sleep/keyboard-backlight
```

---

## 2. Hibernation (Broadcom Wi-Fi Guard + `HibernateMode=shutdown`)

### Status & Root Cause

- Native **S3 (`deep`) suspend** works out of the box on `MacBook9,1` (unlike `MacBook8,1`, no
  `mem_sleep_default=s2idle` parameter is needed).
- Omarchy 4.6.2 already configures the hibernation plumbing: `/swap/swapfile` (`noauto,pri=0` via
  `omarchy-hibernate-swap.service`), `resume=` / `resume_offset=` in Limine, `HOOKS+=(resume)` in
  initramfs, and the `facetimehd` unload/reload drop-in (`omarchy-facetimehd.conf`).
- **Two things were missing on `MacBook9,1`:**
  1. **Broadcom Wi-Fi unload/reload guard:** Omarchy ships `/usr/bin/omarchy-system-sleep-brcmfmac`
     and `omarchy-brcmfmac-hibernate.conf` to unload `brcmfmac` + `brcmfmac_wcc` before hibernation
     (restoring a hibernate image with `brcmfmac` loaded can hang after LUKS unlock), but upstream
     `fix-brcmfmac-hibernate.sh` currently gates installation to `MacBookPro12,1`.
  2. **Spurious immediate self-wake in ACPI S4 (`platform` mode):** Systemd defaults to
     `HibernateMode=platform` (ACPI S4), where `/proc/acpi/wakeup` keeps `ARPT` (`0000:02:00.0`)
     and `LID0` armed as S4 wake sources. After a long session, unloading `brcmfmac` or closing the
     lid during the image save can immediately wake the MacBook right back out of S4 (looking like
     an immediate reboot into resume). Switching to `HibernateMode=shutdown` puts the machine into
     full ACPI S5 power-off after writing the hibernation image, eliminating spurious self-wakes
     while keeping full session resume on next power-on.

### The Fix

Install [`conf/omarchy-brcmfmac.conf`](conf/omarchy-brcmfmac.conf) into the three hibernating
systemd units and [`conf/10-macbook91-hibernate-shutdown.conf`](conf/10-macbook91-hibernate-shutdown.conf)
into `/etc/systemd/sleep.conf.d/`, then reload systemd:

```sh
for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
  sudo install -Dm644 conf/omarchy-brcmfmac.conf \
    "/etc/systemd/system/$unit.service.d/omarchy-brcmfmac.conf"
done
sudo install -Dm644 conf/10-macbook91-hibernate-shutdown.conf \
  /etc/systemd/sleep.conf.d/10-macbook91-hibernate-shutdown.conf
sudo systemctl daemon-reload
```

- Keeps Omarchy's exact `omarchy-brcmfmac.conf` filename so if a future Omarchy update extends
  `fix-brcmfmac-hibernate.sh` to `MacBook9,1`, it overwrites this file instead of running
  `omarchy-system-sleep-brcmfmac pre` twice (which would clear its state file and skip reload).
- `HibernateMode=shutdown` writes the exact same hibernation image to `/swap/swapfile` and then
  powers the MacBook completely off (S5), preventing `ARPT`/`LID0` self-wakes and standby drain.

### Verify

```sh
# Confirm swapfile offset matches /etc/limine-entry-tool.d/resume.conf
sudo btrfs inspect-internal map-swapfile -r /swap/swapfile
grep resume_offset /etc/limine-entry-tool.d/resume.conf

# Confirm drop-ins and HibernateMode=shutdown are in place
ls -l /etc/systemd/system/systemd-{hibernate,hybrid-sleep,suspend-then-hibernate}.service.d/omarchy-brcmfmac.conf
systemd-analyze cat-config systemd/sleep.conf | grep -vE '^\s*(#|$)'

# Test Wi-Fi unload/reload before hibernating
sudo /usr/bin/omarchy-system-sleep-brcmfmac pre && sudo /usr/bin/omarchy-system-sleep-brcmfmac post

# Full hibernate test (save open work first)
systemctl hibernate
```

After waking and unlocking LUKS, confirm a clean resume in the journal:

```sh
journalctl -b -u systemd-hibernate -u omarchy-hibernate-swap --no-pager
```

### Rollback

```sh
for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
  sudo rm -f "/etc/systemd/system/$unit.service.d/omarchy-brcmfmac.conf"
done
sudo rm -f /etc/systemd/sleep.conf.d/10-macbook91-hibernate-shutdown.conf
sudo systemctl daemon-reload
```

---

## 3. Internal Speakers (Cirrus Logic CS4208)

### Symptoms & Root Cause

- Headphones work out of the box, but the **internal speakers are completely silent**.
- The speakers are driven over a 4-channel digital link (converter `0x0a` → pin `0x1d`) through
  Cirrus Logic CS4208 (`0x10134208`, Subsystem ID **`106b:6500`**). Mainline
  `snd_hda_codec_cs420x` has no quirk for `106b:6500`, so the HDA parser drops pin `0x1d`
  (`speaker_outs=0`) and routes audio only to the headphone jack (`0x10`).

### The Fix

Install [`leifliddy/macbook12-audio-driver`](https://github.com/leifliddy/macbook12-audio-driver)
via DKMS (verified at commit `e204ce5` on kernel `7.3.10-5-omarchy`):

```sh
git clone --depth 1 https://github.com/leifliddy/macbook12-audio-driver.git /tmp/macbook12-audio-driver
cd /tmp/macbook12-audio-driver
sudo ./install.cirrus.driver.sh -i
modinfo snd_hda_codec_cs420x | grep filename   # must point to .../updates/dkms/...
sudo reboot
```

What the installer does:
- Downloads and SHA-256-verifies the matching kernel.org source tarball (cached under
  `/var/cache/macbook12-audio-driver`) for the HD-audio codec headers.
- Builds and installs `snd-hda-codec-cs420x` via DKMS into
  `/usr/lib/modules/<kernel>/updates/dkms/` (which overrides the in-tree module per
  `/usr/lib/depmod.d/search.conf`) and automatically rebuilds on kernel updates.
- Installs `/etc/wireplumber/wireplumber.conf.d/51-macbook-cs4208-softvol.conf` for WirePlumber
  0.5+, enabling software volume (`api.alsa.soft-mixer = true`) and the 4-channel speaker map
  (`[ FL RR RL FR ]`) on `alsa_card.pci-0000_00_1f.3`.
- A **cold reboot** is required after installation so `cs_4208_save_boot_state()` captures the
  clean EFI codec state (used by `cs_4208_resume()` to restore speakers after S3 and S4).
- No `options snd_hda_intel power_save=0` override was needed on `MacBook9,1` (`power_save=10`
  works cleanly with this driver).

### 3-Way Audio Switching (Internal Speakers ↔ Headphones ↔ Bluetooth) & Friendly Labels

Because `51-macbook-cs4208-softvol.conf` pins the card to the 4-channel `analog-surround-40`
profile (which has no `analog-output-headphones` port, while the kernel driver switches ALSA to
2-channel stereo when headphones are plugged in), PipeWire won't automatically switch profiles on
3.5mm plug/unplug or take over cleanly from a connected Bluetooth speaker.

Installing [`tools/audio/macbook91-jack-switch`](tools/audio/macbook91-jack-switch) +
[`tools/audio/macbook91-jack-switch.service`](tools/audio/macbook91-jack-switch.service) and
[`conf/52-macbook91-audio-names.conf`](conf/52-macbook91-audio-names.conf) solves this purely in
user-space (no `sudo` needed):

- **Headphones plugged in:** switches to 2-channel `output:analog-stereo+input:analog-stereo`,
  selects `Headphones`, and takes over from both Internal Speakers and Bluetooth.
- **Headphones unplugged:** debounces `0.3s` (ignores half-inserted plug bounce), switches back to
  4-channel `output:analog-surround-40+input:analog-stereo`, and clears
  `default.configured.audio.sink` so WirePlumber automatically picks Bluetooth A2DP (`1010`) if
  connected or Internal Speakers (`1009`) otherwise. Also re-syncs after S3/S4 wake.
- **Friendly labels:** renames raw `CS4208 Analog` to **Internal Speakers**, **Headphones**, and
  **Internal Microphone** in Omarchy's Audio panel.

```sh
install -Dm755 tools/audio/macbook91-jack-switch ~/.local/bin/macbook91-jack-switch
install -Dm644 tools/audio/macbook91-jack-switch.service ~/.config/systemd/user/macbook91-jack-switch.service
install -Dm644 conf/52-macbook91-audio-names.conf ~/.config/wireplumber/wireplumber.conf.d/52-macbook91-audio-names.conf
systemctl --user daemon-reload
systemctl --user restart wireplumber.service
systemctl --user enable --now macbook91-jack-switch.service
```

> **Note on Bluetooth audio:** Opening Omarchy's top-bar Bluetooth panel starts active BlueZ
> discovery scanning (`adapter.discovering = true`), which briefly pauses A2DP playback on the
> shared single-radio `BCM4350C0` chip until the panel is closed. Use the **Audio** (speaker)
> panel to switch outputs during playback.

### Verify

```sh
modinfo snd_hda_codec_cs420x | grep filename   # .../updates/dkms/snd-hda-codec-cs420x.ko.zst
dkms status | grep macbook12-audio-driver      # installed
grep -A 8 '^Node 0x1d ' /proc/asound/card0/codec#0   # Pin-ctls: 0x40: OUT
systemctl --user is-active macbook91-jack-switch.service   # active
```

Then confirm interactively:
- Play music or a video (not a static sine tone) — internal speakers play and volume keys work.
- Plug/unplug 3.5mm headphones (both with and without a Bluetooth speaker connected) — audio
  switches cleanly across Internal Speakers, Headphones, and Bluetooth.
- `systemctl suspend` and wake — internal speakers still work.
- `systemctl hibernate` and wake — internal speakers still work.

> If internal speakers stay silent even with `Pin-ctls: 0x40: OUT`, check that Apple's EFI
> startup chime is not muted in NVRAM (`SystemAudioVolume`), as Apple firmware on some units
> leaves the speaker amps powered down when muted.

### Rollback

```sh
systemctl --user disable --now macbook91-jack-switch.service
rm -f ~/.local/bin/macbook91-jack-switch \
      ~/.config/systemd/user/macbook91-jack-switch.service \
      ~/.config/wireplumber/wireplumber.conf.d/52-macbook91-audio-names.conf
systemctl --user daemon-reload && systemctl --user restart wireplumber.service
cd /tmp/macbook12-audio-driver   # or re-clone leifliddy/macbook12-audio-driver
sudo ./install.cirrus.driver.sh -u
sudo reboot
```

---

## 4. Optional Cleanup

- **Remove unused `macbook12-spi-driver-dkms`:** Omarchy's installer adds this package, but the
  in-tree `applespi` driver is what actually loads on `MacBook9,1`, leaving the DKMS package
  unbuilt (`added`) and noisy on kernel updates:
  ```sh
  sudo pacman -R macbook12-spi-driver-dkms
  ```
- **Silence escape warning in `omarchy-nvme-suspend-fix.service`:** Omarchy's unit escapes the
  colons (`0000\:01\:00.0`), which triggers a systemd warning on every daemon reload:
  ```sh
  sudo sed -i 's/0000\\:01\\:00\.0/0000:01:00.0/' /etc/systemd/system/omarchy-nvme-suspend-fix.service
  sudo systemctl daemon-reload
  ```

---

## 5. Performance & Battery Tuning (Core m3-6Y30 + HD 515 on 2304×1440)

The `MacBook9,1` is a thin, fanless dual-core laptop (`Core m3-6Y30`, Intel `HD Graphics 515`,
8 GB RAM) driving a sharp 2304×1440 Retina screen. These simple tweaks make everyday browsing
and window switching noticeably snappier while extending battery life.

### Quick setup (one script for system tweaks)

Run [`tools/apply-optimizations.sh`](tools/apply-optimizations.sh) to apply items 4–7 below in
one go (safe, reversible, and leaves Tailscale and 1Password untouched):

```sh
./tools/apply-optimizations.sh
```

### What each tweak does (in plain English)

1. **Smarter CPU power profiles (native Omarchy):**
   Uses full speed when plugged in and a snappy balanced mode on battery, instead of getting
   stuck in `power-saver` (~700 MHz). Omarchy's `thermald` keeps temperatures safe automatically:
   ```sh
   omarchy powerprofiles set ac performance
   omarchy powerprofiles set battery balanced
   omarchy powerprofiles set autodetect
   ```

2. **Turn off Hyprland blur, shadows, and animations (native Omarchy):**
   Blurring 3.3 million Retina pixels on every redraw is heavy work for the small HD 515 GPU.
   Turning off decorative effects makes window switching instant:
   ```sh
   omarchy toggle animations off
   ```
   *(Turn back on anytime with `omarchy toggle animations on`.)*

3. **Faster Chrome scrolling & smoother YouTube on Skylake:**
   Omarchy already runs Chrome natively on Wayland with Intel video acceleration. Adding three
   lines to `~/.config/chrome-flags.conf` (then restarting Chrome) lets the GPU draw page tiles
   faster:
   ```
   --enable-gpu-rasterization
   --enable-zero-copy
   --ignore-gpu-blocklist
   ```
   - **YouTube / web video:** This 2016 Intel GPU decodes **H.264** video in hardware, not modern
     AV1/VP9 (which forces the small CPU to do all the work). Install the **enhanced-h264ify**
     Chrome extension and block **AV1** and **VP9** (and optionally 60fps) for cool, smooth video.
   - **Memory Saver:** Omarchy 4.6.2 already enables Chrome Memory Saver (`Balanced`) via
     `/etc/opt/chrome/policies/managed/omarchy-low-memory.json` (`MemorySaverModeSavings: 1`,
     which greys out the UI toggle). Change `1` to `2` if you want even more aggressive tab
     sleeping.

4. **Faster compressed RAM swap (`lzo-rle` zram):**
   When 8 GB of RAM fills up, Linux compresses inactive app memory in RAM ("zram") instead of
   writing to the SSD. Omarchy's low-memory default uses `zstd` compression, which is thorough
   but CPU-heavy on a dual-core m3. [`conf/96-macbook91-zram.conf`](conf/96-macbook91-zram.conf)
   switches compression to **`lzo-rle`**, which is several times faster when switching back to
   sleeping tabs *(takes effect on next reboot)*.

5. **On-demand FaceTime HD camera + PCI low-power sleep (~0.8–1.5 W battery saved):**
   Normally the webcam driver (`facetimehd`) stays loaded and keeps the camera chip fully awake
   (`D0` power state) 100% of the time — even when no app is using the camera.
   - [`conf/macbook91-facetimehd-ondemand.conf`](conf/macbook91-facetimehd-ondemand.conf) stops
     the camera driver from auto-loading at boot.
   - [`conf/99-zz-macbook91-camera-pm.rules`](conf/99-zz-macbook91-camera-pm.rules) tells Linux
     to put the idle camera chip into **`D3` low-power sleep** (`power/control=auto`) whenever
     the driver is unloaded.
   - [`tools/macbook91-camera`](tools/macbook91-camera) lets you turn the camera on before a
     call and back off afterwards:
     ```sh
     macbook91-camera on       # load camera before a video call
     macbook91-camera off      # unload and put camera back to sleep
     macbook91-camera status   # check whether loaded and its power state
     ```
   - **Optional top-bar toggle plugin:** [`omarchy-facetimehd-toggle`](https://github.com/anderskavcic/omarchy-facetimehd-toggle)
     adds a one-click, passwordless Omarchy top-bar toggle widget directly to the right of the
     Clock (`centerEnd`) with a dimmed slashed camera icon when off and a lit camera icon when on.
     It auto-detects PCI `14e4:1570`, so the same standalone repo works on `MacBook9,1`,
     `MacBook8,1`, and other Intel MacBooks on Omarchy.
   Compatible with Omarchy's `omarchy-system-sleep-facetimehd` hibernate guard (an intentionally
   unloaded camera stays off across sleep).

6. **Automatic Wi-Fi power saving on battery (~0.3–0.6 W battery saved):**
   By default, Omarchy leaves Wi-Fi power saving off on Broadcom chips because it only allowlists
   Intel and Qualcomm radios. On `MacBook9,1` (`BCM4350`), testing with
   [`tools/test-wifi-powersave.sh`](tools/test-wifi-powersave.sh) showed **no lag or packet
   loss** (`~7.2 ms` avg ping, `0%` loss with `power_save on`).
   - [`tools/macbook91-wifi-powersave`](tools/macbook91-wifi-powersave) checks whether the
     charger is plugged in and sets Wi-Fi `power_save on` on battery and `power_save off` on AC.
   - [`conf/99-zz-macbook91-wifi-powersave.rules`](conf/99-zz-macbook91-wifi-powersave.rules)
     runs it whenever you plug or unplug the charger.
   - [`conf/99-zz-macbook91-wifi-powersave-nm`](conf/99-zz-macbook91-wifi-powersave-nm) runs it
     when Wi-Fi connects (boot, reconnect, or wake from suspend/hibernate).

7. **Disable unused background services (printing, local network discovery, accessibility):**
   If you don't use local printers (`cups`), `.local` Bonjour discovery (`avahi-daemon` — not
   needed for Omarchy's LocalSend or Tailscale), or screen readers (`NO_AT_BRIDGE=1`), turning
   them off trims idle RAM, boot time, and background wakeups.
   *(Undo anytime: `sudo systemctl enable --now cups.socket avahi-daemon.socket`, and remove
   `~/.config/uwsm/env.d/20-macbook91-perf`.)*

8. **Tip — avoid duplicate Electron apps on 8 GB RAM:**
   Standalone Electron apps (like the Slack desktop app, ~550 MB RAM) bundle their own separate
   copy of Chrome. Running Slack as an Omarchy Chrome Web App (`omarchy webapp install`) opens it
   in its own clean app window while sharing Chrome's existing engine — saving ~350–500 MB RAM.

---

## 6. Bluetooth (`BCM2E7C` / `BCM4350C0`)

- **Works out of the box** — scanning, pairing, and A2DP audio playback (verified with a Sonos
  Roam speaker, including after S3 suspend and S4 hibernate) work with no driver or firmware
  changes.
- Boot logs print `Bluetooth: hci0: BCM: firmware Patch file not found, tried: 'brcm/BCM.hcd'`
  and `failed to write update baudrate (-16)`, **which are benign**: Apple EFI already pre-loads
  the Broadcom firmware (`BCM4350C0 UART 37.4 MHz Gamay USI UHE`, `build 1532`) before Linux
  boots. Do not install third-party `.hcd` blobs unless you hit an actual failure.

---

## Do NOT

- ❌ **Do not copy `MacBook8,1` scripts that touch `0000:01:00.0` as Wi-Fi** — on `MacBook9,1`,
  `0000:01:00.0` is the NVMe SSD.
- ❌ **Do not add `initcall_blacklist=dw_pci_driver_init`** — that is a Broadwell `MacBook8,1`
  workaround and not needed on Skylake `MacBook9,1`.
- ❌ **Do not unbind or unload `applespi` on suspend** — that breaks wake-on-built-in-keyboard.
- ❌ **Do not leave both `keyboard-backlight` and `macbook91-kbd-backlight` executable** in
  `/usr/lib/systemd/system-sleep/` — they run in parallel and race on hibernate.
- ❌ **Do not install `broadcom-wl` / `broadcom-sta`** — BCM4350 uses in-tree `brcmfmac`.

## Credits

- Repo structure and `applespi` backlight root-cause analysis inspired by
  [`MacBook-Retina-12-fixes-for-Omarchy-`](../MacBook-Retina-12-fixes-for-Omarchy-) (`MacBook8,1`).
- CS4208 speaker driver by **leifliddy** ([`leifliddy/macbook12-audio-driver`](https://github.com/leifliddy/macbook12-audio-driver))
  and **davidjo** ([`davidjo/snd_hda_macbookpro`](https://github.com/davidjo/snd_hda_macbookpro)).

## Licence

MIT — see [LICENSE](LICENSE).
