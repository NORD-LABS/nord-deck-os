import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "nord.gaming-mode"
  implicitWidth: Math.max(44, button.implicitWidth)
  implicitHeight: Math.max(32, button.implicitHeight)

  property bool popupOpen: false
  function close() { popupOpen = false }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F0298}"
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(280))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        width: parent.width
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: strings.t("subtitle")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Row {
        width: parent.width
        spacing: Style.space(8)

        Rectangle {
          width: (parent.width - Style.space(8)) / 2
          height: 44
          radius: 10
          color: confirmArea.containsMouse ? "#458CFF" : "#2E7CFF"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("confirm")
            color: "#F2F6FC"
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }
          MouseArea {
            id: confirmArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: {
              root.popupOpen = false
              root.bar.run("nord-session-select gaming")
            }
          }
        }

        Rectangle {
          width: (parent.width - Style.space(8)) / 2
          height: 44
          radius: 10
          color: cancelArea.containsMouse ? "#1B3354" : "#12233D"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("cancel")
            color: "#C9D8F2"
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          MouseArea {
            id: cancelArea
            anchors.fill: parent
            hoverEnabled: true
            onClicked: root.popupOpen = false
          }
        }
      }
    }
  }
}
