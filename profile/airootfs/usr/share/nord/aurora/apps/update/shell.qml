import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Nord.Tokens
import Nord.Components

// NØRD Update — Native Qt 6 / QML OS Update & Rollback Manager (Aurora 2.0)
ShellRoot {
  id: app

  property string statusStr: "idle"
  property int progressPct: 0
  property real speedKbps: 0
  property string currentVer: "0.2.0"
  property string availVer: "0.2.0"
  property int pendingPkgs: 0
  property string channel: "stable"
  property string sigStatus: "unchecked"
  property string sbStatus: "unchecked"
  property bool rebootReq: false
  property bool interruptedTx: false
  property string lastError: ""
  property bool busy: false
  property var changelog: []
  property var historyList: []
  property var snapshotList: []
  property int activeTab: 0

  function refresh() {
    if (!statusProc.running) statusProc.running = true
    if (!histProc.running) histProc.running = true
  }

  function runAction(args) {
    app.busy = true
    actProc.command = args
    actProc.running = true
  }

  Process {
    id: statusProc
    command: ["/usr/local/bin/nord-update", "status", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.statusStr = d.status || "idle"
          app.progressPct = d.progress_pct || 0
          app.speedKbps = d.download_speed_kbps || 0
          app.currentVer = d.current_version || "0.2.0"
          app.availVer = d.available_version || app.currentVer
          app.pendingPkgs = d.pending_packages || 0
          app.channel = d.channel || "stable"
          app.sigStatus = d.signature_status || "unchecked"
          app.sbStatus = d.secure_boot_status || "unchecked"
          app.rebootReq = Boolean(d.reboot_required)
          app.interruptedTx = Boolean(d.interrupted_transaction)
          app.lastError = d.last_error || ""
          app.changelog = d.changelog || []
          app.snapshotList = d.snapshots || []
        } catch (e) {}
      }
    }
  }

  Process {
    id: histProc
    command: ["/usr/local/bin/nord-update", "history", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          app.historyList = JSON.parse(this.text)
        } catch (e) {}
      }
    }
  }

  Process {
    id: actProc
    onExited: {
      app.busy = false
      app.refresh()
    }
  }

  Timer {
    interval: 2500
    running: app.statusStr !== "idle" && app.statusStr !== "reboot_required" && app.statusStr !== "error"
    repeat: true
    onTriggered: app.refresh()
  }

  Component.onCompleted: refresh()

  FloatingWindow {
    title: "NØRD Update"
    implicitWidth: 980
    implicitHeight: 660
    color: NordTokens.bgCanvas

    Shortcut { sequence: "Escape"; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Tab"; onActivated: app.activeTab = (app.activeTab + 1) % 3 }

    ColumnLayout {
      anchors.fill: parent
      spacing: 0

      RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 0

        // Sidebar
        Rectangle {
          Layout.preferredWidth: 220
          Layout.fillHeight: true
          color: NordTokens.bgRail
          border.width: 1
          border.color: NordTokens.borderSubtle

          ColumnLayout {
            anchors.fill: parent
            anchors.margins: NordTokens.spaceLG
            spacing: NordTokens.spaceSM

            Text {
              textFormat: Text.PlainText
              text: "NØRD UPDATE"
              color: NordTokens.accent
              font.family: NordTokens.fontMono
              font.pixelSize: NordTokens.typeLabel
              font.bold: true
            }
            NordBadge { text: "v" + app.currentVer + " · " + app.channel; tone: "accent" }

            Rectangle { Layout.fillWidth: true; height: 1; color: NordTokens.borderSubtle }

            NordButton { Layout.fillWidth: true; label: "Mises à jour"; active: app.activeTab === 0; onTriggered: app.activeTab = 0 }
            NordButton { Layout.fillWidth: true; label: "Snapshots & Rollback"; active: app.activeTab === 1; onTriggered: app.activeTab = 1 }
            NordButton { Layout.fillWidth: true; label: "Historique"; active: app.activeTab === 2; onTriggered: app.activeTab = 2 }

            Item { Layout.fillHeight: true }

            NordButton {
              visible: app.rebootReq
              Layout.fillWidth: true
              variant: "primary"
              label: "Redémarrer maintenant"
              onTriggered: app.runAction(["systemctl", "reboot"])
            }
          }
        }

        // Main Area
        Flickable {
          Layout.fillWidth: true
          Layout.fillHeight: true
          contentWidth: width
          contentHeight: bodyCol.implicitHeight + NordTokens.spaceXL * 2
          clip: true

          ColumnLayout {
            id: bodyCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: NordTokens.spaceXL
            spacing: NordTokens.spaceLG

            // TAB 0: Updates & Channels
            ColumnLayout {
              visible: app.activeTab === 0
              Layout.fillWidth: true
              spacing: NordTokens.spaceLG

              RowLayout {
                Layout.fillWidth: true
                Text {
                  textFormat: Text.PlainText
                  text: "Mise à jour du système"
                  color: NordTokens.textPrimary
                  font.family: NordTokens.fontUi
                  font.pixelSize: NordTokens.typeDisplay
                  font.bold: true
                  Layout.fillWidth: true
                }
                NordBadge {
                  text: "Signature: " + app.sigStatus
                  tone: app.sigStatus === "verified" ? "success" : (app.sigStatus === "invalid" ? "danger" : "warning")
                }
              }

              NordSectionCard {
                title: "Version actuelle : " + app.currentVer + "  →  Disponible : " + app.availVer
                subtitle: "Paquets en attente : " + app.pendingPkgs + "  ·  État : " + app.statusStr + (app.speedKbps > 0 ? ("  ·  " + app.speedKbps + " KB/s") : "")

                // Real progress bar
                Rectangle {
                  Layout.fillWidth: true
                  height: 10; radius: 5
                  color: NordTokens.bgSurface
                  Rectangle {
                    width: parent.width * Math.max(0, Math.min(100, app.progressPct)) / 100
                    height: parent.height; radius: 5
                    color: NordTokens.accent
                  }
                }

                Text {
                  visible: app.lastError.length > 0
                  textFormat: Text.PlainText
                  text: "Erreur : " + app.lastError
                  color: NordTokens.danger
                  font.family: NordTokens.fontMono
                  font.pixelSize: NordTokens.typeCaption
                  wrapMode: Text.WordWrap
                  Layout.fillWidth: true
                }

                NordButton {
                  visible: app.interruptedTx
                  Layout.fillWidth: true
                  variant: "danger"
                  label: "Récupérer la transaction interrompue (nord-update recover)"
                  onTriggered: app.runAction(["/usr/local/bin/nord-update", "recover"])
                }

                RowLayout {
                  Layout.fillWidth: true
                  spacing: NordTokens.spaceSM
                  NordButton {
                    Layout.fillWidth: true
                    label: "Vérifier"
                    onTriggered: app.runAction(["/usr/local/bin/nord-update", "check"])
                  }
                  NordButton {
                    Layout.fillWidth: true
                    variant: "primary"
                    label: "Appliquer (Snapshot + ESP)"
                    onTriggered: app.runAction(["pkexec", "/usr/local/bin/nord-update", "apply"])
                  }
                }
              }

              NordSectionCard {
                title: "Canal de mise à jour"
                subtitle: "Stable recommandé pour usage quotidien. Beta et Nightly pour tests."
                NordSegmentedControl {
                  currentValue: app.channel
                  options: [
                    { value: "stable", label: "Stable" },
                    { value: "beta", label: "Beta" },
                    { value: "nightly", label: "Nightly" }
                  ]
                  onSelected: function(ch) {
                    app.channel = ch
                    app.runAction(["pkexec", "/usr/local/bin/nord-update", "channel", ch])
                  }
                }
              }

              NordSectionCard {
                title: "Changelog"
                Repeater {
                  model: app.changelog
                  Text {
                    required property string modelData
                    textFormat: Text.PlainText
                    text: "• " + modelData
                    color: NordTokens.textSecondary
                    font.family: NordTokens.fontUi
                    font.pixelSize: NordTokens.typeBody
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                  }
                }
              }
            }

            // TAB 1: Snapshots & Rollback
            ColumnLayout {
              visible: app.activeTab === 1
              Layout.fillWidth: true
              spacing: NordTokens.spaceLG

              Text {
                textFormat: Text.PlainText
                text: "Snapshots Btrfs & Sauvegardes ESP"
                color: NordTokens.textPrimary
                font.family: NordTokens.fontUi
                font.pixelSize: NordTokens.typeDisplay
                font.bold: true
              }

              NordSectionCard {
                title: "Points de restauration disponibles"
                subtitle: "Le rollback préserve /home, tes jeux, sauvegardes et préférences."
                Text {
                  visible: app.snapshotList.length === 0
                  textFormat: Text.PlainText
                  text: "Aucun snapshot pré-mise à jour trouvé dans /.snapshots."
                  color: NordTokens.textMuted
                  font.family: NordTokens.fontUi
                  font.pixelSize: NordTokens.typeBody
                }
                Repeater {
                  model: app.snapshotList
                  Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 62
                    radius: NordTokens.radiusMD
                    color: NordTokens.bgSurface
                    border.width: 1
                    border.color: NordTokens.borderSubtle
                    RowLayout {
                      anchors.fill: parent
                      anchors.leftMargin: NordTokens.spaceLG
                      anchors.rightMargin: NordTokens.spaceMD
                      ColumnLayout {
                        Layout.fillWidth: true
                        Text {
                          textFormat: Text.PlainText
                          text: modelData.id
                          color: NordTokens.textPrimary
                          font.family: NordTokens.fontMono
                          font.pixelSize: NordTokens.typeLabel
                        }
                        NordBadge {
                          text: modelData.has_esp_backup ? "ESP sauvegardé" : "Btrfs seul"
                          tone: modelData.has_esp_backup ? "success" : "warning"
                        }
                      }
                      NordButton {
                        variant: "danger"
                        label: "Rollback"
                        onTriggered: app.runAction(["pkexec", "/usr/local/bin/nord-update", "rollback", modelData.id])
                      }
                    }
                  }
                }
              }
            }

            // TAB 2: History
            ColumnLayout {
              visible: app.activeTab === 2
              Layout.fillWidth: true
              spacing: NordTokens.spaceLG

              Text {
                textFormat: Text.PlainText
                text: "Historique des transactions"
                color: NordTokens.textPrimary
                font.family: NordTokens.fontUi
                font.pixelSize: NordTokens.typeDisplay
                font.bold: true
              }

              NordSectionCard {
                title: "Dernières opérations"
                Text {
                  visible: app.historyList.length === 0
                  textFormat: Text.PlainText
                  text: "Aucune transaction enregistrée."
                  color: NordTokens.textMuted
                  font.family: NordTokens.fontUi
                  font.pixelSize: NordTokens.typeBody
                }
                Repeater {
                  model: app.historyList
                  Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 56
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
                        text: (modelData.timestamp_utc || "") + "  —  " + (modelData.action || "")
                        color: NordTokens.textPrimary
                        font.family: NordTokens.fontMono
                        font.pixelSize: NordTokens.typeCaption
                        Layout.fillWidth: true
                      }
                      NordBadge {
                        text: modelData.status || "unknown"
                        tone: modelData.status === "success" ? "success" : "danger"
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
