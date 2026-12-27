import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../tokens"
import "../../components"

// NØRD Connect — Wi-Fi, Bluetooth, Controllers, Docks & External Displays (Aurora 2.0)
ShellRoot {
  id: app
  property var wifiList: []
  property bool btPowered: false
  property var btDevices: []
  property var monitors: []
  property var controllers: []

  function refresh() { if (!connProc.running) connProc.running = true }
  function runCmd(args) { actProc.command = args; actProc.running = true }

  Process {
    id: connProc
    command: ["/usr/local/bin/nord-core-backend", "connect"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.wifiList = d.wifi || []
          app.btPowered = Boolean(d.bluetooth_powered)
          app.btDevices = d.bluetooth_devices || []
          app.monitors = d.monitors || []
          app.controllers = d.controllers || []
        } catch (e) {}
      }
    }
  }
  Process { id: actProc; onExited: app.refresh() }
  Component.onCompleted: refresh()

  FloatingWindow {
    title: "NØRD Connect"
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
              text: "NØRD Connect"
              color: NordTokens.textPrimary
              font.family: NordTokens.fontUi
              font.pixelSize: NordTokens.typeDisplay
              font.bold: true
              Layout.fillWidth: true
            }
            NordButton { label: "Actualiser"; onTriggered: app.refresh() }
          }

          NordSectionCard {
            title: "Bluetooth"
            NordToggleRow {
              title: "Radio Bluetooth"
              description: app.btPowered ? "Activé" : "Désactivé"
              checked: app.btPowered
              onToggled: function(nv) {
                app.btPowered = nv
                app.runCmd(["bluetoothctl", "power", nv ? "on" : "off"])
              }
            }
            Repeater {
              model: app.btDevices
              Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 54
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
                    text: modelData.name + "  (" + modelData.mac + ")"
                    color: NordTokens.textPrimary
                    font.family: NordTokens.fontUi
                    font.pixelSize: NordTokens.typeBody
                    Layout.fillWidth: true
                  }
                  NordButton {
                    label: modelData.connected ? "Déconnecter" : "Connecter"
                    variant: modelData.connected ? "secondary" : "primary"
                    onTriggered: app.runCmd(["bluetoothctl", modelData.connected ? "disconnect" : "connect", modelData.mac])
                  }
                }
              }
            }
          }

          NordSectionCard {
            title: "Réseaux Wi-Fi détectés"
            Repeater {
              model: app.wifiList
              Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 52
                radius: NordTokens.radiusMD
                color: NordTokens.bgSurface
                border.width: 1
                border.color: modelData.active ? NordTokens.accent : NordTokens.borderSubtle
                RowLayout {
                  anchors.fill: parent
                  anchors.leftMargin: NordTokens.spaceLG
                  anchors.rightMargin: NordTokens.spaceMD
                  Text {
                    textFormat: Text.PlainText
                    text: modelData.ssid
                    color: NordTokens.textPrimary
                    font.family: NordTokens.fontUi
                    font.pixelSize: NordTokens.typeBody
                    Layout.fillWidth: true
                  }
                  NordBadge { text: modelData.signal + "% · " + modelData.security; tone: modelData.active ? "success" : "neutral" }
                }
              }
            }
          }

          NordSectionCard {
            title: "Écrans, Docks & Manettes"
            Repeater {
              model: app.monitors
              NordBadge { text: "Écran " + modelData.name + ": " + modelData.width + "×" + modelData.height + " @" + modelData.refresh + "Hz"; tone: "accent" }
            }
            Repeater {
              model: app.controllers
              NordBadge { text: "Manette " + modelData.device + ": " + modelData.name; tone: "success" }
            }
          }
        }
      }
      NordControllerBar {}
    }
  }
}
