pragma Singleton
import QtQuick

// NØRD AURORA 2.0 — Centralized Shared Design Tokens
// Supports live switching between Pistachio (default) & Aurora Classic (navy),
// High Contrast accessibility, Display Modes (handheld/workstation/tv),
// Text Scaling, Reduced Motion, and FR/EN i18n.
QtObject {
  id: tokens

  // --- User-configurable state (synced from ~/.config/nord/desktop.json) ---
  property string themeName: "pistachio"   // "pistachio" | "aurora-classic"
  property string displayMode: "handheld"  // "handheld" | "workstation" | "tv"
  property bool reducedMotion: false
  property bool highContrast: false
  property real fontScale: 1.0             // 0.9 | 1.0 | 1.15 | 1.3
  property string lang: "fr"               // "fr" | "en"

  readonly property bool isClassic: themeName === "aurora-classic"
  readonly property bool isTv: displayMode === "tv"
  readonly property real effectiveScale: (isTv ? 1.28 : 1.0) * fontScale

  // --- Color palette: Pistachio (default) vs Aurora Classic (navy) ---
  readonly property color bgCanvas: isClassic ? "#060D18" : "#131A12"
  readonly property color bgRail: isClassic ? "#0A1424" : "#20291B"
  readonly property color bgSurface: isClassic ? "#0F1D33" : "#2C3626"
  readonly property color bgSurfaceHover: isClassic ? "#162A47" : "#36432F"
  readonly property color bgSurfaceActive: isClassic ? "#1C365C" : "#404F38"

  readonly property color borderSubtle: highContrast
    ? (isClassic ? "#6EB0FF" : "#D5E2B4")
    : (isClassic ? "#1C2F4C" : "#3B4A34")
  readonly property color borderStrong: isClassic ? "#2B466E" : "#56684C"
  readonly property color borderFocus: isClassic ? "#6EB0FF" : "#D5E2B4"

  readonly property color textPrimary: isClassic ? "#F0F5FC" : "#F3F5ED"
  readonly property color textSecondary: highContrast
    ? (isClassic ? "#D7E6FA" : "#E5ECD7")
    : (isClassic ? "#9BB0CE" : "#B8C5A6")
  readonly property color textMuted: isClassic ? "#6F85A6" : "#84966A"
  readonly property color textOnAccent: isClassic ? "#FFFFFF" : "#131A12"

  readonly property color accent: isClassic ? "#2E7CFF" : "#D5E2B4"
  readonly property color accentHover: isClassic ? "#478EFF" : "#E3EDD0"
  readonly property color accentPressed: isClassic ? "#2164D6" : "#BFCF98"
  readonly property color accentSoft: isClassic ? "#142D54" : "#24301E"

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
