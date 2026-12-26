# NØRD AURORA DESIGN SYSTEM

Authoritative design specification for **NØRD DESKTOP (Project Aurora)** on **NØRD DECK OS** (Steam Deck LCD Jupiter, 1280×800 7-inch 60 Hz display + docked external monitors).

---

## 1. Design Intelligence & Pinned References

This system translates native-OS craft principles from five audited open-source references into native **Qt 6 / QML / Quickshell** (zero web technologies):

| Reference | Pinned Revision | License | Role in Aurora |
| :--- | :---: | :---: | :--- |
| `pbakaus/impeccable` | `23bc80791c07` | Apache-2.0 | Primary audit, craft floor, native scoring rubric |
| `anthropics/skills` (`frontend-design`) | `719bc4d77075` | Apache-2.0 | Art direction, copy discipline, anti-slop calibration |
| `emilkowalski/skills` (`animate`, `animation-performance`, `apple-design`) | `82d613b20ae1` | MIT | Purposeful motion curves, interruption, reduced-motion |
| `nextlevelbuilder/ui-ux-pro-max-skill` | `6ee57c6a2942` | MIT | Brand consistency and visual hierarchy checks |
| `Leonxlnx/taste-skill` | `033b4aa63209` | MIT | Visual restraint and tactile clarity |

---

## 2. Design Direction

**Aesthetic:** Scandinavian industrial minimalism — quiet hardware instrumentation rather than a generic SaaS dashboard.

