# HDMI-CEC on Linux for a Docked Steam Deck — Engineering Brief

**Project:** NØRD DECK OS / Project Couch
**Scope:** upstream research only. Every claim is tagged **[FACT]** (documented in a cited source), **[INFERENCE]** (reasoned from cited facts), or **[UNKNOWN]** (not documented in the sources found). No compatibility is claimed for any specific dock, adapter, or TV model without evidence.

---

## 1. The Linux kernel CEC framework

The mainline kernel exposes CEC adapters as `/dev/cecX` character devices driven by the media subsystem CEC core. Userspace talks to them through ioctls. **[FACT]**[3]

Key ioctls and semantics **[FACT]**:

- `CEC_ADAP_G_CAPS` — every CEC device must support this. It returns `driver` and `name` (32-char arrays), plus `capabilities` and `version`. This is the primary capability-detection call.[3]
- `CEC_ADAP_G_PHYS_ADDR` / `CEC_ADAP_S_PHYS_ADDR` — get/set the 16-bit physical address. The CEC root (usually the TV) is `0.0.0.0`; a device on TV port HDMI*a* is `a.0.0.0`, nested under switches as `a.b.0.0`, etc. The address comes from the sink's EDID. If nothing is connected the address is `0xffff` (`CEC_PHYS_ADDR_INVALID`). The set variant only exists if `CEC_CAP_PHYS_ADDR` is advertised (otherwise `ENOTTY`); when the flag is absent the kernel derives the physical address itself from EDID read/set events.[2]
- `CEC_ADAP_G_LOG_ADDRS` / `CEC_ADAP_S_LOG_ADDRS` — configure which logical addresses the adapter claims; errors if the adapter is disabled or has no physical address.[2]

Capability flags (from the `CEC_ADAP_G_CAPS` doc) relevant to detection **[FACT]**[3]:

| Flag | Meaning |
|---|---|
| `CEC_CAP_PHYS_ADDR` | userspace must set the physical address via `CEC_ADAP_S_PHYS_ADDR` |
| `CEC_CAP_NEEDS_HPD` | hardware only works while HDMI hotplug-detect is high — cannot wake displays that drop HPD in standby [1] |

Drivers that expose `/dev/cecX` in mainline include native HDMI-transmitter drivers (mostly ARM SoCs) and, relevant here: **DisplayPort CEC-Tunneling-over-AUX on i915, nouveau and amdgpu**, **ChromeOS EC CEC**, and **USB dongles: Pulse-Eight (`pulse8-cec`) and RainShadow Tech**. **[FACT]**[1]

The DP-tunneling helper `drm_dp_cec.c` implements the CEC adapter over the DP AUX channel: it enables tunneling by writing `DP_CEC_TUNNELING_ENABLE` to the sink's DPCD `DP_CEC_TUNNELING_CONTROL` register, and clears the DPCD state when HPD drops (EDID unset). The source file documents that many active DP→HDMI/USB-C→HDMI adapters have a converter chip that supports tunneling (usually Parade PS176) but do not wire up the CEC pin, "thus making CEC useless." **[FACT]**[4]

There is also a dedicated Kconfig symbol `CONFIG_DRM_DISPLAY_DP_AUX_CEC` ("Enable DisplayPort CEC-Tunneling-over-AUX HDMI support") whose help text repeats the warning: not all adapters support the feature, and those that do often do not hook up the CEC pin. **[FACT]**[5]

The kernel ships a full userspace API doc set under `Documentation/userspace-api/media/cec/` (ioctl reference for caps, phys addr, log addrs, transmit/receive, events). **[FACT]**[2][3]

## 2. Does the Steam Deck USB-C/DP alt-mode path expose CEC?

**Steam Deck LCD has no native CEC hardware in the console itself; CEC enters via the dock's DisplayPort→HDMI conversion.** The following is documented:

