import QtQuick
import QtQuick.Layouts
import "../tokens"

Rectangle {
  id: card
  property string title: ""
  property string subtitle: ""
  default property alias content: innerCol.data

  Layout.fillWidth: true
  implicitHeight: outerCol.implicitHeight + NordTokens.spaceLG * 2
  radius: NordTokens.radiusLG
  color: NordTokens.bgRail
  border.width: 1
  border.color: NordTokens.borderSubtle

  ColumnLayout {
    id: outerCol
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: NordTokens.spaceLG
    spacing: NordTokens.spaceMD

    ColumnLayout {
      visible: card.title.length > 0
      Layout.fillWidth: true
      spacing: 2
      Text {
        textFormat: Text.PlainText
        text: card.title
        color: NordTokens.textPrimary
        font.family: NordTokens.fontUi
        font.pixelSize: NordTokens.typeTitle
        font.weight: Font.DemiBold
      }
      Text {
        visible: card.subtitle.length > 0
        textFormat: Text.PlainText
        text: card.subtitle
        color: NordTokens.textSecondary
        font.family: NordTokens.fontUi
        font.pixelSize: NordTokens.typeCaption
        wrapMode: Text.WordWrap
        Layout.fillWidth: true
      }
    }

    ColumnLayout {
      id: innerCol
      Layout.fillWidth: true
      spacing: NordTokens.spaceSM
    }
  }
}
