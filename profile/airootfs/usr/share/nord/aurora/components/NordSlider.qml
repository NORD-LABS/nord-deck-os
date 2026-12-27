import QtQuick
import QtQuick.Layouts
import "../tokens"

// Native interactive touch + pointer + controller slider (supports drag, click, D-Pad Left/Right)
Rectangle {
  id: slider
  property string title: ""
  property int value: 50
  property int minValue: 0
  property int maxValue: 100
  property int step: 5
  property string suffix: "%"
  property bool available: true
  signal valueCommitted(int newValue)

  focus: true
  activeFocusOnTab: true
  Layout.fillWidth: true
  implicitHeight: NordTokens.isTv ? 96 : 82
  radius: NordTokens.radiusMD
  color: NordTokens.bgSurface
  border.width: slider.activeFocus ? NordTokens.focusRingWidth : 1
  border.color: slider.activeFocus ? NordTokens.borderFocus : NordTokens.borderSubtle
  opacity: available ? 1.0 : 0.5

  function clamp(v) {
    return Math.max(minValue, Math.min(maxValue, v))
  }

  function commitValue(v) {
    if (!available) return
    var nv = clamp(Math.round(v))
    if (nv !== slider.value) {
      slider.value = nv
      slider.valueCommitted(nv)
    }
  }

  Keys.onLeftPressed: commitValue(value - step)
  Keys.onRightPressed: commitValue(value + step)

  ColumnLayout {
    anchors.fill: parent
    anchors.margins: NordTokens.spaceMD
    spacing: NordTokens.spaceSM

    RowLayout {
      Layout.fillWidth: true
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: slider.title
        color: NordTokens.textPrimary
        font.family: NordTokens.fontUi
        font.pixelSize: NordTokens.typeBody
        font.weight: Font.Medium
      }
      Text {
        textFormat: Text.PlainText
        text: slider.available ? (slider.value + slider.suffix) : "N/A"
        color: NordTokens.accent
        font.family: NordTokens.fontMono
        font.pixelSize: NordTokens.typeLabel
        font.weight: Font.DemiBold
      }
    }

    RowLayout {
      Layout.fillWidth: true
      spacing: NordTokens.spaceSM

      Rectangle {
        Layout.preferredWidth: NordTokens.touchMin
        Layout.preferredHeight: 34
        radius: NordTokens.radiusSM
        color: minusMa.containsMouse ? NordTokens.bgSurfaceHover : NordTokens.bgRail
        border.width: 1
        border.color: NordTokens.borderSubtle
        scale: minusMa.pressed ? 0.95 : 1.0
        Behavior on scale { NumberAnimation { duration: NordTokens.motionPress; easing.type: Easing.OutQuint } }
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "−"
          color: NordTokens.textPrimary
          font.family: NordTokens.fontUi
          font.pixelSize: NordTokens.typeTitle
        }
        MouseArea {
          id: minusMa
          anchors.fill: parent
          hoverEnabled: true
          enabled: slider.available
          onClicked: slider.commitValue(slider.value - slider.step)
        }
      }

      // Interactive drag/click track
      Item {
        id: trackArea
        Layout.fillWidth: true
        Layout.preferredHeight: 34

        readonly property real ratio: slider.maxValue > slider.minValue
          ? Math.max(0, Math.min(1, (slider.value - slider.minValue) / (slider.maxValue - slider.minValue)))
          : 0

        Rectangle {
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width
          height: 8
          radius: 4
          color: NordTokens.bgRail
          border.width: 1
          border.color: NordTokens.borderSubtle

          Rectangle {
            width: parent.width * trackArea.ratio
            height: parent.height
            radius: 4
            color: NordTokens.accent
          }
        }

        // Tactile thumb
        Rectangle {
          width: 22
          height: 22
          radius: 11
          anchors.verticalCenter: parent.verticalCenter
          x: Math.max(0, Math.min(parent.width - width, parent.width * trackArea.ratio - width / 2))
          color: NordTokens.textPrimary
          border.width: 2
          border.color: NordTokens.accent
          scale: dragMa.pressed ? 1.12 : 1.0
          Behavior on scale { NumberAnimation { duration: NordTokens.motionPress; easing.type: Easing.OutQuint } }
        }

        MouseArea {
          id: dragMa
          anchors.fill: parent
          enabled: slider.available
          function updateFromX(mx) {
            var r = Math.max(0, Math.min(1, mx / Math.max(1, trackArea.width)))
            var v = slider.minValue + r * (slider.maxValue - slider.minValue)
            slider.value = slider.clamp(Math.round(v))
          }
          onPressed: function(mouse) {
            slider.forceActiveFocus()
            updateFromX(mouse.x)
          }
          onPositionChanged: function(mouse) {
            if (pressed) updateFromX(mouse.x)
          }
          onReleased: slider.valueCommitted(slider.value)
        }
      }

      Rectangle {
        Layout.preferredWidth: NordTokens.touchMin
        Layout.preferredHeight: 34
        radius: NordTokens.radiusSM
        color: plusMa.containsMouse ? NordTokens.bgSurfaceHover : NordTokens.bgRail
        border.width: 1
        border.color: NordTokens.borderSubtle
        scale: plusMa.pressed ? 0.95 : 1.0
        Behavior on scale { NumberAnimation { duration: NordTokens.motionPress; easing.type: Easing.OutQuint } }
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: "+"
          color: NordTokens.textPrimary
          font.family: NordTokens.fontUi
          font.pixelSize: NordTokens.typeTitle
        }
        MouseArea {
          id: plusMa
          anchors.fill: parent
          hoverEnabled: true
          enabled: slider.available
          onClicked: slider.commitValue(slider.value + slider.step)
        }
      }
    }
  }
}
