import QtQuick
import QtQuick.Layouts
import "../tokens"

Rectangle {
  id: btn
  property string label: ""
  property string variant: "secondary" // "primary" | "secondary" | "danger"
  property bool active: false
  property bool busy: false
  signal triggered()

  focus: true
  activeFocusOnTab: true
  Layout.preferredHeight: variant === "primary" ? NordTokens.touchPrimary : NordTokens.touchMin
  implicitHeight: variant === "primary" ? NordTokens.touchPrimary : NordTokens.touchMin
  implicitWidth: Math.max(96, lbl.implicitWidth + NordTokens.spaceXL)
  radius: NordTokens.radiusMD

  readonly property color baseFill: {
    if (variant === "primary" || active) return NordTokens.accent
    if (variant === "danger") return NordTokens.dangerSurface
    return NordTokens.bgSurface
  }
  readonly property color hoverFill: {
    if (variant === "primary" || active) return NordTokens.accentHover
    if (variant === "danger") return "#442227"
    return NordTokens.bgSurfaceHover
  }

  color: !enabled ? NordTokens.bgRail : (ma.containsMouse || btn.activeFocus ? hoverFill : baseFill)
  border.width: btn.activeFocus ? NordTokens.focusRingWidth : 1
  border.color: btn.activeFocus ? NordTokens.borderFocus : (variant === "danger" ? NordTokens.dangerBorder : (active || variant === "primary" ? NordTokens.accent : NordTokens.borderSubtle))
  opacity: enabled ? 1.0 : 0.45
  scale: ma.pressed ? 0.97 : 1.0

  Behavior on color { ColorAnimation { duration: NordTokens.motionPress; easing.type: Easing.OutCubic } }
  Behavior on scale { NumberAnimation { duration: NordTokens.motionPress; easing.type: Easing.OutQuint } }

  Text {
    id: lbl
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: btn.busy ? "…" : btn.label
    color: (btn.variant === "primary" || btn.active)
      ? NordTokens.textOnAccent
      : (btn.variant === "danger" ? NordTokens.danger : NordTokens.textPrimary)
    font.family: NordTokens.fontUi
    font.pixelSize: NordTokens.typeLabel
    font.weight: (btn.variant === "primary" || btn.active) ? Font.DemiBold : Font.Medium
  }

  Keys.onReturnPressed: if (btn.enabled && !btn.busy) btn.triggered()
  Keys.onSpacePressed: if (btn.enabled && !btn.busy) btn.triggered()

  MouseArea {
    id: ma
    anchors.fill: parent
    hoverEnabled: true
    enabled: btn.enabled && !btn.busy
    onClicked: {
      btn.forceActiveFocus()
      btn.triggered()
    }
  }
}
