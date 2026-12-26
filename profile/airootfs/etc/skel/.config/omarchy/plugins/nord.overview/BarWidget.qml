import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "nord.overview"
  implicitWidth: Math.max(44, button.implicitWidth)
  implicitHeight: Math.max(32, button.implicitHeight)

  property bool popupOpen: false
  property var windows: []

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
              title: String(c.title || c.class || "Window").slice(0, 36),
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
    text: "\u{F0570}"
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
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: strings.t("workspaces")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      Row {
        width: parent.width
        spacing: Style.space(6)
        Repeater {
          model: [1, 2, 3, 4, 5]
          Rectangle {
            required property int modelData
            width: (column.width - Style.space(24)) / 5
            height: 44
            radius: 10
            color: "#12233D"
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: String(modelData)
              color: "#F2F6FC"
              font.bold: true
            }
            MouseArea {
              anchors.fill: parent
              onClicked: {
                root.popupOpen = false
                root.bar.run("hyprctl dispatch workspace " + modelData)
              }
            }
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        visible: root.windows.length === 0
        textFormat: Text.PlainText
        text: strings.t("empty")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Repeater {
        model: root.windows
        Row {
          required property var modelData
          width: column.width
          spacing: Style.space(6)

          Rectangle {
            width: column.width - 116
            height: 44
            radius: 10
            color: "#12233D"
            Text {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.margins: 10
              elide: Text.ElideRight
              textFormat: Text.PlainText
              text: "[" + modelData.ws + "] " + modelData.title
              color: "#F2F6FC"
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              anchors.fill: parent
              onClicked: {
                root.popupOpen = false
                root.bar.run("hyprctl dispatch focuswindow address:" + modelData.addr)
              }
            }
          }

          Rectangle {
            width: 52; height: 44; radius: 10
            color: "#1B3354"
            Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("maximize"); color: "#C9D8F2"; font.pixelSize: Style.font.bodySmall }
            MouseArea {
              anchors.fill: parent
              onClicked: {
                root.bar.run("hyprctl dispatch focuswindow address:" + modelData.addr + " && hyprctl dispatch fullscreen 1")
              }
            }
          }

          Rectangle {
            width: 52; height: 44; radius: 10
            color: "#3A1722"
            Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "×"; color: "#FF7A87"; font.bold: true; font.pixelSize: 18 }
            MouseArea {
              anchors.fill: parent
              onClicked: {
                root.bar.run("hyprctl dispatch closewindow address:" + modelData.addr)
                root.refreshWindows()
              }
            }
          }
        }
      }
    }
  }
}
