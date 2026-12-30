# AURORA 4.0 — Moss design system (PROJECT MOSS Phase 7)

Scope: visual refresh of the existing Aurora 3.0 QML stack
(`profile/airootfs/usr/share/nord/aurora/`: 7 apps + control-center +
shared `Nord/` tokens & components). Qt/QML native, no Electron, no
SteamOS-clone. Pistachio and Sage themes stay selectable; existing users
are NEVER migrated forcibly.

## Palette (measured, not vibes)

WCAG 2.1 contrast ratios computed 2026-12-30 (formula: relative luminance,
sRGB). Values verified, not estimated.

| Token | Hex | Role | Verified ratios |
|---|---|---|---|
| `moss` | `#657D52` | Primary accent (large text / focus on Deep Forest only) | on DeepForest **3.56:1** AA-large · on Olive **2.72:1 FAIL** → do not use on Olive |
| `mossDeep` | `#556B44` | Filled buttons / active states w/ WarmWhite text | WarmWhite on it **5.34:1** AA |
| `mossBright` | `#84A06C` | Accent on surfaces, focus rings, icons | on Olive **4.27:1** AA · on DeepForest **5.59:1** AA |
| `lightMoss` | `#B9CBA4` | Highlights, selected rows, secondary surfaces | on DeepForest **9.39:1** AAA · on Olive **7.17:1** AAA |
| `deepForest` | `#182319` | App background | — |
| `oliveSurface` | `#29382A` | Cards, panels, sidebar | — |
| `warmWhite` | `#F3F5ED` | Primary text | on DeepForest **14.76:1** AAA · on Olive **11.28:1** AAA |
| `mutedGreen` | `#93A18A` | Secondary text only | on DeepForest **5.96:1** AA · on Olive **4.55:1** AA |

Rules enforced by the ratios above:
- Body/label text: `warmWhite` or `mutedGreen` (secondary) — both ≥ AA.
- Filled primary button: `mossDeep` bg + `warmWhite` text (5.34:1). The
  original `#657D52` bg + white text would have been 4.14:1 = FAIL for
  normal text — palette adjusted accordingly.
- Focus ring / iconography on `oliveSurface`: `mossBright` (4.27:1),
  never base `moss` (2.72:1 FAIL).
- `lightMoss` buttons take `deepForest` text (9.39:1 AAA).

## Typography & layout

- Type: system sans (Inter/Noto Sans as shipped), scale 14/16/20/28/34.
- Touch targets ≥ 48×48 px at 1280×800 (Deck native), 56 px primary
  actions; gamepad focus navigation everywhere (arrow + A/B/X/Y mapping).
- Grids: 8 px base unit; cards 16 px radius; generous spacing, zero
  decorative text.
- Window sizes to verify: 1280×800 (native), 1920×1080 (desktop/TV),
  800×1280 (portrait edge cases). Screenshots at all three in Phase 16.

## Components (extend Nord/ tokens, do not fork)

- Add `Nord.Theme` token entries for the Moss set above alongside
  Pistachio/Sage; theme = data, switchable at runtime, persisted in
  `~/.config/nord/theme.json` (preserved across OTA — Phase 8 preset
  format shares this file's schema).
- Multitasking: window overview (open apps grid), workspace switcher,
  close-with-confirm for apps flagged dirty; all gamepad-navigable.
- Quick Settings: brightness, volume, Wi-Fi, BT, battery, power profile,
  display mode, notifications, shortcuts to Performance/Connect/Storage —
  wired to EXISTING backends (no new privileged code in the shell).
- Virtual keyboard: fix focus/positioning/fullscreen/touch dismissal of
  the current integration; no replacement unless integration proves
  insufficient (documented decision, not default).

## Accessibility (binding)

- Reduced motion (kills all non-essential animation), high-contrast mode
  (forces warmWhite/deepForest + mossBright focus), adjustable text size
  (0.85×–1.4×), keyboard + gamepad navigation, visible focus everywhere,
  FR + EN strings. Preferences preserved across sessions and OTA.

## Honesty labels

- Ratios above: VERIFIED (computed).
- All component behavior: IMPLEMENTED-not-tested until Phase 16 VM
  screenshots. Nothing in this file is a claim of a finished UI.
