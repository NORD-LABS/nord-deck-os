# Bluetooth Wake-from-Suspend — Upstream Engineering Brief

Status: research brief (no hardware validation yet). Scope: Steam Deck LCD ("Jupiter"), Arch base, `linux-cachyos-deckify` kernel, BlueZ from Arch repos.
Legend: **[FACT]** documented upstream, **[INFERENCE]** reasoned from source/evidence, **[UNKNOWN]** not established.

---

## 1. BlueZ: `WakeAllowed` device property

- **[FACT]** The property is `boolean WakeAllowed [readwrite]` on `org.bluez.Device1`: "If set to true this device will be allowed to wake the host from system suspend."
  - Doc: https://man.archlinux.org/man/extra/bluez-utils/org.bluez.Device.5.en
  - Source doc: https://github.com/bluez/bluez/blob/master/doc/org.bluez.Device.rst
- **[FACT]** Introduced in BlueZ **5.55** (Oct 2020) by commit `eaeb0d6` "device: Support marking a device with wake allowed" (Abhishek Pandit-Subedi, Chromium). It is forwarded to the kernel via the MGMT *Set Device Flags* command (opcode 0x0050), flag bit 0 = remote wakeup.
  - https://github.com/bluez/bluez/commit/eaeb0d619592c1fa050de597a02db7961f907fe6
  - Verified: commit is behind tag 5.54, ahead in 5.55 (GitHub compare API).
- **[FACT]** The `bluetoothctl` `wake [dev] [on/off]` command only exists since BlueZ **5.80** (commit `c0fb6c0`, 2024-12-17). On older BlueZ, set the property over D-Bus directly. Arch currently ships BlueZ 5.88, so both paths are available.
  - https://github.com/bluez/bluez/commit/c0fb6c067e48e1c867d2447a275253bea4d7ec40
- **[FACT]** **Gating / visibility**: the property only *exists* on the D-Bus object for devices whose profile declared wake support — classic HID (`profiles/input/device.c`, `device_set_wake_support(device, true)`, line 1594) and HID-over-GATT (`profiles/input/hog.c`, line 161). Gamepads/keyboards/mice qualify; audio-only devices do not.
  - https://github.com/bluez/bluez/blob/master/src/device.c (`dev_property_wake_allowed_exist`)
  - https://github.com/bluez/bluez/blob/master/profiles/input/device.c
  - https://github.com/bluez/bluez/blob/master/profiles/input/hog.c
- **[FACT]** **Default value**: for bonded devices with a wake-capable profile, the default is `WakeAllowed = true` ("If there is not override set, set the default the same as support value" — `device_set_wake_support()` in `src/device.c`). A user override is persisted in `/var/lib/bluetooth/<adapter-mac>/<device-mac>/info` as `WakeAllowed=` in `[General]` (`g_key_file_set_boolean(key_file, "General", "WakeAllowed", ...)`), so the setting survives BlueZ restarts and reboots.
  - https://github.com/bluez/bluez/blob/master/src/device.c
- **[FACT]** BlueZ 5.88 release notes: "Hide WakeAllowed when the adapter cannot wake the host" — the property can be absent at adapter level too.
  - https://github.com/bluez/bluez/releases (5.88, PR #2349)
- **[FACT]** **Required kernel/adapter support**: BlueZ only forwards the flag; the kernel only honours `HCI_CONN_FLAG_REMOTE_WAKEUP` if the HCI driver registered a `wakeup` callback (`net/bluetooth/hci_core.c`: `if (hdev->wakeup) hdev->conn_flags |= HCI_CONN_FLAG_REMOTE_WAKEUP`). For btusb, `hdev->wakeup = btusb_wakeup` which returns `device_may_wakeup(&udev->dev)` — i.e. the USB device node must have `/sys/bus/usb/devices/<dev>/power/wakeup = enabled`.
  - https://github.com/torvalds/linux/blob/master/net/bluetooth/hci_core.c
  - https://github.com/torvalds/linux/blob/master/drivers/bluetooth/btusb_main.c (`btusb_wakeup`, line ~4156; `hdev->wakeup = btusb_wakeup`, line ~4577)
- **[FACT]** **Authorization**: BlueZ has no polkit integration; upstream `src/bluetooth.conf` D-Bus policy grants `send_destination="org.bluez"` to `context="default"` (any local user) and ownership to root. Any local process can therefore set `WakeAllowed`; distros may tighten this.
  - https://github.com/bluez/bluez/blob/master/src/bluetooth.conf

## 2. How Valve implements controller wake on SteamOS

