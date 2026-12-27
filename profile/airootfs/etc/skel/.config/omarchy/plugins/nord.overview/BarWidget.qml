import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "nord.overview"
  implicitWidth: 44
  implicitHeight: Math.max(32, button.implicitHeight)

  property bool popupOpen: false
  property var windows: []

  readonly property color cSurface: "#2C3626"
  readonly property color cHover: "#36432F"
  readonly property color cBorder: "#3B4A34"
  readonly property color cAccent: "#D5E2B4"
  readonly property color cText: "#F3F5ED"
  readonly property color cMuted: "#84966A"
  readonly property string fontUi: "Adwaita Sans"
  readonly property string fontMono: "JetBrainsMono Nerd Font"

  function close() { popupOpen = false }
  function refreshWindows() {
    if (!clientsProc.running) clientsProc.running = true
  }

  onPopupOpenChanged: {
    if (popupOpen) refreshWindows()
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: clientsProc
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var list = JSON.parse(this.text)
          var out = []
          for (var i = 0; i < list.length && out.length < 8; i++) {
            var c = list[i]
            if (!c.mapped) continue
            out.push({
              addr: String(c.address || ""),
              title: String(c.title || c.class || "Window").slice(0, 34),
              ws: c.workspace ? String(c.workspace.id) : "1"
            })
          }
          root.windows = out
        } catch (e) {
          root.windows = []
        }
      }
    }
  }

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
        ctx.lineWidth = 1.5
        ctx.strokeStyle = "#F3F5ED"
        ctx.strokeRect(2, 2.5, 6, 5.5)
        ctx.strokeStyle = "#84966A"
        ctx.strokeRect(10, 2.5, 6, 5.5)
        ctx.strokeStyle = "#D5E2B4"
        ctx.strokeRect(2, 10, 14, 5.5)
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(356))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Text {
        textFormat: Text.PlainText
        text: strings.t("workspaces")
        color: root.cMuted
        font.family: root.fontUi
        font.pixelSize: 12
        font.weight: Font.Medium
      }

      Row {
        width: parent.width
        spacing: 6
        Repeater {
          model: [1, 2, 3, 4, 5]
          Rectangle {
            required property int modelData
            width: (column.width - 24) / 5
            height: 44; radius: 10
            color: wsMa.containsMouse ? root.cHover : root.cSurface
            border.width: 1; border.color: root.cBorder
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: String(modelData)
              color: root.cText
              font.family: root.fontMono
              font.pixelSize: 13
              font.weight: Font.DemiBold
            }
            MouseArea {
              id: wsMa
              anchors.fill: parent
              hoverEnabled: true
              onClicked: { root.popupOpen = false; root.bar.run("hyprctl dispatch workspace " + modelData) }
            }
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: root.cText
        font.family: root.fontUi
        font.pixelSize: 15
        font.weight: Font.DemiBold
      }

      Rectangle {
        visible: root.windows.length === 0
        width: parent.width
        height: 48; radius: 10
        color: root.cSurface
        border.width: 1; border.color: root.cBorder
        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: strings.t("empty")
          color: root.cMuted
          font.family: root.fontUi
          font.pixelSize: 13
        }
      }

      Repeater {
        model: root.windows
        Row {
          required property var modelData
          width: column.width
          spacing: 6

          Rectangle {
            width: column.width - 116
            height: 46; radius: 10
            color: root.cSurface
            border.width: 1; border.color: root.cBorder
            Row {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.margins: 10
              spacing: 8
              Rectangle {
                width: 22; height: 22; radius: 6
                color: "#20291B"
                border.width: 1; border.color: root.cAccent
                Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.ws; color: root.cAccent; font.family: root.fontMono; font.pixelSize: 11 }
              }
              Text {
                width: parent.width - 30
                anchors.verticalCenter: parent.verticalCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: modelData.title
                color: root.cText
                font.family: root.fontUi
                font.pixelSize: 13
              }
            }
            MouseArea {
              anchors.fill: parent
              onClicked: { root.popupOpen = false; root.bar.run("hyprctl dispatch focuswindow address:" + modelData.addr) }
            }
          }

          Rectangle {
            width: 52; height: 46; radius: 10
            color: root.cHover
            border.width: 1; border.color: root.cBorder
            Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("maximize"); color: root.cText; font.family: root.fontUi; font.pixelSize: 12; font.weight: Font.Medium }
            MouseArea {
              anchors.fill: parent
              onClicked: root.bar.run("hyprctl dispatch focuswindow address:" + modelData.addr + " && hyprctl dispatch fullscreen 1")
            }
          }

          Rectangle {
            width: 52; height: 46; radius: 10
            color: "#331A1D"
            border.width: 1; border.color: "#663137"
            Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "×"; color: "#E57373"; font.family: root.fontUi; font.bold: true; font.pixelSize: 18 }
            MouseArea {
              anchors.fill: parent
              onClicked: { root.bar.run("hyprctl dispatch closewindow address:" + modelData.addr); root.refreshWindows() }
            }
          }
        }
      }
    }
  }
}
