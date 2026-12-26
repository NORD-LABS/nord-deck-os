pragma Singleton
import QtQuick

// NØRD AURORA DESIGN SYSTEM — Reusable QML Design Tokens
// Authoritative spec: DESIGN.md
QtObject {
  id: tokens

  // Reduced-motion accessibility flag (bound from ~/.config/nord/desktop.json)
  property bool reducedMotion: false

  // --- Color palette (Scandinavian industrial minimalism, tonal depth) ---
  readonly property color bgCanvas: "#060D18"
  readonly property color bgRail: "#0A1424"
  readonly property color bgSurface: "#0F1D33"
  readonly property color bgSurfaceHover: "#162A47"
  readonly property color bgSurfaceActive: "#1C365C"

  readonly property color borderSubtle: "#1C2F4C"
  readonly property color borderStrong: "#2B466E"
  readonly property color borderFocus: "#6EB0FF"

  readonly property color textPrimary: "#F0F5FC"
  readonly property color textSecondary: "#9BB0CE"
  readonly property color textMuted: "#6F85A6"

  readonly property color accent: "#2E7CFF"
  readonly property color accentHover: "#478EFF"
  readonly property color accentPressed: "#2164D6"
  readonly property color accentSoft: "#142D54"

  readonly property color success: "#34C77B"
  readonly property color successSoft: "#0E2E22"
  readonly property color warning: "#F0A83A"
  readonly property color danger: "#F06A7A"
  readonly property color dangerSurface: "#2E141D"
  readonly property color dangerBorder: "#5A2435"

  // --- Typography ---
  readonly property string fontUi: "Adwaita Sans"
  readonly property string fontMono: "JetBrainsMono Nerd Font"

  readonly property int typeDisplay: 24
  readonly property int typeTitle: 17
  readonly property int typeBody: 14
  readonly property int typeLabel: 13
  readonly property int typeCaption: 12

  // --- Spacing (4/8 px grid) ---
  readonly property int spaceXS: 4
  readonly property int spaceSM: 8
  readonly property int spaceMD: 12
  readonly property int spaceLG: 16
  readonly property int spaceXL: 24
  readonly property int spaceXXL: 32

  // --- Radii (hierarchy-aware) ---
  readonly property int radiusSM: 8
  readonly property int radiusMD: 12
  readonly property int radiusLG: 16

  // --- Touch targets ---
  readonly property int touchMin: 44
  readonly property int touchPrimary: 50

  // --- Motion (Emil Kowalski principles, 60 Hz 16.7 ms budget) ---
  readonly property int motionPress: reducedMotion ? 0 : 110
  readonly property int motionFocus: reducedMotion ? 0 : 130
  readonly property int motionEnter: reducedMotion ? 0 : 170
  readonly property int motionTab: reducedMotion ? 0 : 150
}
