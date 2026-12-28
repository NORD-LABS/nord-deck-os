pragma Singleton
import QtQuick

// NØRD AURORA 3.0 — Centralized Shared Design Tokens (Sage Edition)
// Supports live switching between Pistachio (default), Aurora Classic (navy)
// and Sage (v0.4.0 identity), High Contrast accessibility, Display Modes
// (handheld/workstation/tv), Text Scaling, Reduced Motion, and FR/EN i18n.
//
// Theme preservation contract: the user's themeName is stored in
// ~/.config/nord/desktop.json and is NEVER changed by package updates.
// Sage is only the default for NEW installations (seeded desktop.json).
QtObject {
  id: tokens

  // --- User-configurable state (synced from ~/.config/nord/desktop.json) ---
  property string themeName: "pistachio"   // "pistachio" | "aurora-classic" | "sage"
  property string displayMode: "handheld"  // "handheld" | "workstation" | "tv"
  property bool reducedMotion: false
  property bool highContrast: false
  property real fontScale: 1.0             // 0.9 | 1.0 | 1.15 | 1.3
  property string lang: "fr"               // "fr" | "en"

  readonly property bool isClassic: themeName === "aurora-classic"
  readonly property bool isSage: themeName === "sage"
  readonly property bool isTv: displayMode === "tv"
  readonly property real effectiveScale: (isTv ? 1.28 : 1.0) * fontScale

  // --- Per-theme palettes (WCAG-verified, see tests/test-sage-aurora.py) ---
  // Pistachio: legacy default. Aurora Classic: navy. Sage: v0.4.0 identity.
  readonly property var _palettes: ({
    "pistachio": {
      bgCanvas: "#131A12", bgRail: "#20291B", bgSurface: "#2C3626",
      bgSurfaceHover: "#36432F", bgSurfaceActive: "#404F38",
      borderSubtle: "#3B4A34", borderSubtleHC: "#D5E2B4", borderStrong: "#56684C",
      borderFocus: "#D5E2B4",
      textPrimary: "#F3F5ED", textSecondary: "#B8C5A6", textSecondaryHC: "#E5ECD7",
      textMuted: "#84966A", textOnAccent: "#131A12",
      accent: "#D5E2B4", accentHover: "#E3EDD0", accentPressed: "#BFCF98",
      accentSoft: "#24301E"
    },
    "aurora-classic": {
      bgCanvas: "#060D18", bgRail: "#0A1424", bgSurface: "#0F1D33",
      bgSurfaceHover: "#162A47", bgSurfaceActive: "#1C365C",
      borderSubtle: "#1C2F4C", borderSubtleHC: "#6EB0FF", borderStrong: "#2B466E",
      borderFocus: "#6EB0FF",
      textPrimary: "#F0F5FC", textSecondary: "#9BB0CE", textSecondaryHC: "#D7E6FA",
      textMuted: "#6F85A6", textOnAccent: "#FFFFFF",
      accent: "#2E7CFF", accentHover: "#478EFF", accentPressed: "#2164D6",
      accentSoft: "#142D54"
    },
    "sage": {
      bgCanvas: "#151C16", bgRail: "#1C251C", bgSurface: "#202A20",
      bgSurfaceHover: "#2A3729", bgSurfaceActive: "#34452F",
      borderSubtle: "#3A4A35", borderSubtleHC: "#D5E2B4", borderStrong: "#54684A",
      borderFocus: "#D5E2B4",
      textPrimary: "#F3F5ED", textSecondary: "#B8C5AC", textSecondaryHC: "#EAF2DC",
      textMuted: "#84966A", textOnAccent: "#151C16",
      accent: "#9CAF88", accentHover: "#B3C4A0", accentPressed: "#8A9E74",
      accentSoft: "#26351F"
    }
  })
  readonly property var _p: _palettes[themeName] || _palettes["pistachio"]

  // --- Color palette (resolved) ---
  readonly property color bgCanvas: _p.bgCanvas
  readonly property color bgRail: _p.bgRail
  readonly property color bgSurface: _p.bgSurface
  readonly property color bgSurfaceHover: _p.bgSurfaceHover
  readonly property color bgSurfaceActive: _p.bgSurfaceActive

  readonly property color borderSubtle: highContrast ? _p.borderSubtleHC : _p.borderSubtle
  readonly property color borderStrong: _p.borderStrong
  readonly property color borderFocus: _p.borderFocus

  readonly property color textPrimary: _p.textPrimary
  readonly property color textSecondary: highContrast ? _p.textSecondaryHC : _p.textSecondary
  readonly property color textMuted: _p.textMuted
  readonly property color textOnAccent: _p.textOnAccent

  readonly property color accent: _p.accent
  readonly property color accentHover: _p.accentHover
  readonly property color accentPressed: _p.accentPressed
  readonly property color accentSoft: _p.accentSoft

  readonly property color success: "#82C98A"
  readonly property color successSoft: "#1A2E1E"
  readonly property color warning: "#E6C775"
  readonly property color warningSoft: "#332B18"
  readonly property color danger: "#E57373"
  readonly property color dangerSurface: "#331A1D"
  readonly property color dangerBorder: "#663137"

  // --- Typography ---
  readonly property string fontUi: "Adwaita Sans"
  readonly property string fontMono: "JetBrainsMono Nerd Font"

  readonly property int typeDisplay: Math.round(24 * effectiveScale)
  readonly property int typeTitle: Math.round(17 * effectiveScale)
  readonly property int typeBody: Math.round(14 * effectiveScale)
  readonly property int typeLabel: Math.round(13 * effectiveScale)
  readonly property int typeCaption: Math.round(12 * effectiveScale)

  // --- Spacing (4/8 px grid, scales cleanly in TV mode) ---
  readonly property int spaceXS: isTv ? 6 : 4
  readonly property int spaceSM: isTv ? 12 : 8
  readonly property int spaceMD: isTv ? 16 : 12
  readonly property int spaceLG: isTv ? 22 : 16
  readonly property int spaceXL: isTv ? 32 : 24
  readonly property int spaceXXL: isTv ? 40 : 32

  // --- Radii (hierarchy-aware) ---
  readonly property int radiusSM: 8
  readonly property int radiusMD: 12
  readonly property int radiusLG: 16

  // --- Touch & focus targets ---
  readonly property int touchMin: isTv ? 56 : 44
  readonly property int touchPrimary: isTv ? 62 : 50
  readonly property int focusRingWidth: highContrast ? 3 : 2

  // --- Motion (60 Hz 16.7 ms frame budget, Emil Kowalski curves) ---
  readonly property int motionPress: reducedMotion ? 0 : 100
  readonly property int motionFocus: reducedMotion ? 0 : 120
  readonly property int motionEnter: reducedMotion ? 0 : 160
  readonly property int motionTab: reducedMotion ? 0 : 140
}
