import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Nord.Tokens
import Nord.Components

// NØRD Connect — Wi-Fi, Bluetooth, Controllers, Docks & External Displays (Aurora 2.0)
ShellRoot {
  id: app
  property var wifiList: []
  property bool btPowered: false
  property var btDevices: []
  property var monitors: []
  property var controllers: []
  // Project Couch
  property var couchWake: ({})
  property var couchCec: ({})
  property bool couchBusy: false

  function refresh() { if (!connProc.running) connProc.running = true; if (!couchProc.running) couchProc.running = true }
  function runCmd(args) { actProc.command = args; actProc.running = true }
  function runCouch(args) { couchActProc.command = ["pkexec", "/usr/local/bin/nord-couch-backend"].concat(args); couchActProc.running = true }
  function cecStateLabel(s) {
    switch (s) {
      case "supported": return "Pris en charge"
      case "unsupported": return "Non pris en charge"
      case "not-detected": return "Adaptateur non détecté"
      case "disabled": return "Disponible — désactivé"
      case "enabled": return "Activé"
      case "validation-required": return "Validation matérielle requise"
      default: return "Inconnu"
    }
  }
  function cecStateTone(s) {
    return s === "enabled" ? "success" : (s === "disabled" ? "neutral" : "warning")
  }

  Process {
    id: couchProc
    command: ["/usr/local/bin/nord-couch-backend", "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.couchWake = d.bluetooth_wake || {}
          app.couchCec = d.hdmi_cec || {}
        } catch (e) {}
      }
    }
  }
  Process { id: couchActProc; onExited: app.refresh() }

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

          NordSectionCard {
            title: "Réveil par manette Bluetooth (opt-in)"
            subtitle: "Chaque manette doit être autorisée individuellement. Les manettes BLE nécessitent une validation matérielle (limitation connue sur Deck LCD)."
            NordToggleRow {
              title: "Réveil Bluetooth"
              description: app.couchWake.master_enabled ? "Activé (réarmé avant chaque veille)" : "Désactivé"
              checked: Boolean(app.couchWake.master_enabled)
              onToggled: function(nv) { app.runCouch(["master", "bluetooth_wake.enabled", nv ? "true" : "false"]) }
            }
            Repeater {
              model: app.couchWake.devices || []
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
                    text: (modelData.name || "Appareil") + "  (" + modelData.mac + ")"
                    color: NordTokens.textPrimary
                    font.family: NordTokens.fontUi
                    font.pixelSize: NordTokens.typeBody
                    Layout.fillWidth: true
                  }
                  NordBadge { text: app.cecStateLabel(modelData.wake_state); tone: app.cecStateTone(modelData.wake_state) }
                  NordButton {
                    visible: modelData.wake_state === "enabled" || modelData.wake_state === "disabled"
                    label: modelData.wake_state === "enabled" ? "Désactiver" : "Autoriser"
                    variant: modelData.wake_state === "enabled" ? "secondary" : "primary"
                    onTriggered: app.runCouch(["wake", modelData.wake_state === "enabled" ? "disable" : "enable", modelData.mac])
                  }
                }
              }
            }
          }

          NordSectionCard {
            title: "Dock & Télévision (HDMI-CEC)"
            subtitle: "La compatibilité CEC dépend du dock et du téléviseur — aucune compatibilité n'est garantie sans validation matérielle."
            RowLayout {
              Layout.fillWidth: true
              spacing: NordTokens.spaceSM
              NordBadge { text: "CEC : " + app.cecStateLabel(app.couchCec.state || "not-detected"); tone: app.cecStateTone(app.couchCec.state) }
              NordBadge {
                visible: (app.couchCec.adapters || []).length > 0
                text: {
                  var ads = app.couchCec.adapters || []
                  var a = ads.length ? ads[0] : null
                  a ? (a.device + (a.phys_addr ? " · " + a.phys_addr : " · adresse inconnue")) : ""
                }
                tone: "neutral"
              }
            }
            NordToggleRow {
              title: "Contrôle TV (allumer / source active)"
              description: app.couchCec.tv_power_allowed ? "Autorisé" : "Désactivé (opt-in)"
              checked: Boolean(app.couchCec.tv_power_allowed)
              onToggled: function(nv) { app.runCouch(["master", "hdmi_cec.tv_power", nv ? "true" : "false"]) }
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: NordTokens.spaceSM
              NordButton {
                label: "Allumer la TV"
                visible: Boolean(app.couchCec.tv_power_allowed) && (app.couchCec.adapters || []).length > 0
                onTriggered: app.runCouch(["cec", "tv-on"])
              }
              NordButton {
                label: "Définir comme source active"
                visible: Boolean(app.couchCec.tv_power_allowed) && (app.couchCec.adapters || []).length > 0
                onTriggered: app.runCouch(["cec", "active-source"])
              }
            }
            NordToggleRow {
              title: "Mise en veille de la TV (opt-in séparé)"
              description: app.couchCec.tv_standby_allowed ? "Autorisée" : "Désactivée"
              checked: Boolean(app.couchCec.tv_standby_allowed)
              onToggled: function(nv) { app.runCouch(["master", "hdmi_cec.tv_standby", nv ? "true" : "false"]) }
            }
            NordButton {
              label: "Mettre la TV en veille"
              variant: "secondary"
              visible: Boolean(app.couchCec.tv_standby_allowed) && (app.couchCec.adapters || []).length > 0
              onTriggered: app.runCouch(["cec", "standby"])
            }
          }
        }
      }
      NordControllerBar {}
    }
  }
}
