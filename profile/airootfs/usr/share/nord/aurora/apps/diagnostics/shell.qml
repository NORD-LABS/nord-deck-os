import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../tokens"
import "../../components"

// NØRD Diagnostics — Hardware Health, Secure Boot, Services & Bug Report Exporter (Aurora 2.0)
ShellRoot {
  id: app
  property string product: "--"
  property string bios: "--"
  property string kernel: "--"
  property string secureBoot: "Unknown"
  property string bootTime: "--"
  property var servicesList: []
  property var recentErrors: []
  property string exportMsg: ""

  function refresh() { if (!diagProc.running) diagProc.running = true }

  Process {
    id: diagProc
    command: ["/usr/local/bin/nord-core-backend", "diagnostics"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.product = d.product || "--"
          app.bios = d.bios || "--"
          app.kernel = d.kernel || "--"
          app.secureBoot = d.secure_boot || "Unknown"
          app.bootTime = d.boot_time || "--"
          var svcs = []
          for (var k in (d.services || {})) {
            svcs.push({ name: k, state: d.services[k] })
          }
          app.servicesList = svcs
          app.recentErrors = d.recent_errors || []
        } catch (e) {}
      }
    }
  }

  Process {
    id: expProc
    command: ["/usr/local/bin/nord-core-backend", "diagnostics-export"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.exportMsg = "Rapport exporté : " + (d.exported || "")
        } catch (e) {}
      }
    }
  }

  Component.onCompleted: refresh()

  FloatingWindow {
    title: "NØRD Diagnostics"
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
              text: "NØRD Diagnostics"
              color: NordTokens.textPrimary
              font.family: NordTokens.fontUi
              font.pixelSize: NordTokens.typeDisplay
              font.bold: true
              Layout.fillWidth: true
            }
            NordButton { variant: "primary"; label: "Exporter rapport JSON"; onTriggered: expProc.running = true }
          }

          Text {
            visible: app.exportMsg.length > 0
            textFormat: Text.PlainText
            text: app.exportMsg
            color: NordTokens.success
            font.family: NordTokens.fontMono
            font.pixelSize: NordTokens.typeCaption
          }

          NordSectionCard {
            title: "Plateforme matérielle"
            subtitle: app.bootTime
            RowLayout {
              Layout.fillWidth: true
              spacing: NordTokens.spaceSM
              NordBadge { text: app.product + " · BIOS " + app.bios; tone: "neutral" }
              NordBadge { text: app.kernel; tone: "accent" }
              NordBadge { text: "Secure Boot: " + app.secureBoot; tone: app.secureBoot === "Enabled" ? "success" : "warning" }
            }
          }

          NordSectionCard {
            title: "Services critiques systemd"
            Repeater {
              model: app.servicesList
              Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 48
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
                    font.family: NordTokens.fontMono
                    font.pixelSize: NordTokens.typeCaption
                    Layout.fillWidth: true
                  }
                  NordBadge { text: modelData.state; tone: modelData.state === "active" ? "success" : "warning" }
                }
              }
            }
          }

          NordSectionCard {
            title: "Erreurs récentes du journal (journalctl -p err)"
            Text {
              visible: app.recentErrors.length === 0
              textFormat: Text.PlainText
              text: "Aucune erreur récente détectée."
              color: NordTokens.success
              font.family: NordTokens.fontUi
              font.pixelSize: NordTokens.typeBody
            }
            Repeater {
              model: app.recentErrors
              Text {
                required property string modelData
                textFormat: Text.PlainText
                text: modelData
                color: NordTokens.textSecondary
                font.family: NordTokens.fontMono
                font.pixelSize: 11
                wrapMode: Text.WrapAnywhere
                Layout.fillWidth: true
              }
            }
          }
        }
      }
      NordControllerBar {}
    }
  }
}
