import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

ShellRoot {
  id: app

  property int activeTab: 0
  property string kernelVer: "--"
  property string biosVer: "--"
  property string sbState: "--"
  property string batInfo: "--"
  property string powerProfile: "balanced"
  property string desktopProfile: "auto"
  property string wifiName: "--"
  property bool controllerNav: true

  function runCmd(cmdArgs) {
    actionProc.command = cmdArgs
    actionProc.running = true
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
  }

  Process {
    id: actionProc
    onExited: app.refresh()
  }

  Process {
    id: statusProc
    command: ["/usr/local/bin/nord-desktop-status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.kernelVer = d.kernel || "--"
          app.biosVer = d.bios || "--"
          app.sbState = d.secure_boot || "--"
          app.batInfo = (d.battery !== undefined ? d.battery + "%" : "--") + " (" + (d.battery_status || "--") + (d.power_w ? ", " + d.power_w + "W" : "") + ")"
          app.powerProfile = d.power_profile || "balanced"
          app.desktopProfile = d.desktop_profile || "auto"
          app.wifiName = d.wifi || "Off"
          app.controllerNav = Boolean(d.controller_nav)
        } catch (e) {}
      }
    }
  }

  Component.onCompleted: refresh()

  FloatingWindow {
    id: win
    title: "NØRD Control Center"
    implicitWidth: 960
    implicitHeight: 620
    visible: true
    color: "#07101F"

    Shortcut { sequence: "Escape"; onActivated: Qt.quit() }
    Shortcut { sequence: "Up"; onActivated: app.activeTab = Math.max(0, app.activeTab - 1) }
    Shortcut { sequence: "Down"; onActivated: app.activeTab = Math.min(4, app.activeTab + 1) }

    RowLayout {
      anchors.fill: parent
      spacing: 0

      // Left navigation rail (touch targets >= 48px)
      Rectangle {
        Layout.preferredWidth: 240
        Layout.fillHeight: true
        color: "#0A1628"

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 16
          spacing: 8

          Text {
            textFormat: Text.PlainText
            text: "NØRD CONTROL"
            color: "#F2F6FC"
            font.pixelSize: 18
            font.bold: true
            font.letterSpacing: 1.5
          }
          Text {
            textFormat: Text.PlainText
            text: "Project Aurora · Steam Deck"
            color: "#8FA3C4"
            font.pixelSize: 12
          }

          Item { height: 10 }

          Repeater {
            model: ["Desktop & Profile", "Appearance & Dock", "Power & Hardware", "Controller & Input", "System & Gaming"]
            Rectangle {
              required property int index
              required property string modelData
              Layout.fillWidth: true
              Layout.preferredHeight: 48
              radius: 10
              color: app.activeTab === index ? "#2E7CFF" : (tabMa.containsMouse ? "#12233D" : "transparent")
              Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: 14
                textFormat: Text.PlainText
                text: modelData
                color: app.activeTab === index ? "#FFFFFF" : "#C9D8F2"
                font.pixelSize: 14
                font.bold: app.activeTab === index
              }
              MouseArea {
                id: tabMa
                anchors.fill: parent
                hoverEnabled: true
                onClicked: app.activeTab = index
              }
            }
          }

          Item { Layout.fillHeight: true }

          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 48
            radius: 10
            color: "#2E7CFF"
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "Return to Gaming Mode"
              color: "#FFFFFF"
              font.pixelSize: 14
              font.bold: true
            }
            MouseArea {
              anchors.fill: parent
              onClicked: app.runCmd(["nord-session-select", "gaming"])
            }
          }
        }
      }

      // Main content area
      Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: true
        color: "#07101F"

        ColumnLayout {
          anchors.fill: parent
          anchors.margins: 28
          spacing: 18

          // Tab 0: Desktop & Adaptive Profile
          ColumnLayout {
            visible: app.activeTab === 0
            Layout.fillWidth: true
            spacing: 14

            Text { textFormat: Text.PlainText; text: "Adaptive Desktop Profile"; color: "#F2F6FC"; font.pixelSize: 22; font.bold: true }
            Text { textFormat: Text.PlainText; text: "Auto switches between Handheld (internal 7\" display) and Workstation (external monitor)."; color: "#8FA3C4"; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true }

            RowLayout {
              spacing: 10
              Repeater {
                model: ["auto", "handheld", "workstation"]
                Rectangle {
                  required property string modelData
                  Layout.preferredWidth: 160; Layout.preferredHeight: 48; radius: 10
                  color: app.desktopProfile === modelData ? "#2E7CFF" : "#12233D"
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData.toUpperCase(); color: "#F2F6FC"; font.bold: true }
                  MouseArea {
                    anchors.fill: parent
                    onClicked: {
                      app.desktopProfile = modelData
                      app.runCmd(["/usr/local/bin/nord-adaptive-profile", "set", modelData])
                    }
                  }
                }
              }
            }

            Text { textFormat: Text.PlainText; text: "Text Scaling"; color: "#C9D8F2"; font.pixelSize: 15; font.bold: true }
            RowLayout {
              spacing: 10
              Repeater {
                model: [11, 13, 15]
                Rectangle {
                  required property int modelData
                  Layout.preferredWidth: 120; Layout.preferredHeight: 46; radius: 10
                  color: "#12233D"
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData + " pt"; color: "#F2F6FC"; font.bold: true }
                  MouseArea {
                    anchors.fill: parent
                    onClicked: app.runCmd(["omarchy", "display", "text", "size", String(modelData)])
                  }
                }
              }
            }
          }

          // Tab 1: Appearance & Dock
          ColumnLayout {
            visible: app.activeTab === 1
            Layout.fillWidth: true
            spacing: 14

            Text { textFormat: Text.PlainText; text: "Appearance & Dock"; color: "#F2F6FC"; font.pixelSize: 22; font.bold: true }
            RowLayout {
              spacing: 10
              Repeater {
                model: ["nord", "catppuccin", "tokyo-night", "everforest"]
                Rectangle {
                  required property string modelData
                  Layout.preferredWidth: 140; Layout.preferredHeight: 48; radius: 10
                  color: "#12233D"
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData; color: "#F2F6FC"; font.bold: true }
                  MouseArea {
                    anchors.fill: parent
                    onClicked: app.runCmd(["omarchy", "theme", "set", modelData])
                  }
                }
              }
            }

            Text { textFormat: Text.PlainText; text: "Dock Visibility"; color: "#C9D8F2"; font.pixelSize: 15; font.bold: true }
            RowLayout {
              spacing: 10
              Repeater {
                model: ["always", "first-app", "hidden"]
                Rectangle {
                  required property string modelData
                  Layout.preferredWidth: 140; Layout.preferredHeight: 48; radius: 10
                  color: "#12233D"
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData; color: "#F2F6FC"; font.bold: true }
                  MouseArea {
                    anchors.fill: parent
                    onClicked: app.runCmd(["omarchy", "dock", "visibility", modelData])
                  }
                }
              }
            }
          }

          // Tab 2: Power & Hardware
          ColumnLayout {
            visible: app.activeTab === 2
            Layout.fillWidth: true
            spacing: 14

            Text { textFormat: Text.PlainText; text: "Power & Hardware"; color: "#F2F6FC"; font.pixelSize: 22; font.bold: true }
            Text { textFormat: Text.PlainText; text: "Battery: " + app.batInfo + "  ·  Wi-Fi: " + app.wifiName; color: "#8FA3C4"; font.pixelSize: 14 }

            RowLayout {
              spacing: 10
              Repeater {
                model: ["power-saver", "balanced", "performance"]
                Rectangle {
                  required property string modelData
                  Layout.preferredWidth: 160; Layout.preferredHeight: 48; radius: 10
                  color: app.powerProfile === modelData ? "#2E7CFF" : "#12233D"
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: modelData; color: "#F2F6FC"; font.bold: true }
                  MouseArea {
                    anchors.fill: parent
                    onClicked: {
                      app.powerProfile = modelData
                      app.runCmd(["powerprofilesctl", "set", modelData])
                    }
                  }
                }
              }
            }
          }

          // Tab 3: Controller & Input
          ColumnLayout {
            visible: app.activeTab === 3
            Layout.fillWidth: true
            spacing: 12

            Text { textFormat: Text.PlainText; text: "Steam Deck Controller (Desktop Mode)"; color: "#F2F6FC"; font.pixelSize: 22; font.bold: true }
            Text { textFormat: Text.PlainText; text: "D-Pad: Focus window  ·  L1/R1: Workspaces  ·  X: Virtual Keyboard  ·  Y: App Launcher  ·  Start: Control Center  ·  Select: Maximize"; color: "#8FA3C4"; font.pixelSize: 13; wrapMode: Text.WordWrap; Layout.fillWidth: true }

            Rectangle {
              Layout.preferredWidth: 240; Layout.preferredHeight: 48; radius: 10
              color: "#12233D"
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "Toggle Virtual Keyboard"; color: "#F2F6FC"; font.bold: true }
              MouseArea {
                anchors.fill: parent
                onClicked: app.runCmd(["/usr/local/bin/nord-osk-toggle"])
              }
            }
          }

          // Tab 4: System & Gaming Mode
          ColumnLayout {
            visible: app.activeTab === 4
            Layout.fillWidth: true
            spacing: 10

            Text { textFormat: Text.PlainText; text: "System Information"; color: "#F2F6FC"; font.pixelSize: 22; font.bold: true }
            Text { textFormat: Text.PlainText; text: "Kernel: " + app.kernelVer; color: "#C9D8F2"; font.pixelSize: 14 }
            Text { textFormat: Text.PlainText; text: "BIOS: " + app.biosVer; color: "#C9D8F2"; font.pixelSize: 14 }
            Text { textFormat: Text.PlainText; text: "NØRD SECURE BOOT: " + app.sbState; color: "#C9D8F2"; font.pixelSize: 14 }

            Item { height: 8 }
            RowLayout {
              spacing: 10
              Rectangle {
                Layout.preferredWidth: 200; Layout.preferredHeight: 48; radius: 10
                color: "#12233D"
                Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "Refresh Status"; color: "#F2F6FC"; font.bold: true }
                MouseArea { anchors.fill: parent; onClicked: app.refresh() }
              }
              Rectangle {
                Layout.preferredWidth: 200; Layout.preferredHeight: 48; radius: 10
                color: "#3A1722"
                Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "Close Window"; color: "#FF7A87"; font.bold: true }
                MouseArea { anchors.fill: parent; onClicked: Qt.quit() }
              }
            }
          }

          Item { Layout.fillHeight: true }
        }
      }
    }
  }
}
