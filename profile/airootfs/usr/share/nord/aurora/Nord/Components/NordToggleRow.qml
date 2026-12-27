import QtQuick
import QtQuick.Layouts
import Nord.Tokens

Rectangle {
  id: row
  property string title: ""
  property string description: ""
  property bool checked: false
  signal toggled(bool newValue)

  focus: true
  activeFocusOnTab: true
  Layout.fillWidth: true
  implicitHeight: Math.max(NordTokens.touchPrimary + 18, contentCol.implicitHeight + NordTokens.spaceLG)
  radius: NordTokens.radiusMD
  color: rowMa.containsMouse ? NordTokens.bgSurfaceHover : NordTokens.bgSurface
  border.width: row.activeFocus ? NordTokens.focusRingWidth : 1
  border.color: row.activeFocus ? NordTokens.borderFocus : NordTokens.borderSubtle

  Behavior on color { ColorAnimation { duration: NordTokens.motionFocus; easing.type: Easing.OutCubic } }

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: NordTokens.spaceLG
    anchors.rightMargin: NordTokens.spaceLG
    spacing: NordTokens.spaceMD

    ColumnLayout {
      id: contentCol
      Layout.fillWidth: true
      spacing: 2
      Text {
        textFormat: Text.PlainText
        text: row.title
        color: NordTokens.textPrimary
        font.family: NordTokens.fontUi
        font.pixelSize: NordTokens.typeBody
        font.weight: Font.Medium
      }
      Text {
        visible: row.description.length > 0
        textFormat: Text.PlainText
        text: row.description
        color: NordTokens.textSecondary
        font.family: NordTokens.fontUi
        font.pixelSize: NordTokens.typeCaption
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
      }
    }

    Rectangle {
      Layout.preferredWidth: 52
      Layout.preferredHeight: 30
      radius: 15
      color: row.checked ? NordTokens.accent : NordTokens.bgRail
      border.width: 1
      border.color: row.checked ? NordTokens.accent : NordTokens.borderStrong

      Behavior on color { ColorAnimation { duration: NordTokens.motionPress; easing.type: Easing.OutCubic } }

      Rectangle {
        width: 24
        height: 24
        radius: 12
        anchors.verticalCenter: parent.verticalCenter
        x: row.checked ? parent.width - width - 3 : 3
        color: row.checked ? NordTokens.textOnAccent : NordTokens.textPrimary
        Behavior on x { NumberAnimation { duration: NordTokens.motionTab; easing.type: Easing.OutQuint } }
      }
    }
  }

  Keys.onReturnPressed: row.toggled(!row.checked)
  Keys.onSpacePressed: row.toggled(!row.checked)

  MouseArea {
    id: rowMa
    anchors.fill: parent
    hoverEnabled: true
    onClicked: {
      row.forceActiveFocus()
      row.toggled(!row.checked)
    }
  }
}
