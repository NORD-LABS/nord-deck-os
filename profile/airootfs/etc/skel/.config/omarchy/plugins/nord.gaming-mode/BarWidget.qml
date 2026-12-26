import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "nord.gaming-mode"
  implicitWidth: 44
  implicitHeight: Math.max(30, button.implicitHeight)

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
        ctx.strokeStyle = "#6EB0FF"
        ctx.beginPath()
        ctx.roundedRect(1.5, 4.5, 15, 9, 4, 4)
        ctx.stroke()
        ctx.strokeStyle = "#F0F5FC"
        ctx.beginPath(); ctx.moveTo(5.8, 7.2); ctx.lineTo(5.8, 10.8); ctx.moveTo(4.0, 9); ctx.lineTo(7.6, 9); ctx.stroke()
        ctx.fillStyle = "#F0F5FC"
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
        color: "#F0F5FC"
        font.family: root.fontUi
        font.pixelSize: 16
        font.weight: Font.DemiBold
      }

      Text {
        width: parent.width
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: strings.t("subtitle")
        color: "#9BB0CE"
        font.family: root.fontUi
        font.pixelSize: 13
      }

      Row {
        width: parent.width
        spacing: 8

        Rectangle {
          width: (parent.width - 8) / 2
          height: 46
          radius: 10
          color: confirmArea.containsMouse ? "#478EFF" : "#2E7CFF"
          border.width: 1
          border.color: "#6EB0FF"
          scale: confirmArea.pressed ? 0.97 : 1.0
          Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutQuint } }
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("confirm")
            color: "#FFFFFF"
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
          height: 46
          radius: 10
          color: cancelArea.containsMouse ? "#162A47" : "#0F1D33"
          border.width: 1
          border.color: "#1C2F4C"
          scale: cancelArea.pressed ? 0.97 : 1.0
          Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutQuint } }
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: strings.t("cancel")
            color: "#9BB0CE"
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
