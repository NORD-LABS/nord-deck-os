<div align="center">

![NØRD DECK OS — The handheld experience. Reimagined.](assets/branding/hero-banner.svg)

<br />

[![Status](https://img.shields.io/badge/Status-Alpha%20·%20Hardware%20Validated-2E7CFF?style=for-the-badge&labelColor=0A1628)](docs/hardware-matrix.md)
[![Base](https://img.shields.io/badge/Base-Arch%20Linux-1793D1?style=for-the-badge&logo=archlinux&logoColor=F2F6FC&labelColor=0A1628)](https://archlinux.org)
[![Desktop](https://img.shields.io/badge/Desktop-Omarchy%20·%20Hyprland-2E7CFF?style=for-the-badge&logo=hyprland&logoColor=F2F6FC&labelColor=0A1628)](https://omarchy.org)
[![Kernel](https://img.shields.io/badge/Kernel-linux--cachyos--deckify-0A1628?style=for-the-badge&logo=linux&logoColor=2E7CFF&labelColor=060D18)](docs/deck-hardware-findings.md)
[![Target](https://img.shields.io/badge/Hardware-Steam%20Deck%20LCD-F2F6FC?style=for-the-badge&logo=steamdeck&logoColor=2E7CFF&labelColor=0A1628)](docs/hardware-matrix.md)
[![AI-Built](https://img.shields.io/badge/AI--Built-~100%25%20Code%20·%20Human%20Directed-2E7CFF?style=for-the-badge&labelColor=0A1628)](#-built-with-ai--transparency)
[![License](https://img.shields.io/badge/License-GPL--3.0-8FA3C4?style=for-the-badge&labelColor=0A1628)](LICENSE)

<h3><strong>The handheld experience. Reimagined.</strong></h3>

<p>
  An <strong>Omarchy-powered Arch Linux</strong> distribution crafted for the Steam Deck — combining<br />
  Valve's real <strong>Gamescope Gaming Mode</strong> with a blazing-fast <strong>Hyprland</strong> desktop.
</p>

<p>
  <a href="#-why-nørd-deck-os-over-steamos"><strong>Why NØRD DECK OS?</strong></a> ·
  <a href="#-two-personalities-one-machine">Dual Mode</a> ·
  <a href="#-architecture">Architecture</a> ·
  <a href="#-hardware-compatibility">Hardware</a> ·
  <a href="#-download-build--install"><strong>Download &amp; Install</strong></a> ·
  <a href="#-roadmap">Roadmap</a> ·
  <a href="#-built-with-ai--transparency">Built with AI</a> ·
  <a href="docs/getting-started.md">Docs</a>
</p>

</div>

---

> [!WARNING]
> **Development status: `v0.3.0-alpha.1` (Alpha · Hardware-Validated on Steam Deck LCD; OLED untested).** Installed and running on a real **Steam Deck LCD (Aerith)** since `2026-12-26`: Gaming Mode (Gamescope + Steam GamepadUI), Desktop Mode (Aurora 2.0 Pistachio / Hyprland + 7 native Qt 6/QML NØRD apps), NØRD Update 2.0 (signed Manifest V2 + Btrfs/ESP transactional rollback), bidirectional session switching, EC/fan control, touchscreen, gyro, internal DSP audio, Secure Boot, and Wi-Fi are validated on physical hardware. Review [Known Issues](docs/known-issues.md) and [Trust Architecture](docs/trust-architecture.md) before installing.
>
> **Next: `v0.4.0-alpha.1` — Project Sage (Nightly channel, development).** Signed OTA published to the **Nightly channel only** (`release_seq=3`), VM-validated end-to-end (real baseline→upgrade→rollback→re-apply, zero mocks — see [`docs/sage/SAGE-OTA-VALIDATION.md`](docs/sage/SAGE-OTA-VALIDATION.md)). Hardware-dependent features (Bluetooth wake, HDMI-CEC, performance profiles) are implemented behind explicit opt-ins and remain **pending physical validation** ([test plan](docs/sage/SAGE-HARDWARE-TEST-PLAN.md)). Beta and Stable channels are unchanged; no automatic installation ever occurs — installation is a manual, owner-driven decision.

---

## ⚡ Two Personalities. One Machine.

NØRD DECK OS turns your Steam Deck into a true dual-mode handheld without compromising either side:

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🎮 Gaming Mode</h3>
      <p><strong>The authentic console experience — zero emulation layers.</strong></p>
      <ul>
        <li>Official Valve Steam client running <code>-gamepadui -steamos3</code> inside a dedicated <strong>Gamescope</strong> micro-compositor session</li>
        <li>Instant autologin via <code>greetd</code>, controller-first navigation, Steam Input, gyro, rear paddles (L4/R4/L5/R5), and Quick Access Menu</li>
        <li>Not Big Picture in a window — a real session compositor, exactly like SteamOS</li>
        <li>Pre-wired for <strong>Decky Loader</strong>, <strong>Heroic</strong>, <strong>Lutris</strong>, <strong>MangoHud</strong>, <strong>GameMode</strong>, <strong>Moonlight</strong>, and <strong>Sunshine</strong></li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>🖥️ Desktop Mode (NØRD DESKTOP · Aurora)</h3>
      <p><strong>A handheld-native Wayland desktop — zero web dashboards.</strong></p>
      <ul>
        <li>Powered by <strong>Hyprland</strong> (via <code>uwsm</code>) and native <strong>Omarchy / Quickshell</strong> QML plugins (≥44px touch targets)</li>
        <li><strong>Adaptive profiles</strong> (<code>nord-adaptive-profile</code>): switches automatically between <em>Handheld</em> (1280×800) and <em>Workstation</em> when docked to an external monitor</li>
        <li>Native <strong>Quick Settings</strong>, <strong>Multitasking Overview</strong>, <strong>NØRD Control Center</strong>, and non-exclusive Desktop controller navigation (<code>nord-deck-input</code>) that never interferes with Gaming Mode</li>
        <li>Full mutable <strong>Arch Linux</strong> environment — <code>pacman</code>, AUR, Flatpak, SSH, dev tools, and one-command rollback (<a href="DESIGN.md">design system</a> · <a href="docs/nord-desktop-aurora.md">docs &amp; screenshots</a>)</li>
      </ul>
    </td>
  </tr>
</table>

Switch between modes in either direction — from Steam's **"Switch to Desktop"** menu, the **"Return to Gaming Mode"** desktop launcher, or a single command:

```sh
nord-session-select gaming     # → Gamescope + Steam GamepadUI
nord-session-select desktop    # → Omarchy + Hyprland desktop
```

---

## ✨ NØRD BOOT — Pistachio Edition & Aurora Desktop

<div align="center">

![NØRD BOOT — Pistachio Edition](assets/screenshots/nord-boot-pistachio-preview.png)

*Native Plymouth boot splash (`nord-pistachio`) in solid Pistachio (`#D5E2B4`) and Dark Olive (`#20291B`) — native 1280×800 landscape, responsive scaling for external displays, diagnostic `Esc` logs and Secure Boot signatures preserved ([docs](docs/nord-boot-pistachio.md)).*

</div>

| Desktop Mode (`NØRD DESKTOP · Aurora`) | NØRD Settings (`Display & Profile`) |
| :---: | :---: |
| ![Aurora Desktop](assets/screenshots/aurora-desktop.png) | ![NØRD Settings](assets/screenshots/aurora-settings-display.png) |

---

## 🏆 Why NØRD DECK OS over SteamOS?

SteamOS is a fantastic console OS — right up until you want to **actually own your hardware**. Its immutable read-only filesystem wipes system changes on every update, its Arch base is frozen months behind upstream, and Desktop Mode drops you into a heavy KDE Plasma session that wasn't built for speed or minimalism.

**NØRD DECK OS keeps everything that makes SteamOS great in Gaming Mode, and replaces everything that holds it back.**

| Dimension | NØRD DECK OS | SteamOS |
| :--- | :--- | :--- |
| **Gaming Mode** | ✅ Real `gamescope` session + official `steam -gamepadui -steamos3` | ✅ Real `gamescope` session + official `steam -gamepadui` |
| **Desktop Environment** | ⚡ **Omarchy + Hyprland** — lightweight Wayland tiling, fluid animations, modern themes & video wallpapers | 🐢 **KDE Plasma** — traditional, heavier desktop shell |
| **System Ownership** | 🔓 **Mutable Arch Linux** — install packages with `pacman`/AUR, configure `/etc`, nothing gets wiped on update | 🔒 **Immutable rootfs** — `steamos-readonly disable` breaks or resets on every OS update |
| **Package & Driver Freshness** | 🚀 **Rolling release** — latest Mesa/RADV, Vulkan, PipeWire, Wayland, and CLI/dev tooling | 📦 **Frozen snapshot (`holo`)** — lags behind upstream Linux graphics and tooling |
| **Kernel** | ⚙️ **`linux-cachyos-deckify`** — modern CachyOS Handheld kernel with scheduler tuning + Valve EC/fan/panel patches built in | 🧩 **`linux-neptune`** — older Valve-maintained kernel branch |
| **Gaming Ecosystem Out of the Box** | 🎯 Steam, Decky Loader, Heroic, Lutris, MangoHud, GameMode, Moonlight, Sunshine, ProtonUp-Qt, EmuDeck deps | 🎮 Steam + Discover/Flatpak (manual setup for most tools) |
| **NØRD SECURE BOOT (EAC Linux v2 / Fortnite)** | 🧪 **Optional reversible dual-boot** (`NORD SECURE BOOT`: `linux-cachyos-eac` + signed `systemd-boot` + AEAD rescue USB, [Final Gate](docs/reviews/nord-secure-boot-final-gate.md), no bypass) | ❌ No Secure Boot / no EAC Linux v2 path |
| **Build & Recovery Transparency** | 🛠️ **100% open `archiso` recipe**, reproducible local builds, offline install cache, `ERASE-INTERNAL` guard & `nord-recovery` | 🧊 Opaque recovery image |
| **Honest Trade-offs** | ⚠️ Alpha; no `steamos-manager` yet (use Gamescope limiter / `ryzenadj` / PowerTools); OLED is Phase 8 | ✅ Official Valve support; OLED, HDR & QAM TDP/BIOS UI out of the box |

### What that means in practice

1. **Zero-compromise Gaming Mode** — You don't trade away Valve's GamepadUI, Steam Input, haptics, gyro, or Gamescope frame pacing. You get the real thing.
2. **No more "update wiped my setup" tax** — Install VPNs, Tailscale, Sunshine, dev toolchains, custom udev rules, or AUR packages once. They stay.
3. **A desktop you actually want to dock** — Plug your Deck into a monitor and keyboard and you have a sleek, fast **Omarchy / Hyprland** Linux workstation instead of a sluggish fallback desktop.
4. **Modern handheld kernel** — `linux-cachyos-deckify` eliminates the boot stalls and SPI log spam seen on vanilla mainline while keeping Valve's EC, fan, and panel support native.
5. **Built for safety** — The installer refuses to touch microSD cards, demands typing `ERASE-INTERNAL` before partitioning NVMe, caches packages for offline installs, and leaves Valve's official SteamOS recovery always one USB stick away.

---

## 🧱 Architecture

```mermaid
flowchart TB
    BOOT["systemd-boot (UEFI)"]
    GREETD["greetd (autologin · deck)"]
    LAUNCH["nord-session-launcher<br/>reads /etc/nord/session.conf"]
    TUI["tuigreet<br/>(manual session pick on logout)"]

    GM["🎮 Gaming Mode<br/>gamescope → steam -gamepadui -steamos3"]
    DM["🖥️ Desktop Mode<br/>uwsm → Hyprland + Omarchy Shell + squeekboard"]

    HW["⚙️ Hardware Layer · Steam Deck LCD (Aerith)<br/>linux-cachyos-deckify · steamdeck-dsp · jupiter-fan-control · steam-powerbuttond · ryzenadj"]
    BASE["🐧 Base · Arch Linux (core/extra/multilib) + Omarchy + nord-local"]

    BOOT --> GREETD
    GREETD -->|initial_session| LAUNCH
    GREETD -.->|on logout| TUI
    LAUNCH -->|session=gaming| GM
    LAUNCH -->|session=desktop| DM
    GM --> HW
    DM --> HW
    HW --> BASE

    style BOOT fill:#0A1628,stroke:#2E7CFF,color:#F2F6FC
    style GREETD fill:#0A1628,stroke:#2E7CFF,color:#F2F6FC
    style LAUNCH fill:#0B1830,stroke:#2E7CFF,color:#F2F6FC
    style TUI fill:#060D18,stroke:#8FA3C4,color:#8FA3C4
    style GM fill:#0B1830,stroke:#2E7CFF,color:#F2F6FC
    style DM fill:#0B1830,stroke:#2E7CFF,color:#F2F6FC
    style HW fill:#060D18,stroke:#8FA3C4,color:#F2F6FC
    style BASE fill:#060D18,stroke:#8FA3C4,color:#F2F6FC
```

Full architectural breakdown and package list live in [docs/architecture.md](docs/architecture.md) and [docs/driver-manifest.md](docs/driver-manifest.md).

<details>
<summary><strong>📦 What's included out of the box</strong> (click to expand)</summary>

- **Kernel & Hardware:** `linux-cachyos-deckify`, `linux-firmware`, `amd-ucode`, `steamdeck-dsp` (speaker/mic UCM & DSP), `jupiter-fan-control`, `steam-powerbuttond`, `ryzenadj`, `fwupd`, `99-steamdeck.rules`
- **Graphics & Gaming:** `mesa` / `vulkan-radeon` (32 & 64-bit RADV + VA-API), `gamescope`, `steam`, `mangohud`, `gamemode`, `heroic-games-launcher-bin`, `lutris`, `wine-staging`, `moonlight-qt`, `sunshine-bin`, `flatpak` (+ ProtonUp-Qt & Decky Loader on first boot), EmuDeck prerequisites
- **Desktop & Shell:** `omarchy`, `hyprland`, `uwsm`, `owe` (Omarchy Wallpaper Engine), `squeekboard`, `greetd` + `tuigreet`, `pipewire` / `wireplumber`, `networkmanager`, `bluez` / `bluetui`, `brightnessctl`
- **Recovery Toolset:** `nord-recovery`, `btrfs-progs`, `cryptsetup`, `ddrescue`, `testdisk`, `smartmontools`, `nvme-cli`

</details>

---

## 📊 Project Status

| Area | Status | Notes |
| :--- | :---: | :--- |
| **ISO Build** | ✅ | Reproducible `archiso` build; QEMU-validated (`2026-12-25/26`) |
| **Gaming Mode** | ✅ | Validated on hardware (Gamescope + GamepadUI, LCD + docked TV) |
| **Desktop Mode** | ✅ | Validated on hardware (Hyprland, LCD rotation, animated wallpaper) |
| **Session Switching** | ✅ | Bidirectional (`Switch to Desktop` + desktop launcher + CLI) |
| **Deck Hardware Layer** | ✅ | EC/fan/battery, touchscreen, gyro, internal audio & Wi-Fi validated |
| **Installer** | ✅ | Validated end-to-end on hardware (offline cache + `ERASE-INTERNAL` guard) |
| **Decky Loader** | 🔄 | First-boot installer integrated; individual plugins unaudited on hardware |
| **Fortnite / EAC v2** | 🧪 | Conditional reversible dual-boot path documented; awaiting owner approval |
| **Public Release ISO** | ✅ | Signed [`v0.3.0-alpha.1`](https://github.com/NORD-LABS/nord-deck-os/releases/tag/v0.3.0-alpha.1) pre-release live via [`deck.iso-nord.ca`](https://deck.iso-nord.ca/) + signed Beta OTA repository |

---

## 🧩 Hardware Compatibility

- **Supported now:** **Steam Deck LCD (Aerith)** — validated on real hardware.
- **Planned:** **Steam Deck OLED (Galileo)** — **not supported yet** (Phase 8 on the [roadmap](ROADMAP.md)).

Nothing is claimed working until verified on physical hardware. See the full feature-by-feature breakdown and validation checklist in [docs/hardware-matrix.md](docs/hardware-matrix.md).

> [!NOTE]
> **Fortnite / EAC Linux v2: conditional path.** EAC Linux v2 (live since Dec 2026) requires Secure Boot + a distro-signed kernel. The Deck passes 5 of 8 requirements out of the box; the remaining three require a reversible Secure Boot setup with `linux-cachyos-eac` as a separate boot entry. Full pre-flight report: [docs/fortnite-report.md](docs/fortnite-report.md) & [docs/fortnite-eac-preflight.md](docs/fortnite-eac-preflight.md). **No anti-cheat bypass is provided or endorsed.**

---

## 🚀 Download, Build & Install

### Direct ISO Download (`v0.3.0-alpha.1` · Signed Alpha Pre-Release · Steam Deck LCD)

| File | Size | SHA-256 &amp; Signature |
| :--- | :---: | :--- |
| [**`nord-deck-os-0.3.0-alpha.1-x86_64.iso`**](https://deck.iso-nord.ca/nord-deck-os-0.3.0-alpha.1-x86_64.iso) | `5.01 GiB` | [`ISO-SHA256SUMS`](https://deck.iso-nord.ca/ISO-SHA256SUMS) (`db3fac5c…9732`) · [`.asc`](https://deck.iso-nord.ca/nord-deck-os-0.3.0-alpha.1-x86_64.iso.asc) |
| [`nord-deck-os-2026.12.26-x86_64.iso`](https://deck.iso-nord.ca/nord-deck-os-2026.12.26-x86_64.iso) *(legacy rollback)* | `5.25 GiB` | [`SHA256SUMS`](https://deck.iso-nord.ca/SHA256SUMS) (`b0ae0ec4…35449`) |

Verify GPG signature and SHA-256 after downloading:

```sh
curl -LO https://deck.iso-nord.ca/nord.gpg
curl -LO https://deck.iso-nord.ca/ISO-SHA256SUMS
curl -LO https://deck.iso-nord.ca/ISO-SHA256SUMS.asc
gpg --import nord.gpg
gpg --verify ISO-SHA256SUMS.asc ISO-SHA256SUMS
sha256sum -c --ignore-missing ISO-SHA256SUMS
```

Already running NØRD DECK OS? Upgrade in-place without reinstalling via **NØRD Update 2.0**:

```sh
nord-update channel beta
nord-update check
nord-update apply
```

> [!NOTE]
> Hosted on our self-hosted NØRD mirror ([`deck.iso-nord.ca`](https://deck.iso-nord.ca/), HTTP Range resumable) because the full offline-capable ISO (987 pre-staged packages) exceeds GitHub Releases' 2 GiB per-file limit. Official GitHub Pre-Release with signed packages, SBOM &amp; checksums: [`v0.3.0-alpha.1`](https://github.com/NORD-LABS/nord-deck-os/releases/tag/v0.3.0-alpha.1). Review [Security Model](docs/security-model.md), [Trust Architecture](docs/trust-architecture.md), and [Known Issues](docs/known-issues.md) before flashing.

### Build from Source

You can also build the exact same ISO locally on any Arch Linux host (`archiso`, ~15 GB free space, network):

```sh
git clone https://github.com/NORD-LABS/nord-deck-os.git
cd nord-deck-os

./scripts/build.sh        # → out/*.iso + SHA256SUMS + logs/
./scripts/validate-vm.sh  # → UEFI smoke-test boot in QEMU
./scripts/write-usb.sh    # → verified USB writer with safety guards
```

### Installing on your Steam Deck

Read the [Installation Guide](docs/install-guide.md) and complete the [Backup & Migration Plan](docs/backup-migration.md) first. The guided installer (`nord-install`) is built with hard safety rails:

- **Hard-blocks microSD targets** so you can never wipe your game library card by mistake
- **Requires typing `ERASE-INTERNAL`** before touching the internal NVMe drive
- **Supports offline installation** directly from the ISO's staged package cache
- **Built-in recovery:** boot the USB stick and run `nord-recovery` ([docs/recovery-guide.md](docs/recovery-guide.md)) — and Valve's official SteamOS recovery image always remains an escape hatch

---

## 🗺️ Roadmap

| Phase | Milestone | Status |
| :---: | :--- | :---: |
| **1** | Bootable UEFI ISO (`archiso`, reproducible build, QEMU validation) | 🔄 |
| **2** | Steam Deck LCD hardware layer (EC, fan, DSP audio, gyro, power button) | 🔄 |
| **3** | Gaming Mode integration (`greetd` → `gamescope` → Steam GamepadUI) | 🔄 |
| **4** | Omarchy desktop integration (Hyprland, UWSM, `squeekboard`, branding) | 🔄 |
| **5** | Decky Loader & plugin suite verification | 📋 |
| **6** | Guided installer, offline cache & `nord-recovery` | 🔄 |
| **7** | Performance, frame pacing, TDP curves & zram tuning | 📋 |
| **8** | Steam Deck OLED (Galileo) support + HDR | 📋 |
| **9** | Signed package repo & `v1.0.0` public release ISO | 📋 |

Full task checklist in [ROADMAP.md](ROADMAP.md).

---

## 🧠 Key Engineering Decisions

<details>
<summary><strong>Why these technical choices were made</strong> (updated 2026-12-26)</summary>

- **Kernel (`linux-cachyos-deckify`):** Chosen after mainline + `steamdeck-dkms` showed nondeterministic boot stalls and SPI0 log spam on real Deck LCD hardware. `deckify` ships Valve's handheld patches (EC sensors, fan, panel handling) directly in-tree and eliminated both issues. An optional `linux-cachyos-eac` second boot entry is supported for EAC Linux v2 testing.
- **Audio (`steamdeck-dsp`):** Required for working internal speakers and microphone via Valve's UCM/DSP pipeline.
- **No HHD (Handheld Daemon):** Deck controls are natively handled by `hid-steam` + Steam Input; HHD targets non-Valve handhelds.
- **No `steamos-manager` (yet):** Not packaged for Arch, so Valve's QAM TDP/framerate sliders aren't present — cleanly mitigated by Gamescope's frame limiter, `ryzenadj`, and Decky PowerTools.

</details>

---

## 🤖 Built with AI — Transparency & Credits

**~100% of the code, scripts, ISO profile, branding SVGs, and documentation in this repository were written, audited, and refined with AI coding agents** — under **100% human direction, product vision, and physical hardware validation** on a real Steam Deck LCD.

We believe in radical transparency about how modern open-source software is built.

### AI Share Breakdown

| Layer | AI-Generated | Human Role |
| :--- | :---: | :--- |
| **OS Profile, Scripts & Installer** (`profile/`, `scripts/`, `nord-*`) | **~100%** | Requirements, architecture decisions, safety gates |
| **Documentation & Technical Audits** (`README.md`, `docs/`, `docs/reviews/`) | **~100%** | Fact-checking, final editorial review |
| **Brand Identity & Vector Assets** (`assets/branding/*.svg`) | **~100%** | Creative direction, aesthetic standards, typography choice |
| **Physical Hardware Validation** (Steam Deck LCD flashing & live testing) | **0%** | **100% Human** — flashing, booting, gaming, and verifying on real hardware |

### Models & Companies Credited

| Company | Models / Agents | Contribution to NØRD DECK OS |
| :--- | :--- | :--- |
| <img src="assets/branding/logos/anthropic.svg" width="18" height="18" alt="Anthropic" valign="middle" /> &nbsp;<img src="assets/branding/logos/claude.svg" width="18" height="18" alt="Claude" valign="middle" /> &nbsp;[**Anthropic**](https://www.anthropic.com) | **Claude** (`Claude Code` — Opus / Sonnet) | Core `archiso` build system, `nord-install`, `nord-recovery`, `greetd`/Gamescope/Hyprland session plumbing, `linux-cachyos-deckify` integration, QEMU & hardware debugging |
| <img src="assets/branding/logos/gemini.svg" width="18" height="18" alt="Google DeepMind Gemini" valign="middle" /> &nbsp;[**Google DeepMind**](https://deepmind.google) | **Gemini** (`Antigravity` / Gemini models) | Independent EAC / Secure Boot trust-chain audit ([audit report](docs/reviews/eac-audit-2026-12-26.md)), rescue USB security fixes, README redesign, and flat-vector **Ø** brand identity |
| <img src="assets/branding/logos/openai.svg" width="18" height="18" alt="OpenAI" valign="middle" /> &nbsp;[**OpenAI**](https://openai.com) | **Codex / GPT** | Development assistance, research, and workflow support across the NØRD LABS ecosystem |
| <img src="assets/branding/logos/nousresearch.svg" width="18" height="18" alt="Nous Research" valign="middle" /> &nbsp;[**Nous Research**](https://nousresearch.com) | **Hermes Agent** | Initial EAC Linux v2 / Fortnite pre-flight research and draft setup scripts (independently audited afterwards) |
| <img src="assets/branding/logos/moonshot.svg" width="18" height="18" alt="Moonshot AI" valign="middle" /> &nbsp;<img src="assets/branding/logos/kimi.svg" width="18" height="18" alt="Kimi" valign="middle" /> &nbsp;[**Moonshot AI**](https://www.moonshot.cn) | **Kimi K3** | Engineering assistance, research, and agentic workflow contributions |

### What Was Built with AI

- **ISO & Build Pipeline:** `archiso` profile, offline package cache staging, reproducible build, QEMU UEFI validation, and guarded USB writer (`scripts/build.sh`, `validate-vm.sh`, `write-usb.sh`).
- **Installer & Recovery:** Guided `nord-install` with `ERASE-INTERNAL` confirmation & microSD hard-block, plus `nord-recovery`.
- **Dual-Mode Sessions:** `greetd` autologin, Gamescope + official Steam GamepadUI, Omarchy + Hyprland + `squeekboard`, and bidirectional `nord-session-select`.
- **Hardware & Security:** Steam Deck LCD integration (`linux-cachyos-deckify`, `steamdeck-dsp`, `jupiter-fan-control`, `steam-powerbuttond`, udev rules), script reviews, and EAC Linux v2 dual-boot research & scripts.
- **Docs & Branding:** Hardware compatibility matrix, architecture/recovery/install guides, and the complete flat-vector SVG identity in `assets/branding/`.

> [!NOTE]
> **No affiliation.** NØRD DECK OS is an independent open-source project by NØRD LABS. It is **not affiliated with, sponsored by, or endorsed by Anthropic, Google / Google DeepMind, OpenAI, Nous Research, Moonshot AI, Valve, or Omarchy**. All company names, model names, and logos are trademarks of their respective owners and are displayed solely for transparent attribution.

---

## 🤝 Contributing & Acknowledgments

Issues, PRs, and **real hardware validation reports** are welcome — start with [CONTRIBUTING.md](CONTRIBUTING.md). Report security vulnerabilities via [SECURITY.md](SECURITY.md).

Built on the shoulders of [Arch Linux](https://archlinux.org), [Omarchy](https://omarchy.org), [Hyprland](https://hypr.land), [CachyOS](https://cachyos.org), [Valve's Gamescope & Steam](https://github.com/ValveSoftware), [SteamDeckHomebrew](https://github.com/SteamDeckHomebrew), and the handheld-Linux community (Bazzite, ChimeraOS). Full attribution and licenses live in [docs/upstream-dependencies.md](docs/upstream-dependencies.md).

## 📄 License

[GPL-3.0](LICENSE) for the build system, scripts, and configuration. Branding assets in `assets/branding/` are original works of the project; upstream components retain their respective licenses.

<br />

<div align="center">
  <img src="assets/branding/wordmark-horizontal.svg" alt="NØRD DECK OS" width="260" />
  <br /><br />
  <img src="assets/branding/logos/works-with-steam-deck.svg" alt="Works with Steam Deck™ — Valve" width="420" />
  <br />
  <sub>Steam® and Steam Deck™ are trademarks and/or registered trademarks of Valve Corporation in the U.S. and/or other countries. Independent project — not affiliated with or endorsed by Valve Corporation.</sub>
</div>
