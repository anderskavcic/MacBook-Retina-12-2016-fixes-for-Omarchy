# Fixes for MacBook 12" (MacBook9,1) on Omarchy 4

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
| Built-in keyboard & touchpad | ✅ Works out of the box | In-tree `applespi` + `intel_lpss_pci` in initramfs |
| NVMe suspend (`01:00.0`) | ✅ Handled by Omarchy | `omarchy-nvme-suspend-fix.service` sets `d3cold_allowed=0` |
| Wi-Fi (BCM4350) | ✅ Works out of the box | Omarchy sets `options brcmfmac feature_disable=0x82000` (WPA2; 2015 firmware lacks WPA3/SAE) |
| FaceTime HD camera | ✅ Works out of the box | `facetimehd-dkms` + firmware + hibernate unload guard |
| **Keyboard backlight (sleep)** | ✅ **Fixed & verified** | [`conf/macbook91-kbd-backlight`](conf/macbook91-kbd-backlight) — verified on S3 suspend & S4 hibernate |
| **Suspend (S3 `deep`)** | ✅ **Works out of the box** | Native S3 (`deep`) verified; no `mem_sleep_default=s2idle` needed |
| **Hibernation (S4 `disk`)** | ✅ **Fixed & verified** | [`conf/omarchy-brcmfmac.conf`](conf/omarchy-brcmfmac.conf) — full S4 cycle verified |
| **Internal speakers (CS4208)** | ⏳ Planned | Digital speaker pin `0x1d`, SSID `106b:6500`, needs CS4208 driver + `power_save=0` |
| **Bluetooth** | ⏳ Planned | Missing `brcm/BCM.hcd` firmware patch (`failed to write update baudrate (-16)`) |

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

## 2. Hibernation (Broadcom Wi-Fi Guard)

### Status & Root Cause

- Native **S3 (`deep`) suspend** works out of the box on `MacBook9,1` (unlike `MacBook8,1`, no
  `mem_sleep_default=s2idle` parameter is needed).
- Omarchy 4.6.2 already configures the hibernation plumbing: `/swap/swapfile` (`noauto,pri=0` via
  `omarchy-hibernate-swap.service`), `resume=` / `resume_offset=` in Limine, `HOOKS+=(resume)` in
  initramfs, and the `facetimehd` unload/reload drop-in (`omarchy-facetimehd.conf`).
- **What was missing on `MacBook9,1`:** Omarchy ships `/usr/bin/omarchy-system-sleep-brcmfmac`
  and `omarchy-brcmfmac-hibernate.conf` to unload `brcmfmac` + `brcmfmac_wcc` before hibernation
  (restoring a hibernate image with `brcmfmac` loaded can hang after LUKS unlock), but upstream
  `fix-brcmfmac-hibernate.sh` currently gates installation to `MacBookPro12,1`.

### The Fix

Install [`conf/omarchy-brcmfmac.conf`](conf/omarchy-brcmfmac.conf) into the three hibernating
systemd units and reload systemd:

```sh
for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
  sudo install -Dm644 conf/omarchy-brcmfmac.conf \
    "/etc/systemd/system/$unit.service.d/omarchy-brcmfmac.conf"
done
sudo systemctl daemon-reload
```

- Keeps Omarchy's exact `omarchy-brcmfmac.conf` filename so if a future Omarchy update extends
  `fix-brcmfmac-hibernate.sh` to `MacBook9,1`, it overwrites this file instead of running
  `omarchy-system-sleep-brcmfmac pre` twice (which would clear its state file and skip reload).
- No `ARPT` wakeup override was required on `MacBook9,1` (S4 stays powered off cleanly).

### Verify

```sh
# Confirm swapfile offset matches /etc/limine-entry-tool.d/resume.conf
sudo btrfs inspect-internal map-swapfile -r /swap/swapfile
grep resume_offset /etc/limine-entry-tool.d/resume.conf

# Confirm drop-ins are in place
ls -l /etc/systemd/system/systemd-{hibernate,hybrid-sleep,suspend-then-hibernate}.service.d/omarchy-brcmfmac.conf

# Test Wi-Fi unload/reload before hibernating
sudo /usr/bin/omarchy-system-sleep-brcmfmac pre && sudo /usr/bin/omarchy-system-sleep-brcmfmac post

# Full S4 test (save open work first)
systemctl hibernate
```

After waking from S4 and unlocking LUKS, confirm a clean resume in the journal:

```sh
journalctl -b -u systemd-hibernate -u omarchy-hibernate-swap --no-pager
```

### Rollback

```sh
for unit in systemd-hibernate systemd-hybrid-sleep systemd-suspend-then-hibernate; do
  sudo rm -f "/etc/systemd/system/$unit.service.d/omarchy-brcmfmac.conf"
done
sudo systemctl daemon-reload
```

---

## Open / Planned Fixes

### 3. Internal Speakers (CS4208 `106b:6500`)
- Mainline `snd_hda_codec_cs420x` has no quirk for `106b:6500`, so pin `0x1d` (digital speakers)
  is dropped (`speaker_outs=0`) and audio routes only to the headphone jack (`0x10`).
- Needs a kernel-7.3-compatible CS4208 driver supporting `106b:6500` +
  `options snd_hda_intel power_save=0`, verified across suspend/hibernate.

### 4. Bluetooth (`brcm/BCM.hcd`)
- Boot logs report `Bluetooth: hci0: BCM: failed to write update baudrate (-16)` and missing
  `brcm/BCM.hcd` firmware patch.

### 5. Minor Cleanup
- `macbook12-spi-driver-dkms` is installed (`dkms status`: `added`) and unused because in-tree
  `applespi` is active.
- `/etc/systemd/system/omarchy-nvme-suspend-fix.service` logs an escape-sequence warning for
  `0000\:01\:00.0` on daemon reloads.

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

## Licence

MIT — see [LICENSE](LICENSE).
