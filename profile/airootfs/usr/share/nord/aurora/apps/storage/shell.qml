import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../tokens"
import "../../components"

// NØRD Storage — NVMe, microSD, Game Libraries & Shader Caches (Aurora 2.0)
ShellRoot {
  id: app
  property var volumes: []
  property var libraries: []

  function refresh() { if (!stProc.running) stProc.running = true }
  function runCmd(args) { actProc.command = args; actProc.running = true }

  Process {
    id: stProc
    command: ["/usr/local/bin/nord-core-backend", "storage"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.volumes = d.volumes || []
          app.libraries = d.libraries || []
        } catch (e) {}
      }
    }
  }
  Process { id: actProc; onExited: app.refresh() }
  Component.onCompleted: refresh()

  FloatingWindow {
    title: "NØRD Storage"
    implicitWidth: 960
    implicitHeight: 640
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
              text: "NØRD Storage"
              color: NordTokens.textPrimary
              font.family: NordTokens.fontUi
              font.pixelSize: NordTokens.typeDisplay
              font.bold: true
              Layout.fillWidth: true
            }
            NordButton { label: "Actualiser"; onTriggered: app.refresh() }
          }

          NordSectionCard {
            title: "Disques & Cartes microSD"
            Repeater {
              model: app.volumes
              Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 74
                radius: NordTokens.radiusMD
                color: NordTokens.bgSurface
                border.width: 1
                border.color: NordTokens.borderSubtle

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: NordTokens.spaceMD
                  spacing: 6
                  RowLayout {
                    Layout.fillWidth: true
                    Text {
                      textFormat: Text.PlainText
                      text: modelData.label + "  (" + modelData.mount + ")"
                      color: NordTokens.textPrimary
                      font.family: NordTokens.fontUi
                      font.pixelSize: NordTokens.typeBody
                      font.weight: Font.Medium
                      Layout.fillWidth: true
                    }
                    NordBadge {
                      text: modelData.used_gib + " / " + modelData.total_gib + " GiB (" + modelData.free_gib + " libre)"
                      tone: "accent"
                    }
                  }
                  Rectangle {
                    Layout.fillWidth: true
                    height: 8; radius: 4
                    color: NordTokens.bgRail
                    Rectangle {
                      width: parent.width * (modelData.total_gib > 0 ? Math.min(1.0, modelData.used_gib / modelData.total_gib) : 0)
                      height: parent.height; radius: 4
                      color: NordTokens.accent
                    }
                  }
                }
              }
            }
          }

          NordSectionCard {
            title: "Bibliothèques & Caches de shaders"
            Repeater {
              model: app.libraries
              Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 50
                radius: NordTokens.radiusMD
                color: NordTokens.bgSurface
                border.width: 1
                border.color: NordTokens.borderSubtle
                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: NordTokens.spaceLG
                  anchors.rightMargin: NordTokens.spaceMD
                  Text {
                    textFormat: Text.PlainText
                    text: modelData.name
                    color: NordTokens.textPrimary
                    font.family: NordTokens.fontUi
                    font.pixelSize: NordTokens.typeBody
                    Layout.fillWidth: true
                  }
                  NordBadge { text: modelData.size_mib + " MiB"; tone: "neutral" }
                }
              }
            }
            NordButton {
              label: "Purger le cache Mesa/RADV"
              onTriggered: app.runCmd(["/usr/local/bin/nord-velocity", "shader-cache", "clean"])
            }
          }
        }
      }
      NordControllerBar {}
    }
  }
}