- SteamOS 3.6.19 (Stable, 24 Oct 2024) added, under "Steam Deck Docking Station": *"Added support for some HDMI CEC features: TV remote input, TV wake up, TV input switching"* plus a dock firmware update. **[FACT]**[9]
- On a Steam Deck in the **official Valve dock**, SteamOS exposes `/dev/cec0` via the **amdgpu** kernel driver, and `cec-ctl -d /dev/cec0 -S` correctly enumerates the TV-side topology; manually transmitted commands (`IMAGE_VIEW_ON`, `ACTIVE_SOURCE`) via `cec-ctl` turn the TV on and switch inputs. The userspace side is Valve's `cecd` daemon. **[FACT]**[10]
- The Dock-side kernel enablement is consistent with the DP CEC-Tunneling-over-AUX path in amdgpu: a community rebuild of Valve's kernel tree lists the relevant config as `CEC_CORE`, `DRM_DISPLAY_HDMI_CEC_NOTIFIER_HELPER`, and `DRM_DISPLAY_DP_AUX_CEC`, and notes the feature needs "a dock that passes CEC through." **[FACT, community source]**[15]
- Third-party docks are **not** equivalent: the same community source records that a JSAUX dock does **not** pass CEC (on SteamOS either), i.e. a `/dev/cec*` node may exist yet see nothing on the bus. **[FACT, community source]**[16]
- Valve's `cecd` (crate `linux-cec`, copyright Valve Software) is a Rust daemon over the `/dev/cec*` ioctl API that exposes CEC over D-Bus and can surface the TV remote as a uinput device; its canonical repository is `gitlab.steamos.cloud/holo/linux-cec`, mirrored on GitHub at `evlaV/cecd`. **[FACT]**[13][14]

**[INFERENCE]** The official dock therefore contains a DP→HDMI converter with CEC-tunneling-over-AUX support *and* a wired CEC pin, which is exactly the combination the kernel docs say most adapters lack. The Steam Deck LCD's USB-C port runs DP alt mode into the dock, so the whole CEC capability lives in the dock electronics.

**[UNKNOWN]**

- The exact converter chip inside the Valve dock is not identified in any source found; do not name it in product copy.
- Whether CEC works through *any* specific third-party USB-C→HDMI adapter or dock (Benfei, etc.) is undocumented per-model; the kernel maintains a short list of known-good adapters (Parade PS175/PS176/PS186, MegaChips 2900 based), which is the only defensible compatibility statement. **[FACT]**[1]
- Valve's jupiter kernel branch history for the dock CEC patches is only visible indirectly (via community rebuilds of the Valve kernel tree and SteamOS changelogs); no line-by-line Valve patch documentation was found in this research. **[UNKNOWN]**[15]

## 3. DisplayPort→HDMI CEC tunneling (DP alt mode)

- CEC-Tunneling-over-AUX is supported in mainline for **amdgpu, i915 and nouveau** via `drm_dp_cec.c`; the DP 1.3 standard (2014) allows adapters to forward CEC both ways over the AUX channel. **[FACT]**[1][4][6]
- Support requires *both* adapter chipset support *and* a physically wired CEC pin; otherwise the kernel creates a `/dev/cecX` device that "is actually all alone in the world and will never be able to see other CEC devices." **[FACT]**[1]
- Known-working chipsets per the kernel docs: Parade PS175/PS176/PS186 and MegaChips 2900; MegaChips 28x0 claims CEC but was never observed working. Passive adapters never work — an active adapter is required. **[FACT]**[1]
- USB-C→HDMI adapters use DP alt mode and are the same mechanism; known-good USB-C examples in the kernel list include the Samsung EE-PW700, Kramer ADC-U31C/HF, and Club3D CAC-2504. **[FACT]**[1]
- **Diagnostic consequence [INFERENCE]:** "adapter present but bus silent" is a first-class state — detectable by a topology scan that shows only ourselves (see §4), and it must not be reported to the user as "working."

Test procedure from the kernel docs: `cec-ctl --playback` then `cec-ctl -S`; the topology must show at least two devices (ourselves plus the TV). **[FACT]**[1]

## 4. v4l-utils: cec-ctl / cec-follower usage

`cec-ctl` is part of v4l-utils. **[FACT]**[1][7]

- **Discover adapters:** `cec-ctl --list-devices` (also `-l`); select a device with `-d /dev/cecX` or `-dX`.[7]
- **Configure as a playback device:** `cec-ctl --playback` (claims a playback logical address).[1]
- **Topology scan:** `cec-ctl -S` — must show ≥2 devices for a working link.[1]
- **Read physical address:** reported by `cec-ctl -d /dev/cecX` (no flags); the raw value is also available via the `CEC_ADAP_G_PHYS_ADDR` ioctl.[7][2]
- **TV power on:** `cec-ctl -d /dev/cecX --to 0 --image-view-on` (logical address 0 = TV).[7]
- **Active source:** `cec-ctl -d /dev/cecX --to 0 --active-source phys-addr=1.0.0.0` (substitute the address reported for our adapter).[7]
- **TV standby:** `cec-ctl -d /dev/cecX --to 0 --standby`.[7]
- **Monitor bus traffic:** `cec-ctl --monitor` (`-m`, broadcast + to/from us) and `cec-ctl --monitor-all` (`-M`, all traffic); both require root. `cec-ctl -d0 --monitor-all --ignore=all,poll` filters polling noise. `cec-follower` emulates a follower device (answers queries, tracks state like volume/active source) and is the standard counterparty for testing.[7][8][6]
- **Remote-control passthrough:** if the adapter advertises `CEC_CAP_RC`, the kernel can surface TV-remote keypresses as an input device; Valve's `cecd` instead translates remote keys to a uinput device in userspace. **[FACT]**[3][13]

