import QtQuick
import QtQuick.Layouts
import Nord.Tokens

// Bottom controller legend bar for Steam Deck handheld & TV navigation
Rectangle {
  id: bar
  property var hints: [
    { key: "D-Pad", label: NordTokens.lang === "fr" ? "Naviguer" : "Navigate" },
    { key: "A", label: NordTokens.lang === "fr" ? "Sélectionner" : "Select" },
    { key: "B", label: NordTokens.lang === "fr" ? "Fermer" : "Close" },
    { key: "L1/R1", label: NordTokens.lang === "fr" ? "Onglet" : "Section" }
  ]

  Layout.fillWidth: true
  implicitHeight: NordTokens.isTv ? 50 : 40
  color: NordTokens.bgRail
  border.width: 1
  border.color: NordTokens.borderSubtle

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: NordTokens.spaceLG
    anchors.rightMargin: NordTokens.spaceLG
    spacing: NordTokens.spaceLG

    Repeater {
      model: bar.hints
      Row {
        required property var modelData
        spacing: 6
        Rectangle {
          width: kTxt.implicitWidth + 12
          height: 22
          radius: 6
          anchors.verticalCenter: parent.verticalCenter
          color: NordTokens.bgSurface
          border.width: 1
          border.color: NordTokens.borderStrong
          Text {
            id: kTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: modelData.key
            color: NordTokens.accent
            font.family: NordTokens.fontMono
            font.pixelSize: 11
            font.weight: Font.DemiBold
          }
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: modelData.label
          color: NordTokens.textSecondary
          font.family: NordTokens.fontUi
          font.pixelSize: NordTokens.typeCaption
        }
      }
    }

    Item { Layout.fillWidth: true }

    Text {
      textFormat: Text.PlainText
      text: "NØRD AURORA 2.0"
      color: NordTokens.textMuted
      font.family: NordTokens.fontMono
      font.pixelSize: 11
    }
  }
}