- **[FACT]** Steam client Stable update June 13, 2024: "Added a per-device toggle to Settings->Bluetooth that controls whether a device is allowed to wake SteamDeck from sleep." (First appeared in Beta May 28, 2024.)
  - https://steamcommunity.com/games/1675200/announcements/detail/6851744408514646318
- **[FACT]** SteamOS 3.7.0 Preview (Mar 14, 2025): "Bluetooth controllers can now wake LCD units from sleep, previously only available on OLED models. Known issue: Bluetooth LE based controllers are not currently compatible with bluetooth wake on LCD models." Same text in 3.7.5 Beta and 3.7.8 Stable (May 22, 2025). Also fixed in 3.7: "Bluetooth devices still being able to wake the Steam Deck from suspend, even when Bluetooth was disabled from Desktop mode."
  - https://steamcommunity.com/games/1675200/announcements/detail/529841158837240757
  - https://www.steamdeck.com/en/news/?p=55
- **[FACT]** ValveSoftware/SteamOS issue #913 tracks wake-on-BT. Key commenter findings: wake worked on OLED but not LCD pre-3.7 ("may be a hardware limitation" — disproven for BR/EDR by 3.7); LCD wake works from 3.7.0 preview with DualSense.
  - https://github.com/ValveSoftware/SteamOS/issues/913
