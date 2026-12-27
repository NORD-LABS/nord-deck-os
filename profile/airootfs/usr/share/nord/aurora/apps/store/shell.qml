import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../tokens"
import "../../components"

// NØRD Store — Native Flatpak App Discovery & Installation (Aurora 2.0)
ShellRoot {
  id: app
  property var appsList: []
  property string statusMsg: ""

  function refresh() { if (!listProc.running) listProc.running = true }
  function runAct(args, msg) { app.statusMsg = msg; actProc.command = args; actProc.running = true }

  Process {
    id: listProc
    command: ["/usr/local/bin/nord-core-backend", "store-list"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { app.appsList = JSON.parse(this.text).apps || [] } catch (e) {}
      }
    }
  }
  Process {
    id: actProc
    onExited: { app.statusMsg = ""; app.refresh() }
  }
  Component.onCompleted: refresh()

  FloatingWindow {
    title: "NØRD Store"
    implicitWidth: 960
    implicitHeight: 650
    color: NordTokens.bgCanvas
    Shortcut { sequence: "Escape"; onActivated: Qt.quit() }

    ColumnLayout {
      anchors.fill: parent
      spacing: 0

      Flickable {
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: width
        contentHeight: col.implicitHeight + NordTokens.spaceXL * 2
        clip: true

        ColumnLayout {
          id: col
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: NordTokens.spaceXL
          spacing: NordTokens.spaceLG

          RowLayout {
            Layout.fillWidth: true
            Text {
              textFormat: Text.PlainText
              text: "NØRD Store"
              color: NordTokens.textPrimary
              font.family: NordTokens.fontUi
              font.pixelSize: NordTokens.typeDisplay
              font.bold: true
              Layout.fillWidth: true
            }
            NordBadge { visible: app.statusMsg.length > 0; text: app.statusMsg; tone: "accent" }
            NordButton { label: "Actualiser"; onTriggered: app.refresh() }
          }

          NordSectionCard {
            title: "Applications recommandées (Flathub natif)"
            subtitle: "Installation réelle via Flatpak sans aucun wrapper web."
            Repeater {
              model: app.appsList
              Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 68
                radius: NordTokens.radiusMD
                color: NordTokens.bgSurface
                border.width: 1
                border.color: NordTokens.borderSubtle

                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: NordTokens.spaceLG
                  anchors.rightMargin: NordTokens.spaceMD
                  spacing: NordTokens.spaceMD

                  ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    RowLayout {
                      spacing: 8
                      Text {
                        textFormat: Text.PlainText
                        text: modelData.name
                        color: NordTokens.textPrimary
                        font.family: NordTokens.fontUi
                        font.pixelSize: NordTokens.typeBody
                        font.weight: Font.DemiBold
                      }
                      NordBadge { text: modelData.category; tone: "neutral" }
                    }
                    Text {
                      textFormat: Text.PlainText
                      text: modelData.desc
                      color: NordTokens.textSecondary
                      font.family: NordTokens.fontUi
                      font.pixelSize: NordTokens.typeCaption
                      elide: Text.ElideRight
                      Layout.fillWidth: true
                    }
                  }

                  NordButton {
                    enabled: modelData.flatpak_available && app.statusMsg.length === 0
                    variant: modelData.installed ? "danger" : "primary"
                    label: !modelData.flatpak_available ? "Flatpak N/A" : (modelData.installed ? "Désinstaller" : "Installer")
                    onTriggered: {
                      if (modelData.installed) {
                        app.runAct(["flatpak", "uninstall", "-y", "--noninteractive", modelData.id], "Désinstallation…")
                      } else {
                        app.runAct(["flatpak", "install", "-y", "--noninteractive", "flathub", modelData.id], "Installation…")
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
      NordControllerBar {}
    }
  }
}