Notes from the kernel docs that are operationally important **[FACT]**[1]:

- `<Image View On>` must be the **first** message sent to a display being woken without HPD; some TVs refuse to wake if anything else arrives first.
- `CEC_CAP_NEEDS_HPD` flags adapters that cannot wake displays that drop HPD in standby.
- Because of misbehaving TV-side microcontrollers, it is "probably wise to transmit some broadcast messages twice" — specifically `<Standby>` and `<Active Source>`.
- For USB dongles the physical address must be fed from the EDID: `cec-ctl -E /sys/class/drm/card0-DP-1/edid` polls the EDID and updates the physical address on change.[1]

## 5. Pulse-Eight USB-CEC adapter + libcec fallback

- The Pulse-Eight adapter appears as `/dev/ttyACM0` (CDC-ACM serial); the `inputattach` utility (≥1.6.0, linuxconsole package) sets the line discipline so the `pulse8-cec` kernel driver creates a `/dev/cecX` node. udev rules + systemd template units are needed to auto-attach; the kernel docs ship reference rules and units, including a `restart-cec-inputattach.service` hooked to `suspend.target` for resume. **[FACT]**[1]
- Access to `/dev/ttyACM0` normally requires the `dialout` group or a udev rule (Pulse-Eight documents VID `2548`, PID `1002`/`1001`). **[FACT]**[19]
- libcec supports the Linux CEC framework natively and provides official Python bindings (SWIG `cec` module): `DetectAdapters()`, `Open()`, plus device power/active-source APIs; the community `python-cec` wrapper offers a simpler API (`cec.init()`, `tv.power_on()`, `cec.set_active_source()`). **[FACT]**[17][18][24]
- **Differentiator:** the Pulse-Eight can remain powered in "autonomous mode" while the host is suspended — it keeps answering CEC queries and can wake the host (it also registers as a USB keyboard to deliver a power-key event). DP→HDMI adapters have no such side channel and cannot wake the host. **[FACT]**[6]

**[INFERENCE]** For NØRD DECK OS, Pulse-Eight/libcec is a genuine fallback only for users whose dock does not pass CEC; it costs an extra HDMI-inline device. The DP-tunneling path through a CEC-wired dock is the zero-extra-hardware route and is what SteamOS itself uses.

## 6. Risks