- **[INFERENCE]** The Steam client toggle maps to the BlueZ `WakeAllowed` property (timing, naming, and per-device persistence semantics match; BlueZ is the only in-tree mechanism that programs the kernel REMOTE_WAKEUP flag). Steam client is closed source; not directly verifiable.
- **[UNKNOWN]** Which Valve kernel/userspace change in 3.7 enabled LCD wake (Valve's kernel tree: https://gitlab.com/evlaV/linux-integration). Plausibly adapter power/wakeup policy plus BlueZ/kernel plumbing; no public commit identified.

## 3. Kernel requirements

- **[FACT]** **Sleep state**: Steam Deck (Van Gogh APU) uses **S3 (`deep`)**, not s2idle — kernel commit message for `platform/x86/amd/pmc` Van Gogh support states "the Steam Deck supports S3 (s2idle causes a crash)". `/sys/power/mem_sleep` reports `s2idle [deep]`.
  - https://nvd.nist.gov/vuln/detail/CVE-2025-68334
  - Sleep-state semantics: https://docs.kernel.org/admin-guide/pm/sleep-states.html
- **[FACT]** **USB wake plumbing**: `/sys/bus/usb/devices/<dev>/power/wakeup` (values `enabled`/`disabled`) arms USB remote wakeup per device; it must typically be enabled on the BT adapter's USB device **and** on upstream hubs/root hub for the wake signal to propagate. ABI: https://docs.kernel.org/ABI/testing/sysfs-devices-power ; USB PM: https://docs.kernel.org/driver-api/usb/power-management.html
- **[FACT]** **Kernel suspend flow for BT** (`net/bluetooth/hci_sync.c`, `hci_suspend_sync()`): on suspend the kernel pauses discovery/advertising/scanning, **disconnects all BT connections**, restricts the HCI event mask to wake-allowed events, programs **BR/EDR connection-setup event filters + page scan for devices flagged REMOTE_WAKEUP** (`hci_update_event_filter_sync()`, gated on `HCI_BREDR_ENABLED`), lowers LE passive-scan duty cycle, and marks `BT_SUSPEND_CONFIGURE_WAKE` if `hdev->wakeup()` is true.
  - https://github.com/torvalds/linux/blob/master/net/bluetooth/hci_sync.c
- **[FACT/INFERENCE]** **Why LE controllers fail on LCD**: the wake event-filter path is BR/EDR-only; LE wake requires the adapter to wake on incoming LE connect/advertising, which Valve lists as not working on LCD (known issue in 3.7.x notes). Classic-HID controllers (DualSense, Switch Pro) match the supported path.
- **[FACT]** **btusb details**: on system suspend, if `device_may_wakeup()` is false, Realtek devices get `do_remote_wakeup=0` + `reset_resume=1` (firmware reload on resume); btusb refuses runtime autosuspend while connections/discovery are active; some adapters have broken remote wakeup (`BTUSB_WAKEUP_BROKEN`) where remote-wake events can wedge the adapter until power cycle (in-code comment in `btusb_suspend()`).
  - https://github.com/torvalds/linux/blob/master/drivers/bluetooth/btusb_main.c
- **[FACT]** **Deck LCD BT hardware** (ArchWiki): LCD/Jupiter Bluetooth is USB device `13d3:3553` (IMC Networks module, Realtek RTL8822CE-based; WiFi `10ec:c822`). OLED/Galileo: `17cb:1103` (Qualcomm). LCD BT is therefore a btusb device behind the internal xHCI — sysfs wakeup arming applies.
  - https://wiki.archlinux.org/title/Steam_Deck

## 4. Controllers known to support wake (evidence-graded)

| Controller | LCD Deck | OLED Deck | Evidence |
|---|---|---|---|
| DualSense (PS5) | Works (3.7+) | Works | Issue #913: "Updated to 3.7.0 and it works perfectly with a Dualsense" — https://github.com/ValveSoftware/SteamOS/issues/913 |
| Switch Pro (and clones, e.g. 8BitDo Lite 2 as "Pro Controller") | Reported option present | Works | Reddit r/SteamDeck 1e3nsob (toggle visible); issue #913 (8BitDo Lite 2 wakes OLED) |
| Xbox One S / Series (BT = BLE HID) | **Broken** (Valve known issue) | Works | 3.7.8 notes "Bluetooth LE based controllers are not currently compatible with bluetooth wake on LCD"; Reddit 1dfqunq (Xbox wakes OLED after re-pair) |
| Steam Controller (BLE firmware, paired via Steam+B) | Unknown | Works (flaky) | Lemmy thread: wakes OLED after BLE firmware update; regressed after reboot — https://lemmy.world/post/12697188 |
| Stadia controller (BT) | — | Does not wake | Same Lemmy thread |
| PS4-clone "Wireless Controller" | — | Wakes (buggy) | Issue #913 |

- **[FACT]** Xbox controllers use BLE HID when paired over Bluetooth (hence the LCD limitation); DualSense/Switch Pro use classic BR/EDR HID.
- **[INFERENCE]** Any controller whose BlueZ device object exposes `WakeAllowed` (i.e. classic HID or HoG profile + adapter capable) is a candidate; per-device behaviour (whether the controller actually reconnects/advertises a wake trigger when its home button is pressed) varies and must be validated per model.

## 5. Risks

- **[FACT]** **Wake loops**: SteamOS users report that after a BT wake, subsequent suspends auto-resume ~5 s later until reboot (SteamOS 3.7.8 era).
  - https://steamcommunity.com/app/1675200/discussions/0/597401552634811976/
- **[FACT]** **Wake even when BT off**: pre-3.7 SteamOS bug — devices could wake the Deck with Bluetooth disabled in Desktop mode (fixed per 3.7.8 notes). Implication: arming wake at sysfs/kernel level must be gated on "BT enabled" state.
- **[FACT]** **Adapter wedge**: btusb code comment: remote-wakeup events can leave some adapters "completely unresponsive… recovering needs a power cycle" (mitigated via `BTUSB_WAKEUP_BROKEN` quirks list).
  - https://github.com/torvalds/linux/blob/master/drivers/bluetooth/btusb_main.c (`btusb_suspend`)
- **[FACT]** **Realtek firmware reload**: on global suspend without may-wakeup, Realtek adapters take `reset_resume` (firmware reload on resume) → resume latency and a re-init window; with wake armed the adapter stays powered (battery cost).
- **[INFERENCE]** **Battery drain**: S3 with the BT adapter powered + page scan active costs more than a fully dark S3. Valve has not published figures; issue #913 includes a user request for "wake only when docked/on charger". Magnitude on Deck LCD: **[UNKNOWN]** — measure during validation.
- **[INFERENCE]** **Spurious wakes**: any paired-but-stored controller rattling in a bag can wake the Deck; per-device opt-in (not adapter-global) is the mitigation, plus the kernel event filter restricts wake to listed BDADDRs.

## 6. Implementation recommendation for NØRD DECK OS

Architecture: **root system daemon** (`nord-btwake.service`, Python, dasbus/pydbus on the system bus) + opt-in config + systemd-sleep hook. Model the UX on Valve's per-device toggle.

### 6.1 Arming sequence (per enabled, paired controller)

1. **D-Bus** — set the BlueZ property (no bluetoothctl dependency needed; works on BlueZ ≥ 5.55):
   ```
   bus: system
   destination: org.bluez
   object: /org/bluez/hci0/dev_XX_XX_XX_XX_XX_XX
   call: org.freedesktop.DBus.Properties.Set(
           "org.bluez.Device1", "WakeAllowed", Variant("b", True))
   ```
   Precondition check: `Get("org.bluez.Device1", "WakeAllowed")` raising `org.bluez.Error.*`/missing property ⇒ device lacks wake support (non-HID) or adapter incapable (BlueZ ≥5.88 hides it). CLI equivalent for debugging: `bluetoothctl wake <MAC> on` (BlueZ ≥ 5.80).
2. **sysfs** — arm the adapter's USB device and upstream chain (root-only):
   ```
   echo enabled > /sys/bus/usb/devices/<bt-usb-dev>/power/wakeup
   # walk parents up to and including the root hub (usbN), enabling each power/wakeup
   ```
   Discover `<bt-usb-dev>` via `readlink -f /sys/class/bluetooth/hci0/device` then walk up until `idVendor`/`idProduct` exist (this is exactly the steamos-bluetoothwake helper's algorithm: https://github.com/anunezgtr/steamos-bluetoothwake). On the LCD Deck expect `13d3:3553`.
   Do **not** set `power/control=on` (disables runtime autosuspend → constant idle drain; steamos-bluetoothwake does this, decky-wake-on-controller does not and still works). btusb sets `needs_remote_wakeup` while the HCI is open, so autosuspend is already gated.
3. **Re-arm before every suspend** — sysfs wakeup state does not survive reboots and Valve's own implementation re-arms; ship `/usr/lib/systemd/system-sleep/99-nord-btwake` (or an ExecStartPre on a `Before=sleep.target` unit) that replays step 2 and re-verifies step 1 (BlueZ persists WakeAllowed itself, so D-Bus re-set is a no-op check).
4. **udev fallback** for adapter hotplug/rebind:
   ```
   ACTION=="add|bind", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", \
     ATTR{idVendor}=="13d3", ATTR{idProduct}=="3553", \
     ATTR{power/wakeup}="enabled"
   ```
   (Parent-hub arming still needs the helper script; udev `ATTR{}` can only touch the matched device.)

### 6.2 Opt-in config schema (`/etc/nord-deck/bluetooth-wake.json`)

```json
{
  "enabled": false,                      // master switch, DEFAULT OFF
  "controllers": {
    "XX:XX:XX:XX:XX:XX": {
      "name": "DualSense Wireless Controller",
      "wake_allowed": true,              // per-device opt-in, mirrors Valve UX
      "transport": "bredr"               // detected: bredr | le; le on LCD = warn unsupported
    }
  },
  "only_when_docked": false,             // optional: gate on AC/dock to save battery
  "respect_bt_powered": true             // auto-disarm if adapter Powered=false (Valve's 3.7 bug class)
}
```

### 6.3 Privilege boundaries

- **[FACT]** BlueZ itself needs no polkit (any local user may call `org.bluez` per upstream bluetooth.conf); the sysfs writes need **root**. Keep all sysfs/udev/sleep-hook work in the root daemon; expose a session-facing toggle only through our own D-Bus interface guarded by a polkit action (e.g. `org.nord.btwake.configure`, `auth_admin_keep`), or simply have the UI write user-level config that the root daemon validates and applies.
- Suspend itself (`org.freedesktop.login1.Manager.Suspend`) is already handled by logind/polkit defaults — no changes needed.

### 6.4 Validation gates before enabling by default

1. Confirm on LCD hardware: `cat /sys/power/mem_sleep` → `[deep]`; identify BT USB node; confirm `power/wakeup` exists and sticks.
2. Verify wake with a BR/EDR controller (DualSense/Switch Pro); expect BLE (Xbox BT) to fail — match Valve's known issue before claiming otherwise.
3. Test regression classes: BT-powered-off arming (must not wake), suspend→wake→suspend loop check (5 s auto-resume bug), battery delta over 8 h suspended with wake armed vs. not.
4. Confirm resume behaviour of the Realtek adapter (firmware reload path) doesn't break reconnection; check `btmon` for wake reason events (`MGMT_EV_DEVICE_RESUME`, wake_reason 0x2 = REMOTE_WAKE — `include/net/bluetooth/mgmt.h`).

## Appendix: community reference implementations

- decky-wake-on-controller (Decky plugin, Python): sysfs `power/wakeup` on hci0 device, `btmgmt add-device` registration, `/usr/lib/systemd/system-sleep/` re-arm hook, sudoers-based privilege split. https://github.com/steve133t/decky-wake-on-controller
- steamos-bluetoothwake (bash): USB topology walk, `power/wakeup` + `power/control=on`, oneshot systemd unit; validated on SteamOS with Realtek `0bda:0852` + 8BitDo/Xbox. https://github.com/anunezgtr/steamos-bluetoothwake

## Open unknowns (need hardware validation or Valve source)

- Exact Valve change enabling LCD wake in 3.7 (kernel patch vs. userspace policy).
- Whether LCD's RTL8822CE BT path supports wake on LE connections at all (Valve's known issue suggests not; could be firmware limitation).
- Battery cost of armed wake in S3 on LCD.
- Whether WakeAllowed persists correctly across BlueZ upgrades on our image (keyfile path is stable upstream, but confirm).
