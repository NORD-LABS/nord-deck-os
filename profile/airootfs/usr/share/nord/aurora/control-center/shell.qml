import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

// NØRD Control Center — NØRD AURORA DESIGN SYSTEM (DESIGN.md)
// Native Qt 6 / QML / Quickshell settings application for Steam Deck LCD.
ShellRoot {
  id: app

  // --- Design tokens (aligned with DESIGN.md & NordTokens.qml) ---
  readonly property color bgCanvas: "#060D18"
  readonly property color bgRail: "#0A1424"
  readonly property color bgSurface: "#0F1D33"
  readonly property color bgSurfaceHover: "#162A47"
  readonly property color borderSubtle: "#1C2F4C"
  readonly property color borderFocus: "#6EB0FF"
  readonly property color textPrimary: "#F0F5FC"
  readonly property color textSecondary: "#9BB0CE"
  readonly property color textMuted: "#6F85A6"
  readonly property color accent: "#2E7CFF"
  readonly property color accentHover: "#478EFF"
  readonly property color accentSoft: "#142D54"
  readonly property color success: "#34C77B"
  readonly property color successSoft: "#0E2E22"
  readonly property color danger: "#F06A7A"
  readonly property color dangerSurface: "#2E141D"
  readonly property color dangerBorder: "#5A2435"

  readonly property string fontUi: "Adwaita Sans"
  readonly property string fontMono: "JetBrainsMono Nerd Font"

  // --- Live state from real system backends ---
  property int activeTab: Number(Quickshell.env("NORD_CC_TAB") || 0)
  property string kernelVer: "--"
  property string biosVer: "--"
  property string sbState: "Unknown"
  property int brightnessVal: 75
  property bool brightnessAvail: false
  property int volumeVal: 50
  property bool volumeAvail: false
  property bool mutedState: false
  property int batteryPct: -1
  property string batteryStatus: "Unknown"
  property string powerWatts: ""
  property string powerProfile: "balanced"
  property string desktopProfile: "auto"
  property string wifiName: "Off"
  property bool controllerNav: true
  property bool reducedMotion: false
  property int textSizePt: 13
  property string activeTheme: "nord"
  property string dockVisibility: "first-app"
  property var displaysList: []

  readonly property int animFast: reducedMotion ? 0 : 110
  readonly property int animMed: reducedMotion ? 0 : 150

  function runCmd(cmdArgs) {
    actionProc.command = cmdArgs
    actionProc.running = true
  }

  function savePref(key, val) {
    var py = "import json,os; p=os.path.expanduser('~/.config/nord/desktop.json'); os.makedirs(os.path.dirname(p),exist_ok=True); d=json.load(open(p)) if os.path.exists(p) else {}; d['" + key + "']=" + (val ? "True" : "False") + "; json.dump(d,open(p,'w'),indent=2)"
    runCmd(["python3", "-c", py])
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
    if (!monProc.running) monProc.running = true
  }

  Process {
    id: monProc
    command: ["hyprctl", "monitors", "-j"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var arr = JSON.parse(this.text)
          var out = []
          for (var i = 0; i < arr.length; i++) {
            var m = arr[i]
            var w = (m.transform === 1 || m.transform === 3) ? m.height : m.width
            var h = (m.transform === 1 || m.transform === 3) ? m.width : m.height
            var hz = m.refreshRate ? Math.round(m.refreshRate) : 60
            out.push({
              name: String(m.name || "Display"),
              spec: w + "×" + h + " @ " + hz + " Hz",
              role: String(m.name || "").indexOf("eDP") === 0 ? "Internal 7\" panel" : "External display"
            })
          }
          app.displaysList = out
        } catch (e) {}
      }
    }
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
          app.sbState = d.secure_boot || "Unknown"
          if (d.brightness !== null && d.brightness !== undefined) {
            app.brightnessVal = d.brightness
            app.brightnessAvail = true
          }
          if (d.volume !== null && d.volume !== undefined) {
            app.volumeVal = d.volume
            app.volumeAvail = true
          }
          app.mutedState = Boolean(d.muted)
          app.batteryPct = (d.battery !== null && d.battery !== undefined) ? d.battery : -1
          app.batteryStatus = d.battery_status || "Unknown"
          app.powerWatts = d.power_w ? String(d.power_w) : ""
          app.powerProfile = d.power_profile || "balanced"
          app.desktopProfile = d.desktop_profile || "auto"
          app.wifiName = d.wifi || "Off"
          app.controllerNav = d.controller_nav !== undefined ? Boolean(d.controller_nav) : true
          app.reducedMotion = d.reduced_motion !== undefined ? Boolean(d.reduced_motion) : false
        } catch (e) {}
      }
    }
  }

  Component.onCompleted: refresh()

  // Reusable tactile segmented button
  component SegButton: Rectangle {
    property string label: ""
    property bool active: false
    signal triggered()

    Layout.fillWidth: true
    Layout.preferredHeight: 46
    radius: 10
    color: active ? app.accent : (ma.containsMouse ? app.bgSurfaceHover : app.bgSurface)
    border.width: 1
    border.color: active ? app.borderFocus : app.borderSubtle
    scale: ma.pressed ? 0.97 : 1.0

    Behavior on color { ColorAnimation { duration: app.animFast; easing.type: Easing.OutCubic } }
    Behavior on scale { NumberAnimation { duration: app.animFast; easing.type: Easing.OutQuint } }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: parent.label
      color: parent.active ? "#FFFFFF" : app.textPrimary
      font.family: app.fontUi
      font.pixelSize: 13
      font.weight: parent.active ? Font.DemiBold : Font.Medium
    }
    MouseArea {
      id: ma
      anchors.fill: parent
      hoverEnabled: true
      onClicked: parent.triggered()
    }
  }

  // Reusable native toggle row (48px+ touch target)
  component ToggleRow: Rectangle {
    property string title: ""
    property string description: ""
    property bool checked: false
    signal toggled(bool newValue)

    Layout.fillWidth: true
    implicitHeight: 68
    radius: 12
    color: app.bgSurface
    border.width: 1
    border.color: rowMa.containsMouse ? app.borderFocus : app.borderSubtle

    RowLayout {
      anchors.fill: parent
      anchors.leftMargin: 16
      anchors.rightMargin: 16
      spacing: 14

      ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        Text {
          textFormat: Text.PlainText
          text: title
          color: app.textPrimary
          font.family: app.fontUi
          font.pixelSize: 14
          font.weight: Font.Medium
        }
        Text {
          textFormat: Text.PlainText
          text: description
          color: app.textSecondary
          font.family: app.fontUi
          font.pixelSize: 12
          elide: Text.ElideRight
          Layout.fillWidth: true
        }
      }

      // Native pill switch
      Rectangle {
        Layout.preferredWidth: 50
        Layout.preferredHeight: 28
        radius: 14
        color: checked ? app.accent : app.bgRail
        border.width: 1
        border.color: checked ? app.borderFocus : app.borderSubtle

        Behavior on color { ColorAnimation { duration: app.animFast; easing.type: Easing.OutCubic } }

        Rectangle {
          width: 22
          height: 22
          radius: 11
          anchors.verticalCenter: parent.verticalCenter
          x: checked ? parent.width - width - 3 : 3
          color: "#FFFFFF"
          Behavior on x { NumberAnimation { duration: app.animMed; easing.type: Easing.OutQuint } }
        }
      }
    }

    MouseArea {
      id: rowMa
      anchors.fill: parent
      hoverEnabled: true
      onClicked: parent.toggled(!parent.checked)
    }
  }

  // Reusable native touch slider row
  component SliderRow: Rectangle {
    property string title: ""
    property int value: 50
    property bool available: true
    property string suffix: "%"
    signal stepped(int delta)

    Layout.fillWidth: true
    implicitHeight: 74
    radius: 12
    color: app.bgSurface
    border.width: 1
    border.color: app.borderSubtle

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 14
      spacing: 8

      RowLayout {
        Layout.fillWidth: true
        Text {
          textFormat: Text.PlainText
          text: title
          color: app.textPrimary
          font.family: app.fontUi
          font.pixelSize: 14
          font.weight: Font.Medium
        }
        Item { Layout.fillWidth: true }
        Text {
          textFormat: Text.PlainText
          text: available ? (value + suffix) : "Unavailable"
          color: available ? app.textPrimary : app.textMuted
          font.family: app.fontMono
          font.pixelSize: 13
          font.weight: Font.DemiBold
        }
      }

      RowLayout {
        Layout.fillWidth: true
        spacing: 10

        Rectangle {
          Layout.preferredWidth: 44
          Layout.preferredHeight: 32
          radius: 8
          color: decMa.containsMouse ? app.bgSurfaceHover : app.bgRail
          border.width: 1
          border.color: app.borderSubtle
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "−"; color: app.textPrimary; font.family: app.fontUi; font.pixelSize: 16; font.bold: true }
          MouseArea { id: decMa; anchors.fill: parent; hoverEnabled: true; onClicked: if (available) stepped(-10) }
        }

        // Visual progress track
        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: 8
          radius: 4
          color: app.bgRail
          border.width: 1
          border.color: app.borderSubtle

          Rectangle {
            width: available ? Math.max(0, Math.min(parent.width, parent.width * (value / 100.0))) : 0
            height: parent.height
            radius: 4
            color: app.accent
            Behavior on width { NumberAnimation { duration: app.animFast; easing.type: Easing.OutCubic } }
          }
        }

        Rectangle {
          Layout.preferredWidth: 44
          Layout.preferredHeight: 32
          radius: 8
          color: incMa.containsMouse ? app.bgSurfaceHover : app.bgRail
          border.width: 1
          border.color: app.borderSubtle
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+"; color: app.textPrimary; font.family: app.fontUi; font.pixelSize: 16; font.bold: true }
          MouseArea { id: incMa; anchors.fill: parent; hoverEnabled: true; onClicked: if (available) stepped(10) }
        }
      }
    }
  }

  FloatingWindow {
    id: win
    title: "NØRD Control Center"
    implicitWidth: 980
    implicitHeight: 620
    visible: true
    color: app.bgCanvas

    Shortcut { sequence: "Escape"; onActivated: Qt.quit() }
    Shortcut { sequence: "Up"; onActivated: app.activeTab = Math.max(0, app.activeTab - 1) }
    Shortcut { sequence: "Down"; onActivated: app.activeTab = Math.min(4, app.activeTab + 1) }
    Shortcut { sequence: "PageUp"; onActivated: app.activeTab = Math.max(0, app.activeTab - 1) }
    Shortcut { sequence: "PageDown"; onActivated: app.activeTab = Math.min(4, app.activeTab + 1) }

    ColumnLayout {
      anchors.fill: parent
      spacing: 0

      RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 0

        // --- Left navigation rail ---
        Rectangle {
          Layout.preferredWidth: 248
          Layout.fillHeight: true
          color: app.bgRail

          // Right structural hairline
          Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            width: 1
            color: app.borderSubtle
          }

          ColumnLayout {
            anchors.fill: parent
            anchors.margins: 18
            spacing: 6

            // Brand header (restrained industrial typography)
            RowLayout {
              Layout.fillWidth: true
              spacing: 10
              Rectangle {
                width: 28; height: 28; radius: 8
                color: app.accentSoft
                border.width: 1; border.color: app.accent
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "Ø"
                  color: app.textPrimary
                  font.family: app.fontUi
                  font.pixelSize: 15
                  font.bold: true
                }
              }
              ColumnLayout {
                spacing: 0
                Text {
                  textFormat: Text.PlainText
                  text: "NØRD Settings"
                  color: app.textPrimary
                  font.family: app.fontUi
                  font.pixelSize: 16
                  font.weight: Font.DemiBold
                }
                Text {
                  textFormat: Text.PlainText
                  text: "Aurora Desktop"
                  color: app.textMuted
                  font.family: app.fontUi
                  font.pixelSize: 12
                }
              }
            }

            Item { height: 12 }

            Repeater {
              model: [
                { name: "Display & Profile", sub: "Adaptive layout, scaling" },
                { name: "Power & Audio", sub: "Brightness, volume, TDP" },
                { name: "Appearance & Dock", sub: "Theme, dock behavior" },
                { name: "Controller & Input", sub: "Gamepad nav, OSK" },
                { name: "System & Security", sub: "Kernel, Secure Boot" }
              ]
              Rectangle {
                required property int index
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: 52
                radius: 10
                color: app.activeTab === index ? app.accentSoft : (tabMa.containsMouse ? app.bgSurface : "transparent")
                border.width: app.activeTab === index ? 2 : 1
                border.color: app.activeTab === index ? app.borderFocus : "transparent"
                scale: tabMa.pressed ? 0.98 : 1.0

                Behavior on color { ColorAnimation { duration: app.animFast; easing.type: Easing.OutCubic } }
                Behavior on scale { NumberAnimation { duration: app.animFast; easing.type: Easing.OutQuint } }

                ColumnLayout {
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.leftMargin: 14
                  anchors.rightMargin: 12
                  spacing: 1

                  Text {
                    textFormat: Text.PlainText
                    text: modelData.name
                    color: app.activeTab === index ? "#FFFFFF" : app.textPrimary
                    font.family: app.fontUi
                    font.pixelSize: 14
                    font.weight: app.activeTab === index ? Font.DemiBold : Font.Medium
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: modelData.sub
                    color: app.activeTab === index ? app.textSecondary : app.textMuted
                    font.family: app.fontUi
                    font.pixelSize: 11
                  }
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

            // Primary Steam Deck action: Return to Gaming Mode
            Rectangle {
              Layout.fillWidth: true
              Layout.preferredHeight: 48
              radius: 12
              color: gmMa.containsMouse ? app.accentHover : app.accent
              border.width: 1
              border.color: app.borderFocus
              scale: gmMa.pressed ? 0.97 : 1.0

              Behavior on color { ColorAnimation { duration: app.animFast } }
              Behavior on scale { NumberAnimation { duration: app.animFast; easing.type: Easing.OutQuint } }

              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: "Return to Gaming Mode"
                color: "#FFFFFF"
                font.family: app.fontUi
                font.pixelSize: 14
                font.weight: Font.DemiBold
              }
              MouseArea {
                id: gmMa
                anchors.fill: parent
                hoverEnabled: true
                onClicked: app.runCmd(["nord-session-select", "gaming"])
              }
            }
          }
        }

        // --- Main content pane ---
        Rectangle {
          Layout.fillWidth: true
          Layout.fillHeight: true
          color: app.bgCanvas

          ColumnLayout {
            id: contentCol
            anchors.fill: parent
            anchors.margins: 28
            spacing: 18

            // Tab 0: Display & Adaptive Profile
            ColumnLayout {
              visible: app.activeTab === 0
              Layout.fillWidth: true
              spacing: 16

              ColumnLayout {
                spacing: 4
                Text { textFormat: Text.PlainText; text: "Display & Profile"; color: app.textPrimary; font.family: app.fontUi; font.pixelSize: 24; font.bold: true }
                Text { textFormat: Text.PlainText; text: "Automatically switches between Handheld on the 7-inch panel and Workstation on external displays."; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 14; wrapMode: Text.WordWrap; Layout.fillWidth: true }
              }

              // Profile group container
              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 96
                radius: 12
                color: app.bgRail
                border.width: 1
                border.color: app.borderSubtle

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: 14
                  spacing: 10
                  Text { textFormat: Text.PlainText; text: "Desktop profile"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SegButton {
                      label: "Automatic"
                      active: app.desktopProfile === "auto"
                      onTriggered: { app.desktopProfile = "auto"; app.runCmd(["/usr/local/bin/nord-adaptive-profile", "set", "auto"]) }
                    }
                    SegButton {
                      label: "Handheld"
                      active: app.desktopProfile === "handheld"
                      onTriggered: { app.desktopProfile = "handheld"; app.runCmd(["/usr/local/bin/nord-adaptive-profile", "set", "handheld"]) }
                    }
                    SegButton {
                      label: "Workstation"
                      active: app.desktopProfile === "workstation"
                      onTriggered: { app.desktopProfile = "workstation"; app.runCmd(["/usr/local/bin/nord-adaptive-profile", "set", "workstation"]) }
                    }
                  }
                }
              }

              // Text scaling group
              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 96
                radius: 12
                color: app.bgRail
                border.width: 1
                border.color: app.borderSubtle

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: 14
                  spacing: 10
                  Text { textFormat: Text.PlainText; text: "Interface text size"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SegButton { label: "Compact (11 pt)"; active: app.textSizePt === 11; onTriggered: { app.textSizePt = 11; app.runCmd(["omarchy", "display", "text", "size", "11"]) } }
                    SegButton { label: "Standard (13 pt)"; active: app.textSizePt === 13; onTriggered: { app.textSizePt = 13; app.runCmd(["omarchy", "display", "text", "size", "13"]) } }
                    SegButton { label: "Large (15 pt)"; active: app.textSizePt === 15; onTriggered: { app.textSizePt = 15; app.runCmd(["omarchy", "display", "text", "size", "15"]) } }
                  }
                }
              }

              // Connected displays (live Hyprland telemetry)
              Rectangle {
                Layout.fillWidth: true
                implicitHeight: Math.max(78, 42 + app.displaysList.length * 32)
                radius: 12
                color: app.bgRail
                border.width: 1
                border.color: app.borderSubtle

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: 14
                  spacing: 6
                  Text { textFormat: Text.PlainText; text: "Connected displays"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
                  Repeater {
                    model: app.displaysList
                    RowLayout {
                      required property var modelData
                      Layout.fillWidth: true
                      spacing: 12
                      Rectangle {
                        width: 8; height: 8; radius: 4
                        color: app.success
                      }
                      Text { textFormat: Text.PlainText; text: modelData.name; color: app.textPrimary; font.family: app.fontMono; font.pixelSize: 12; font.weight: Font.DemiBold; Layout.preferredWidth: 72 }
                      Text { textFormat: Text.PlainText; text: modelData.role; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13; Layout.fillWidth: true }
                      Text { textFormat: Text.PlainText; text: modelData.spec; color: app.textPrimary; font.family: app.fontMono; font.pixelSize: 12 }
                    }
                  }
                }
              }

              ToggleRow {
                title: "Reduce motion"
                description: "Disable UI transitions and spring motion for instant feedback."
                checked: app.reducedMotion
                onToggled: function(v) { app.reducedMotion = v; app.savePref("reduced_motion", v) }
              }
            }

            // Tab 1: Power & Audio
            ColumnLayout {
              visible: app.activeTab === 1
              Layout.fillWidth: true
              spacing: 14

              ColumnLayout {
                spacing: 4
                Text { textFormat: Text.PlainText; text: "Power & Audio"; color: app.textPrimary; font.family: app.fontUi; font.pixelSize: 24; font.bold: true }
                RowLayout {
                  spacing: 16
                  Text {
                    textFormat: Text.PlainText
                    text: "Battery " + (app.batteryPct >= 0 ? (app.batteryPct + "% (" + app.batteryStatus + (app.powerWatts ? ", " + app.powerWatts + " W" : "") + ")") : "Unavailable")
                    color: app.textSecondary
                    font.family: app.fontMono
                    font.pixelSize: 12
                  }
                  Text {
                    textFormat: Text.PlainText
                    text: "Wi-Fi: " + (app.wifiName !== "Off" ? "Connected" : "Disconnected")
                    color: app.textSecondary
                    font.family: app.fontUi
                    font.pixelSize: 13
                  }
                }
              }

              SliderRow {
                title: "Display brightness"
                value: app.brightnessVal
                available: app.brightnessAvail
                onStepped: function(d) {
                  app.brightnessVal = Math.max(5, Math.min(100, app.brightnessVal + d))
                  app.runCmd(["brightnessctl", "set", d > 0 ? ("+" + d + "%") : (Math.abs(d) + "%-")])
                }
              }

              SliderRow {
                title: app.mutedState ? "Speaker volume (Muted)" : "Speaker volume"
                value: app.volumeVal
                available: app.volumeAvail
                onStepped: function(d) {
                  app.volumeVal = Math.max(0, Math.min(100, app.volumeVal + d))
                  app.runCmd(["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", d > 0 ? (d + "%+") : (Math.abs(d) + "%-")])
                }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 96
                radius: 12
                color: app.bgRail
                border.width: 1
                border.color: app.borderSubtle

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: 14
                  spacing: 10
                  Text { textFormat: Text.PlainText; text: "Power profile"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SegButton { label: "Power saver"; active: app.powerProfile === "power-saver"; onTriggered: { app.powerProfile = "power-saver"; app.runCmd(["powerprofilesctl", "set", "power-saver"]) } }
                    SegButton { label: "Balanced"; active: app.powerProfile === "balanced"; onTriggered: { app.powerProfile = "balanced"; app.runCmd(["powerprofilesctl", "set", "balanced"]) } }
                    SegButton { label: "Performance"; active: app.powerProfile === "performance"; onTriggered: { app.powerProfile = "performance"; app.runCmd(["powerprofilesctl", "set", "performance"]) } }
                  }
                }
              }
            }

            // Tab 2: Appearance & Dock
            ColumnLayout {
              visible: app.activeTab === 2
              Layout.fillWidth: true
              spacing: 16

              ColumnLayout {
                spacing: 4
                Text { textFormat: Text.PlainText; text: "Appearance & Dock"; color: app.textPrimary; font.family: app.fontUi; font.pixelSize: 24; font.bold: true }
                Text { textFormat: Text.PlainText; text: "System theme and bottom dock visibility."; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 14 }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 96
                radius: 12
                color: app.bgRail
                border.width: 1
                border.color: app.borderSubtle

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: 14
                  spacing: 10
                  Text { textFormat: Text.PlainText; text: "Color theme"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SegButton { label: "NØRD"; active: app.activeTheme === "nord"; onTriggered: { app.activeTheme = "nord"; app.runCmd(["omarchy", "theme", "set", "nord"]) } }
                    SegButton { label: "Catppuccin"; active: app.activeTheme === "catppuccin"; onTriggered: { app.activeTheme = "catppuccin"; app.runCmd(["omarchy", "theme", "set", "catppuccin"]) } }
                    SegButton { label: "Tokyo Night"; active: app.activeTheme === "tokyo-night"; onTriggered: { app.activeTheme = "tokyo-night"; app.runCmd(["omarchy", "theme", "set", "tokyo-night"]) } }
                  }
                }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 96
                radius: 12
                color: app.bgRail
                border.width: 1
                border.color: app.borderSubtle

                ColumnLayout {
                  anchors.fill: parent
                  anchors.margins: 14
                  spacing: 10
                  Text { textFormat: Text.PlainText; text: "Dock visibility"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
                  RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    SegButton { label: "Always visible"; active: app.dockVisibility === "always"; onTriggered: { app.dockVisibility = "always"; app.runCmd(["omarchy", "dock", "visibility", "always"]) } }
                    SegButton { label: "Smart auto-hide"; active: app.dockVisibility === "first-app"; onTriggered: { app.dockVisibility = "first-app"; app.runCmd(["omarchy", "dock", "visibility", "first-app"]) } }
                    SegButton { label: "Hidden"; active: app.dockVisibility === "hidden"; onTriggered: { app.dockVisibility = "hidden"; app.runCmd(["omarchy", "dock", "visibility", "hidden"]) } }
                  }
                }
              }
            }

            // Tab 3: Controller & Input
            ColumnLayout {
              visible: app.activeTab === 3
              Layout.fillWidth: true
              spacing: 16

              ColumnLayout {
                spacing: 4
                Text { textFormat: Text.PlainText; text: "Controller & Input"; color: app.textPrimary; font.family: app.fontUi; font.pixelSize: 24; font.bold: true }
                Text { textFormat: Text.PlainText; text: "Desktop-only gamepad navigation. Automatically disabled in Gaming Mode so Steam Input is never intercepted."; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 14; wrapMode: Text.WordWrap; Layout.fillWidth: true }
              }

              ToggleRow {
                title: "Desktop controller navigation"
                description: "Use D-pad, sticks, L1/R1, X, and Y to operate Hyprland without a keyboard."
                checked: app.controllerNav
                onToggled: function(v) { app.controllerNav = v; app.savePref("controller_nav", v) }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 142
                radius: 12
                color: app.bgSurface
                border.width: 1
                border.color: app.borderSubtle

                GridLayout {
                  anchors.fill: parent
                  anchors.margins: 16
                  columns: 2
                  columnSpacing: 20
                  rowSpacing: 10

                  Text { textFormat: Text.PlainText; text: "D-Pad / Left Stick"; color: app.textPrimary; font.family: app.fontMono; font.pixelSize: 12 }
                  Text { textFormat: Text.PlainText; text: "Move window focus"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13 }
                  Text { textFormat: Text.PlainText; text: "L1 / R1"; color: app.textPrimary; font.family: app.fontMono; font.pixelSize: 12 }
                  Text { textFormat: Text.PlainText; text: "Previous / next workspace"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13 }
                  Text { textFormat: Text.PlainText; text: "X / Y"; color: app.textPrimary; font.family: app.fontMono; font.pixelSize: 12 }
                  Text { textFormat: Text.PlainText; text: "Virtual keyboard / App launcher"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13 }
                  Text { textFormat: Text.PlainText; text: "Start / Select"; color: app.textPrimary; font.family: app.fontMono; font.pixelSize: 12 }
                  Text { textFormat: Text.PlainText; text: "Control Center / Maximize window"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13 }
                }
              }

              RowLayout {
                spacing: 10
                SegButton {
                  label: "Toggle virtual keyboard"
                  active: false
                  onTriggered: app.runCmd(["/usr/local/bin/nord-osk-toggle"])
                }
              }
            }

            // Tab 4: System & Security
            ColumnLayout {
              visible: app.activeTab === 4
              Layout.fillWidth: true
              spacing: 16

              ColumnLayout {
                spacing: 4
                Text { textFormat: Text.PlainText; text: "System & Security"; color: app.textPrimary; font.family: app.fontUi; font.pixelSize: 24; font.bold: true }
                Text { textFormat: Text.PlainText; text: "Read-only hardware and firmware status reported by the running system."; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 14 }
              }

              Rectangle {
                Layout.fillWidth: true
                implicitHeight: 156
                radius: 12
                color: app.bgSurface
                border.width: 1
                border.color: app.borderSubtle

                GridLayout {
                  anchors.fill: parent
                  anchors.margins: 18
                  columns: 2
                  columnSpacing: 24
                  rowSpacing: 14

                  Text { textFormat: Text.PlainText; text: "Kernel"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13 }
                  Text { textFormat: Text.PlainText; text: app.kernelVer; color: app.textPrimary; font.family: app.fontMono; font.pixelSize: 13; font.weight: Font.Medium }

                  Text { textFormat: Text.PlainText; text: "Firmware"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13 }
                  Text { textFormat: Text.PlainText; text: "Steam Deck Jupiter (" + app.biosVer + ")"; color: app.textPrimary; font.family: app.fontMono; font.pixelSize: 13; font.weight: Font.Medium }

                  Text { textFormat: Text.PlainText; text: "NØRD Secure Boot"; color: app.textSecondary; font.family: app.fontUi; font.pixelSize: 13 }
                  Rectangle {
                    implicitWidth: sbTxt.implicitWidth + 18
                    implicitHeight: 26
                    radius: 8
                    color: app.sbState === "Enabled" ? app.successSoft : app.bgRail
                    border.width: 1
                    border.color: app.sbState === "Enabled" ? app.success : app.borderSubtle
                    Text {
                      id: sbTxt
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: app.sbState
                      color: app.sbState === "Enabled" ? app.success : app.textSecondary
                      font.family: app.fontMono
                      font.pixelSize: 12
                      font.weight: Font.DemiBold
                    }
                  }
                }
              }

              RowLayout {
                Layout.fillWidth: true
                spacing: 10
                SegButton { label: "Refresh hardware status"; active: false; onTriggered: app.refresh() }
                Rectangle {
                  Layout.fillWidth: true
                  Layout.preferredHeight: 46
                  radius: 10
                  color: app.dangerSurface
                  border.width: 1
                  border.color: app.dangerBorder
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "Close window"; color: app.danger; font.family: app.fontUi; font.pixelSize: 13; font.weight: Font.DemiBold }
                  MouseArea { anchors.fill: parent; onClicked: Qt.quit() }
                }
              }
            }

            Item { Layout.fillHeight: true }
          }
        }
      }

      // --- Bottom controller & keyboard legend bar (SteamOS / PS5 ergonomics) ---
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 40
        color: app.bgRail

        Rectangle {
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: 1
          color: app.borderSubtle
        }

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: 20
          anchors.rightMargin: 20
          spacing: 18

          Text { textFormat: Text.PlainText; text: "↑↓  Section"; color: app.textSecondary; font.family: app.fontMono; font.pixelSize: 12 }
          Text { textFormat: Text.PlainText; text: "A / Click  Select"; color: app.textSecondary; font.family: app.fontMono; font.pixelSize: 12 }
          Text { textFormat: Text.PlainText; text: "B / Esc  Close"; color: app.textSecondary; font.family: app.fontMono; font.pixelSize: 12 }
          Item { Layout.fillWidth: true }
          Text {
            textFormat: Text.PlainText
            text: app.reducedMotion ? "Reduced motion active" : "60 Hz native"
            color: app.textMuted
            font.family: app.fontMono
            font.pixelSize: 11
          }
        }
      }
    }
  }
}
