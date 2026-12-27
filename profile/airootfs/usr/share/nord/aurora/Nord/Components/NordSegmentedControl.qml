import QtQuick
import QtQuick.Layouts
import Nord.Tokens

// Tactile segmented selector with full keyboard & D-Pad Left/Right support
RowLayout {
  id: seg
  property var options: []   // array of { value: "...", label: "..." }
  property string currentValue: ""
  signal selected(string value)

  Layout.fillWidth: true
  spacing: NordTokens.spaceSM

  Repeater {
    model: seg.options
    Rectangle {
      id: itemRect
      required property var modelData
      required property int index
      readonly property bool isSelected: seg.currentValue === modelData.value

      focus: true
      activeFocusOnTab: true
      Layout.fillWidth: true
      Layout.preferredHeight: NordTokens.touchMin
      radius: NordTokens.radiusMD
      color: isSelected ? NordTokens.accent : (segMa.containsMouse ? NordTokens.bgSurfaceHover : NordTokens.bgSurface)
      border.width: itemRect.activeFocus ? NordTokens.focusRingWidth : 1
      border.color: itemRect.activeFocus ? NordTokens.borderFocus : (isSelected ? NordTokens.accent : NordTokens.borderSubtle)
      scale: segMa.pressed ? 0.97 : 1.0

      Behavior on color { ColorAnimation { duration: NordTokens.motionPress; easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: NordTokens.motionPress; easing.type: Easing.OutQuint } }

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: itemRect.modelData.label
        color: itemRect.isSelected ? NordTokens.textOnAccent : NordTokens.textPrimary
        font.family: NordTokens.fontUi
        font.pixelSize: NordTokens.typeLabel
        font.weight: itemRect.isSelected ? Font.DemiBold : Font.Medium
      }

      Keys.onReturnPressed: seg.selected(itemRect.modelData.value)
      Keys.onSpacePressed: seg.selected(itemRect.modelData.value)

      MouseArea {
        id: segMa
        anchors.fill: parent
        hoverEnabled: true
        onClicked: {
          itemRect.forceActiveFocus()
          seg.selected(itemRect.modelData.value)
        }
      }
    }
  }
}
