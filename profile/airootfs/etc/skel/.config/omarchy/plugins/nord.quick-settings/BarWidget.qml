import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "nord.quick-settings"
  implicitWidth: 44
  implicitHeight: Math.max(32, button.implicitHeight)

  property bool popupOpen: false
  property int brightnessVal: -1
  property int volumeVal: -1
  property bool mutedState: false
  property string batteryText: "Unavailable"
  property string wifiText: "Off"
  property string powerProfile: "balanced"
  property string desktopProfile: "auto"
  property bool reducedMotion: false

  // Aurora 2.0 Pistachio Palette
  readonly property color cCanvas: "#131A12"
  readonly property color cRail: "#20291B"
  readonly property color cSurface: "#2C3626"
  readonly property color cHover: "#36432F"
  readonly property color cBorder: "#3B4A34"
  readonly property color cAccent: "#D5E2B4"
  readonly property color cOnAccent: "#131A12"
  readonly property color cText: "#F3F5ED"
  readonly property color cMuted: "#84966A"
  readonly property int animMs: reducedMotion ? 0 : 100

  readonly property string fontUi: "Adwaita Sans"
  readonly property string fontMono: "JetBrainsMono Nerd Font"

  function close() { popupOpen = false }
  function refreshStatus() {
    if (!statusProc.running) statusProc.running = true
  }

  onPopupOpenChanged: {
    if (popupOpen) refreshStatus()
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: statusProc
    command: ["/usr/local/bin/nord-desktop-status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          root.brightnessVal = (d.brightness !== null && d.brightness !== undefined) ? d.brightness : -1
          root.volumeVal = (d.volume !== null && d.volume !== undefined) ? d.volume : -1
          root.mutedState = Boolean(d.muted)
          root.batteryText = (d.battery !== null && d.battery !== undefined)
            ? (d.battery + "%" + (d.power_w ? (" · " + d.power_w + " W") : ""))
            : "Unavailable"
          root.wifiText = (d.wifi && d.wifi !== "Off") ? d.wifi : "Off"
          root.powerProfile = d.power_profile || "balanced"
          root.desktopProfile = d.desktop_profile || "auto"
          root.reducedMotion = Boolean(d.reduced_motion)
        } catch (e) {}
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
        ctx.lineCap = "round"
        ctx.lineWidth = 1.6
        ctx.strokeStyle = "#F3F5ED"
        ctx.beginPath(); ctx.moveTo(2, 5.5); ctx.lineTo(16, 5.5); ctx.stroke()
        ctx.beginPath(); ctx.moveTo(2, 12.5); ctx.lineTo(16, 12.5); ctx.stroke()
        ctx.fillStyle = "#20291B"; ctx.strokeStyle = "#D5E2B4"
        ctx.beginPath(); ctx.arc(6.5, 5.5, 2.2, 0, Math.PI * 2); ctx.fill(); ctx.stroke()
        ctx.beginPath(); ctx.arc(11.5, 12.5, 2.2, 0, Math.PI * 2); ctx.fill(); ctx.stroke()
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(368))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(12)

      Row {
        width: parent.width
        spacing: Style.space(8)
        Text {
          width: parent.width - statusBadge.width - Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("title")
          color: root.cText
          font.family: root.fontUi
          font.pixelSize: 16
          font.weight: Font.DemiBold
        }
        Rectangle {
          id: statusBadge
          width: badgeTxt.implicitWidth + 16
          height: 26
          radius: 8
          color: root.cSurface
          border.width: 1
          border.color: root.cBorder
          Text {
            id: badgeTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.batteryText
            color: root.cAccent
            font.family: root.fontMono
            font.pixelSize: 11
          }
        }
      }

      // Interactive Brightness Slider
      Rectangle {
        width: parent.width
        height: 74
        radius: 12
        color: root.cSurface
        border.width: 1
        border.color: root.cBorder

        Column {
          anchors.fill: parent
          anchors.margins: 12
          spacing: 8
          Row {
            width: parent.width
            Text {
              width: parent.width - 60
              textFormat: Text.PlainText
              text: strings.t("brightness")
              color: root.cText
              font.family: root.fontUi
              font.pixelSize: 13
              font.weight: Font.Medium
            }
            Text {
              width: 60
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: root.brightnessVal >= 0 ? (root.brightnessVal + "%") : "N/A"
              color: root.cAccent
              font.family: root.fontMono
              font.pixelSize: 12
            }
          }
          Row {
            width: parent.width
            spacing: 8
            Rectangle {
              width: 44; height: 30; radius: 8
              color: bDown.containsMouse ? root.cHover : root.cRail
              border.width: 1; border.color: root.cBorder
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "−"; color: root.cText; font.family: root.fontUi; font.pixelSize: 15; font.bold: true }
              MouseArea { id: bDown; anchors.fill: parent; hoverEnabled: true; onClicked: { root.bar.run("brightnessctl set 10%-"); root.refreshStatus() } }
            }
            Item {
              id: bTrack
              width: parent.width - 104; height: 30
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 8; radius: 4
                color: root.cRail
                Rectangle {
                  width: root.brightnessVal >= 0 ? Math.max(0, Math.min(parent.width, parent.width * root.brightnessVal / 100)) : 0
                  height: parent.height; radius: 4; color: root.cAccent
                  Behavior on width { NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic } }
                }
              }
              MouseArea {
                anchors.fill: parent
                onClicked: function(m) {
                  var pct = Math.max(5, Math.min(100, Math.round((m.x / Math.max(1, bTrack.width)) * 100)))
                  root.brightnessVal = pct
                  root.bar.run("brightnessctl set " + pct + "%")
                }
              }
            }
            Rectangle {
              width: 44; height: 30; radius: 8
              color: bUp.containsMouse ? root.cHover : root.cRail
              border.width: 1; border.color: root.cBorder
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+"; color: root.cText; font.family: root.fontUi; font.pixelSize: 15; font.bold: true }
              MouseArea { id: bUp; anchors.fill: parent; hoverEnabled: true; onClicked: { root.bar.run("brightnessctl set +10%"); root.refreshStatus() } }
            }
          }
        }
      }

      // Interactive Volume Slider
      Rectangle {
        width: parent.width
        height: 74
        radius: 12
        color: root.cSurface
        border.width: 1
        border.color: root.cBorder

        Column {
          anchors.fill: parent
          anchors.margins: 12
          spacing: 8
          Row {
            width: parent.width
            Text {
              width: parent.width - 70
              textFormat: Text.PlainText
              text: root.mutedState ? (strings.t("volume") + " (Muted)") : strings.t("volume")
              color: root.cText
              font.family: root.fontUi
              font.pixelSize: 13
              font.weight: Font.Medium
            }
            Text {
              width: 70
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: root.volumeVal >= 0 ? (root.volumeVal + "%") : "N/A"
              color: root.cAccent
              font.family: root.fontMono
              font.pixelSize: 12
            }
          }
          Row {
            width: parent.width
            spacing: 8
            Rectangle {
              width: 44; height: 30; radius: 8
              color: vDown.containsMouse ? root.cHover : root.cRail
              border.width: 1; border.color: root.cBorder
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "−"; color: root.cText; font.family: root.fontUi; font.pixelSize: 15; font.bold: true }
              MouseArea { id: vDown; anchors.fill: parent; hoverEnabled: true; onClicked: { root.bar.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"); root.refreshStatus() } }
            }
            Item {
              id: vTrack
              width: parent.width - 104; height: 30
              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width; height: 8; radius: 4
                color: root.cRail
                Rectangle {
                  width: root.volumeVal >= 0 ? Math.max(0, Math.min(parent.width, parent.width * root.volumeVal / 100)) : 0
                  height: parent.height; radius: 4; color: root.mutedState ? root.cMuted : root.cAccent
                  Behavior on width { NumberAnimation { duration: root.animMs; easing.type: Easing.OutCubic } }
                }
              }
              MouseArea {
                anchors.fill: parent
                onClicked: function(m) {
                  var pct = Math.max(0, Math.min(100, Math.round((m.x / Math.max(1, vTrack.width)) * 100)))
                  root.volumeVal = pct
                  root.bar.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ " + (pct / 100.0).toFixed(2))
                }
              }
            }
            Rectangle {
              width: 44; height: 30; radius: 8
              color: vUp.containsMouse ? root.cHover : root.cRail
              border.width: 1; border.color: root.cBorder
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+"; color: root.cText; font.family: root.fontUi; font.pixelSize: 15; font.bold: true }
              MouseArea { id: vUp; anchors.fill: parent; hoverEnabled: true; onClicked: { root.bar.run("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"); root.refreshStatus() } }
            }
          }
        }
      }

      // Power Profile segmented row
      Column {
        width: parent.width
        spacing: 6
        Text { textFormat: Text.PlainText; text: strings.t("powerProfile"); color: root.cMuted; font.family: root.fontUi; font.pixelSize: 12; font.weight: Font.Medium }
        Row {
          width: parent.width
          spacing: 6
          Repeater {
            model: ["power-saver", "balanced", "performance"]
            Rectangle {
              required property string modelData
              width: (column.width - 12) / 3
              height: 44; radius: 10
              color: root.powerProfile === modelData ? root.cAccent : root.cSurface
              border.width: 1
              border.color: root.powerProfile === modelData ? root.cAccent : root.cBorder
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData === "power-saver" ? "Eco" : (modelData === "balanced" ? "Balanced" : "Perf")
                color: root.powerProfile === modelData ? root.cOnAccent : root.cText
                font.family: root.fontUi
                font.pixelSize: 13
                font.weight: root.powerProfile === modelData ? Font.DemiBold : Font.Medium
              }
              MouseArea {
                anchors.fill: parent
                onClicked: { root.bar.run("powerprofilesctl set " + modelData); root.powerProfile = modelData }
              }
            }
          }
        }
      }

      // Adaptive Profile segmented row (Auto / Handheld / Workstation / TV)
      Column {
        width: parent.width
        spacing: 6
        Text { textFormat: Text.PlainText; text: strings.t("desktopProfile"); color: root.cMuted; font.family: root.fontUi; font.pixelSize: 12; font.weight: Font.Medium }
        Row {
          width: parent.width
          spacing: 6
          Repeater {
            model: ["auto", "handheld", "workstation", "tv"]
            Rectangle {
              required property string modelData
              width: (column.width - 18) / 4
              height: 44; radius: 10
              color: root.desktopProfile === modelData ? root.cAccent : root.cSurface
              border.width: 1
              border.color: root.desktopProfile === modelData ? root.cAccent : root.cBorder
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData === "auto" ? "Auto" : (modelData === "handheld" ? "Deck" : (modelData === "workstation" ? "Desk" : "TV"))
                color: root.desktopProfile === modelData ? root.cOnAccent : root.cText
                font.family: root.fontUi
                font.pixelSize: 12
                font.weight: root.desktopProfile === modelData ? Font.DemiBold : Font.Medium
              }
              MouseArea {
                anchors.fill: parent
                onClicked: { root.bar.run("/usr/local/bin/nord-adaptive-profile set " + modelData); root.desktopProfile = modelData }
              }
            }
          }
        }
      }

      // Quick actions: Keyboard + Control Center
      Row {
        width: parent.width
        spacing: 8
        Rectangle {
          width: (parent.width - 8) / 2
          height: 44; radius: 10
          color: oskArea.containsMouse ? root.cHover : root.cSurface
          border.width: 1; border.color: root.cBorder
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("osk"); color: root.cText; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
          MouseArea { id: oskArea; anchors.fill: parent; hoverEnabled: true; onClicked: { root.popupOpen = false; root.bar.run("/usr/local/bin/nord-osk-toggle") } }
        }
        Rectangle {
          width: (parent.width - 8) / 2
          height: 44; radius: 10
          color: ccArea.containsMouse ? root.cHover : root.cSurface
          border.width: 1; border.color: root.cBorder
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("controlCenter"); color: root.cText; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
          MouseArea { id: ccArea; anchors.fill: parent; hoverEnabled: true; onClicked: { root.popupOpen = false; root.bar.run("/usr/local/bin/nord-control-center") } }
        }
      }

      // Primary actions: Gaming Mode + Sleep + Shutdown
      Row {
        width: parent.width
        spacing: 6
        Rectangle {
          width: (parent.width - 12) / 3
          height: 46; radius: 10
          color: root.cAccent
          border.width: 1; border.color: root.cAccent
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("gamingMode"); color: root.cOnAccent; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.DemiBold }
          MouseArea { anchors.fill: parent; onClicked: { root.popupOpen = false; root.bar.run("nord-session-select gaming") } }
        }
        Rectangle {
          width: (parent.width - 12) / 3
          height: 46; radius: 10
          color: root.cSurface
          border.width: 1; border.color: root.cBorder
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("sleep"); color: root.cText; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
          MouseArea { anchors.fill: parent; onClicked: { root.popupOpen = false; root.bar.run("systemctl suspend") } }
        }
        Rectangle {
          width: (parent.width - 12) / 3
          height: 46; radius: 10
          color: "#331A1D"
          border.width: 1; border.color: "#663137"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("shutdown"); color: "#E57373"; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.DemiBold }
          MouseArea { anchors.fill: parent; onClicked: { root.popupOpen = false; root.bar.run("systemctl poweroff") } }
        }
      }
    }
  }
}
