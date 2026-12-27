import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "nord.gaming-mode"
  implicitWidth: 44
  implicitHeight: Math.max(32, button.implicitHeight)

  property bool popupOpen: false
  readonly property string fontUi: "Adwaita Sans"

  function close() { popupOpen = false }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    hasVisualContent: true
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) root.popupOpen = !root.popupOpen
    }
    Canvas {
      anchors.centerIn: parent
      width: 18
      height: 18
      onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.lineCap = "round"
        ctx.lineWidth = 1.6
        ctx.strokeStyle = "#D5E2B4"
        ctx.beginPath()
        ctx.roundedRect(1.5, 4.5, 15, 9, 4, 4)
        ctx.stroke()
        ctx.strokeStyle = "#F3F5ED"
        ctx.beginPath(); ctx.moveTo(5.8, 7.2); ctx.lineTo(5.8, 10.8); ctx.moveTo(4.0, 9); ctx.lineTo(7.6, 9); ctx.stroke()
        ctx.fillStyle = "#F3F5ED"
        ctx.beginPath(); ctx.arc(11.8, 8.2, 1.0, 0, Math.PI * 2); ctx.fill()
        ctx.beginPath(); ctx.arc(13.6, 9.8, 1.0, 0, Math.PI * 2); ctx.fill()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(12)

      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: "#F3F5ED"
        font.family: root.fontUi
        font.pixelSize: 16
        font.weight: Font.DemiBold
      }

      Text {
        width: parent.width
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: strings.t("subtitle")
        color: "#84966A"
        font.family: root.fontUi
        font.pixelSize: 13
      }

      Row {
        width: parent.width
        spacing: 8

        Rectangle {
          width: (parent.width - 8) / 2
          height: 46; radius: 10
          color: confirmArea.containsMouse ? "#E3EDD0" : "#D5E2B4"
          border.width: 1; border.color: "#D5E2B4"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("confirm")
            color: "#131A12"
            font.family: root.fontUi
            font.pixelSize: 13
            font.weight: Font.DemiBold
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
          width: (parent.width - 8) / 2
          height: 46; radius: 10
          color: cancelArea.containsMouse ? "#36432F" : "#2C3626"
          border.width: 1; border.color: "#3B4A34"
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("cancel")
            color: "#F3F5ED"
            font.family: root.fontUi
            font.pixelSize: 13
            font.weight: Font.Medium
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