- **Bus poisoning by a bad initiator [FACT]:** Valve's own CEC implementation on the Steam Machine was reported to break CEC for *all other devices* on the TV when connected at boot; users worked around it by masking `cecd.service`, and Valve fixed it in SteamOS 3.10.2. Lesson: a misbehaving source degrades the whole bus; ship an easy off-switch.[11]
- **Unexpected adapter state changes [FACT]:** Valve's `cecd` deactivated itself when an eARC/ARC soundbar (audio system, logical address 5) appeared on the bus; the kernel/amdgpu path and `cec-ctl` still worked. Fixed in SteamOS 3.9.5. Lesson: topology changes must not silently disable the feature; handle audio-system presence explicitly.[10]
- **Wake events during suspend [FACT]:** CEC reception can stay armed while suspended (documented for `cros-ec-cec` on Steam Machine), causing wake-on-TV-remote events the settings UI couldn't disable because userspace `cecd` is dead during suspend and the kernel adapter still holds a configured logical address. Lesson: decide suspend-time policy (release logical addresses / disable adapter) deliberately.[12]
- **Hotplug races / physical-address re-acquisition [FACT/INFERENCE]:** for DP tunneling the driver ties CEC state to HPD/EDID (`drm_dp_cec` clears DPCD state when EDID is unset); for USB dongles nothing updates the physical address automatically — `cec-ctl -E <edid>` polling or a udev-triggered reconfigure unit is required. On resume, USB devices are reset (reset-resume), the `cdc_acm` driver raises no uevent when the tty line discipline is lost, so the ArchWiki workaround forces USB reconfiguration to re-trigger attach rules. State must be re-derived after every hotplug/resume rather than cached.[4][1][6]
- **Misbehaving TVs [FACT]:** some displays sample the CEC bus with microcontrollers and violate timing; broadcast messages get no ACK/retransmit, so doubling `<Standby>` and `<Active Source>` is recommended.[1]
- **Exclusive access / contention [FACT]:** `CEC_ADAP_G_PHYS_ADDR` returns `EBUSY` when another filehandle holds exclusive follower/initiator mode — only one initiator per adapter; competing daemons (e.g. Kodi via libcec, cecd, our backend) will fight over the same `/dev/cecX`.[2]
- **Feedback loops [INFERENCE]:** reacting to inbound `<Active Source>`/`<Routing Change>` by immediately re-asserting our own active source creates the classic TV↔source ping-pong; debounce and rate-limit all bus writes (kernel docs' double-broadcast advice also implies pacing).[1]

## 7. Implementation recommendation (Arch / Python backend / Qt-QML frontend)

**Backend shape [INFERENCE]:** a single rootless Python service that (a) discovers and opens `/dev/cec*` directly via `fcntl.ioctl` against `linux/cec.h` constants (no libcec dependency on the primary path), and (b) shells out to `cec-ctl` where convenient. Reference: Valve's `linux-cec-sys` maps exactly this ioctl surface into Rust, confirming the raw-ioctl approach is sufficient for a full daemon.[13]

**Packages:** `v4l-utils` (cec-ctl/cec-follower), optional `linuxconsole` (inputattach for Pulse-Eight), optional `libcec` + `python-cec` (fallback path). **[INFERENCE]**[1][17]

**Capability-detection state machine (maps directly to the required UI states):**

1. `NO_ADAPTER` — no `/dev/cec*` nodes exist (no dock attached, or dock has no CEC-capable converter). Detect: `glob('/dev/cec*')` empty. **[INFERENCE]**
2. `ADAPTER_PRESENT` — open each node, `ioctl(CEC_ADAP_G_CAPS)`; record `driver`/`name`/`capabilities` (`amdgpu` → DP-tunnel path; `pulse8_cec` → USB dongle). **[INFERENCE]**[3]
3. `NO_DISPLAY` — `ioctl(CEC_ADAP_G_PHYS_ADDR)` returns `0xffff` → nothing connected / no EDID. **[INFERENCE]**[2]
4. `TUNNEL_DEAD` (`bus_silent`) — configure logical addrs, run `cec-ctl -S`; topology shows only ourselves → converter lacks wired CEC pin. Report as *"adapter detected, but CEC is not passed through by this dock/adapter"* — never as "unsupported TV." **[INFERENCE]**[1]
5. `DISABLED_BY_USER` — everything above green but the user toggle is off; keep the adapter unconfigured so the kernel claims no logical address (avoids the suspend-wake and bus-poisoning issues in §6). **[INFERENCE]**[12]
6. `READY` — topology ≥2 devices, logical address claimed.

**Command mapping:** TV on → first send `--image-view-on` (must be the first message after wake), then `--active-source phys-addr=<ours>`; standby → `--standby` (send twice, paced); remote keys → prefer `CEC_CAP_RC` kernel input device, else parse `cec-ctl --monitor` output or run a follower-style loop. **[FACT-based]**[7][1][3]

**Permissions / udev:** stock systemd sets `SUBSYSTEM=="cec", GROUP="video"` on `/dev/cec*` nodes. **[FACT]**[20] Recommended: run the backend service as a dedicated user in group `video`, or ship `/etc/udev/rules.d/71-cec-uaccess.rules` with `SUBSYSTEM=="cec", MODE="0660", TAG+="uaccess"` for the active seat (file name must lexically precede `73-seat-late.rules`). **[INFERENCE]**[21][22] For the Pulse-Eight fallback also ship the tty attach rules + `inputattach` units and the suspend/restart unit from the kernel docs. **[FACT]**[1]

**polkit boundary [INFERENCE]:** no polkit action should be needed for steady-state operation (group/uaccess covers `/dev/cec*`); `--monitor`/`--monitor-all` require root per the man page, so confine bus sniffing to an optional debug helper (small root service or `pkexec` action), not the main backend.[7] libcec (fallback) runs fully unprivileged once group access is granted.[17]

**JSON state schema for the QML frontend [INFERENCE]:**

```json
{
  "state": "no_adapter|adapter_present|no_display|tunnel_dead|disabled_by_user|ready|error",
  "adapter": {
    "node": "/dev/cec0",
    "driver": "amdgpu",
    "name": "...",
    "path_type": "dp_aux_tunnel|usb_pulse8|native|unknown",
    "capabilities": {"phys_addr": true, "needs_hpd": false, "rc": true, "monitor_all": false}
  },
  "physical_address": "1.0.0.0",
  "logical_address": 4,
  "topology": [{"la": 0, "type": "tv", "vendor": "...", "osd_name": "..."}],
  "features": {"tv_power_on": true, "active_source": true, "tv_standby": true, "remote_passthrough": true},
  "enabled": false,
  "last_error": null,
  "notes": ["dock/adapter does not pass CEC through"]
}
```

Hard rules for UI copy: state `tunnel_dead` ⇒ "this dock/adapter does not pass HDMI-CEC through" (no hardware names beyond evidence); never display "supported TV/dock model" lists beyond the kernel's known-good chipset list. **[INFERENCE]**[1]

**Process supervision [INFERENCE]:** re-run detection on udev `add/remove`/`change` events for `SUBSYSTEM=="cec"` and on DRM hotplug; re-acquire physical address after resume (`logind` `PrepareForSleep(false)`); debounce bus writes ≥200 ms and duplicate broadcast Standby/Active Source per kernel guidance.[1]

---

## Summary of unknowns (do not paper over)

- Valve dock converter chip identity and per-model third-party dock CEC support — **[UNKNOWN]**, test per unit with `cec-ctl -S`.[1]
- Line-level Valve jupiter kernel patch documentation for dock CEC — only indirectly evidenced.[15]
- Steam Deck **OLED** docked CEC behavior on NØRD DECK OS hardware — not covered by any cited source; treat as unverified until tested on-device.

## Sources

[1] https://docs.kernel.org/admin-guide/media/cec.html — Kernel docs: HDMI CEC (admin guide)
[2] https://docs.kernel.org/6.8/userspace-api/media/cec/cec-ioc-adap-g-phys-addr.html — CEC_ADAP_G_PHYS_ADDR ioctl
[3] https://docs.kernel.org/5.3/media/uapi/cec/cec-ioc-adap-g-caps.html — CEC_ADAP_G_CAPS ioctl
[4] https://github.com/torvalds/linux/blob/204d9a62039b78714199e4e77b03d07618af1f3e/drivers/gpu/drm/display/drm_dp_cec.c — drm_dp_cec.c (DP CEC-Tunneling-over-AUX)
[5] https://cateee.net/lkddb/web-lkddb/DRM_DISPLAY_DP_AUX_CEC.html — CONFIG_DRM_DISPLAY_DP_AUX_CEC Kconfig
[6] https://wiki.archlinux.org/title/HDMI-CEC — ArchWiki HDMI-CEC
[7] https://www.mankier.com/1/cec-ctl — cec-ctl(1) man page
[8] https://manpages.debian.org/experimental/v4l-utils/cec-follower.1 — cec-follower(1) man page
[9] https://steamcommunity.com/games/1675200/announcements/detail/4676514574283544995 — SteamOS 3.6.19 Stable Release notes
[10] https://github.com/ValveSoftware/SteamOS/issues/2968 — SteamOS issue #2968 (cecd/eARC)
[11] https://github.com/ValveSoftware/SteamOS/issues/2817 — SteamOS issue #2817 (bus poisoning)
[12] https://github.com/ValveSoftware/SteamOS/issues/2626 — SteamOS issue #2626 (CEC wake)
[13] https://github.com/evlaV/cecd — Valve linux-cec / cecd repo (evlaV mirror)
[14] https://crates.io/crates/cecd — cecd on crates.io (repo: gitlab.steamos.cloud/holo/linux-cec)
[15] https://github.com/Lolzen/io-packages/wiki/Kernel — io-packages Kernel wiki (Deck kernel config)
[16] https://github.com/Lolzen/io-packages/wiki/Milestones — io-packages Milestones wiki (dock CEC passthrough)
[17] https://support.pulse-eight.com/support/solutions/articles/30000053023-cec-adapter-setting-up-libcec-on-linux — Pulse-Eight libcec setup
[18] https://pulse-eight.github.io/libcec/python — libcec Python API docs
[19] https://support.pulse-eight.com/support/solutions/articles/30000053058-cec-adapter-linux-permission-denied-on-dev-ttyacm0 — Pulse-Eight ttyACM0 permissions
[20] https://github.com/systemd/systemd/commit/4e15a7343cb389e97f3eb4f49699161862d8b8b2 — systemd 50-udev-default.rules: cec GROUP=video
[21] https://wiki.archlinux.org/title/Udev — ArchWiki udev (uaccess)
[22] https://github.com/TedVanderfeen/nvidia-dp-cec/blob/main/docs/install.md — nvidia-dp-cec install docs (uaccess/cecd EACCES)
[24] https://github.com/trainman419/python-cec — python-cec bindings