- **Inspired by (not copied from):** SteamOS Gaming Mode (controller-first focus & button hints), Apple macOS / iPadOS (spatial clarity & tonal layering), PlayStation 5 (confident dark hierarchy), GNOME Adwaita (restraint & legible sans-serif typography), Teenage Engineering (honest hardware labels & tactile precision), modern automotive HUDs (instant glanceability at arm's length).
- **Explicitly banned anti-patterns:**
  - Monospace fonts used as decorative "tech" UI copy (monospace is strictly for kernel versions, BIOS strings, watts, and numeric readouts).
  - Generic ALL-CAPS labels (`AUTO`, `HANDHELD`), eyebrow kickers above headings, or middle-dot metadata strings (`A · B · C`).
  - Broken Nerd Font glyphs standing in for icons — every bar widget and dock entry uses authored SVG icons with consistent stroke weight.
  - Nested rounded cards, decorative gradients everywhere, gratuitous blur/glassmorphism, or glowing neon borders.
  - Fabricated hardware metrics or simulated controls.

---

## 3. Color System (Tonal Depth)

Depth is communicated through **tonal surface steps** and **1 px hairline structural borders** — never heavy drop shadows or frosted glass.

| Token | Hex | Role |
| :--- | :---: | :--- |
| `bgCanvas` | `#060D18` | Deepest window canvas / void |
| `bgRail` | `#0A1424` | Navigation rail, top bar, dock base |
| `bgSurface` | `#0F1D33` | Elevated control group / interactive tile |
| `bgSurfaceHover` | `#162A47` | Pointer hover or secondary pressed state |
| `bgSurfaceActive` | `#1C365C` | Selected non-accent row |
| `borderSubtle` | `#1C2F4C` | 1 px structural separator & container hairline |
| `borderFocus` | `#6EB0FF` | 2 px high-visibility controller/keyboard focus ring |
| `textPrimary` | `#F0F5FC` | Primary ice-white copy (contrast > 14:1 on canvas) |
| `textSecondary` | `#9BB0CE` | Supporting copy tinted from navy hue (contrast > 7:1) |
| `textMuted` | `#667B9C` | Metadata, hints, disabled labels (contrast ≥ 4.5:1) |
| `accent` | `#2E7CFF` | Restrained electric blue — primary action & active state |
| `accentHover` | `#478EFF` | Primary action hover |
| `accentPressed` | `#2164D6` | Primary action press |
| `accentSoft` | `#142D54` | Tinted accent surface for badges/active pills |
| `success` | `#34C77B` | Active/verified hardware state (e.g. Secure Boot ON) |
| `warning` | `#F0A83A` | Caution / battery low |
| `danger` | `#E55365` | Destructive / shutdown action text |
| `dangerSurface` | `#2E141D` | Destructive button fill |

---

## 4. Typography

- **UI Family:** `Adwaita Sans` (clean humanist/geometric sans-serif installed on NØRD DECK OS).
- **Technical / Data Family:** `JetBrainsMono Nerd Font` — reserved strictly for kernel versions, BIOS identifiers, percentages/watts, and keycap hints.

| Token | Size (px) | Weight | Usage |
| :--- | :---: | :---: | :--- |
| `typeDisplay` | `24` | Bold (`700`) | Page header in Control Center |
| `typeTitle` | `17` | DemiBold (`600`) | Section headers, popup titles |
| `typeBody` | `14` | Normal (`400`) | Primary control labels, descriptions (7" legible) |
| `typeLabel` | `13` | Medium (`500`) | Segmented controls, list items, secondary buttons |
| `typeCaption` | `12` | Normal (`400`) | Hardware telemetry, controller footer hints |

---

## 5. Spacing, Radii & Ergonomics

- **Base grid:** `4 px` / `8 px` (`spaceXS: 4`, `spaceSM: 8`, `spaceMD: 12`, `spaceLG: 16`, `spaceXL: 24`, `spaceXXL: 32`).
- **Radii:** Hierarchy-aware — `radiusSM: 8` (pills, switches, keycaps), `radiusMD: 12` (controls, list rows), `radiusLG: 16` (panels, popups). Never one uniform radius on everything.
- **Touch targets (hard floor):**
  - Standard interactive control: **`≥ 44 px`** height/width.
  - Primary handheld action (sidebar nav, segmented mode switches, Return to Gaming Mode): **`48–52 px`** height.

---

## 6. Motion Design (Emil Kowalski Principles in QML)

Target: **Steam Deck LCD 60 Hz (`16.7 ms` frame budget)**. Only GPU-composited properties (`opacity`, `scale`, `x`/`y`, `color`) are animated — never layout geometry (`width`/`height`) on hot paths.

| Interaction | Duration | Curve (QML) | Notes |
| :--- | :---: | :---: | :--- |
| Press feedback | `110 ms` | `Easing.OutQuint` | Subtle `scale: 0.97` on press, instant release |
| Hover / focus ring | `130 ms` | `Easing.OutCubic` | Interruptible `Behavior` (never keyframes) |
| Popup / menu enter | `170 ms` | `Easing.OutQuint` | `opacity: 0 → 1` + `scale: 0.96 → 1.0` (never `scale: 0`) |
| Tab / view crossfade | `150 ms` | `Easing.OutCubic` | Subtle opacity + 6 px vertical settle |
| Frequent keyboard toggle | `0 ms` | None | Instant response for high-frequency actions |
| **Reduced Motion** | `0 ms` / opacity-only | `Easing.Linear` | Honored globally via `~/.config/nord/desktop.json` (`"reduced_motion": true`) |

---

## 7. Handheld-First Controller Navigation

- **Visible 2 px `#6EB0FF` focus ring** on every focused control.
- **Context footer bar** in Control Center displaying live button legends (`D-Pad` Navigate · `A` Select · `B` Close · `L1/R1` Section).
- **Non-exclusive `evdev` mapper** (`nord-deck-input`) with analog stick deadzone, initial repeat delay (`380 ms`) + steady repeat (`110 ms`), and strict Desktop-only guard (`HYPRLAND_INSTANCE_SIGNATURE`).

---

## 8. Before-Overhaul Audit Summary (Phase 1)

Physical screenshots captured on `2026-12-26` prior to redesign revealed:
1. **[P0] Broken Nerd Font glyphs in bar plugins** — `nord.quick-settings` rendered `"A"` instead of a settings icon. **Fix:** Replace with authored crisp 1.75 px SVG icons.
2. **[P1] Generic duplicate dock icons** — `nord-return-to-gaming` and `nord-control-center` rendered identical fallback squares. **Fix:** Author dedicated NØRD SVG app icons in `/usr/share/icons/hicolor/scalable/apps/`.
3. **[P1] Monospace UI + flat ungrouped Control Center** — Control Center inherited monospace everywhere, used ALL-CAPS buttons, lacked sliders/switches, focus rings, and controller hints. **Fix:** Full redesign using `NordTokens.qml` + `Adwaita Sans`.
4. **[P1] Generic anime wallpaper + noisy startup notifications** — Stock Omarchy `Nord` wallpaper clashed with NØRD industrial identity. **Fix:** Original NØRD Aurora geometric topographic wallpaper.

Initial Impeccable Native Audit Score (Before): **10 / 20** (Acceptable — significant visual & craft gaps). Target after 3 refinement passes: **≥ 17 / 20**.
