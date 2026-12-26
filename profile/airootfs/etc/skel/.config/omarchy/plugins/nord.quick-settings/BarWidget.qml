import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "nord.quick-settings"
  implicitWidth: 44
  implicitHeight: Math.max(30, button.implicitHeight)

  property bool popupOpen: false
  property int brightnessVal: -1
  property int volumeVal: -1
  property bool mutedState: false
  property string batteryText: "Unavailable"
  property string wifiText: "Off"
  property string powerProfile: "balanced"
  property string desktopProfile: "auto"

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
          root.wifiText = (d.wifi && d.wifi !== "Off") ? "Connected" : "Off"
          root.powerProfile = d.power_profile || "balanced"
          root.desktopProfile = d.desktop_profile || "auto"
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
        ctx.strokeStyle = "#F0F5FC"
        ctx.beginPath(); ctx.moveTo(2, 5.5); ctx.lineTo(16, 5.5); ctx.stroke()
        ctx.beginPath(); ctx.moveTo(2, 12.5); ctx.lineTo(16, 12.5); ctx.stroke()
        ctx.fillStyle = "#0A1424"; ctx.strokeStyle = "#6EB0FF"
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
    contentWidth: popup.fittedContentWidth(Style.space(356))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(12)

      // Header row
      Row {
        width: parent.width
        spacing: Style.space(8)
        Text {
          width: parent.width - statusBadge.width - Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("title")
          color: "#F0F5FC"
          font.family: root.fontUi
          font.pixelSize: 16
          font.weight: Font.DemiBold
        }
        Rectangle {
          id: statusBadge
          width: badgeTxt.implicitWidth + 16
          height: 26
          radius: 8
          color: "#0F1D33"
          border.width: 1
          border.color: "#1C2F4C"
          Text {
            id: badgeTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.batteryText
            color: "#9BB0CE"
            font.family: root.fontMono
            font.pixelSize: 11
          }
        }
      }

      // Brightness card with live progress track
      Rectangle {
        width: parent.width
        height: 70
        radius: 12
        color: "#0F1D33"
        border.width: 1
        border.color: "#1C2F4C"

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
              color: "#F0F5FC"
              font.family: root.fontUi
              font.pixelSize: 13
              font.weight: Font.Medium
            }
            Text {
              width: 60
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: root.brightnessVal >= 0 ? (root.brightnessVal + "%") : "N/A"
              color: "#9BB0CE"
              font.family: root.fontMono
              font.pixelSize: 12
            }
          }
          Row {
            width: parent.width
            spacing: 8
            Rectangle {
              width: 44; height: 28; radius: 8
              color: bDown.containsMouse ? "#162A47" : "#0A1424"
              border.width: 1; border.color: "#1C2F4C"
              scale: bDown.pressed ? 0.96 : 1.0
              Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutQuint } }
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "−"; color: "#F0F5FC"; font.family: root.fontUi; font.pixelSize: 15; font.bold: true }
              MouseArea { id: bDown; anchors.fill: parent; hoverEnabled: true; onClicked: { root.bar.run("brightnessctl set 10%-"); root.refreshStatus() } }
            }
            Rectangle {
              width: parent.width - 104; height: 8; radius: 4
              anchors.verticalCenter: parent.verticalCenter
              color: "#0A1424"
              Rectangle {
                width: root.brightnessVal >= 0 ? Math.max(0, Math.min(parent.width, parent.width * root.brightnessVal / 100)) : 0
                height: parent.height; radius: 4; color: "#2E7CFF"
                Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
              }
            }
            Rectangle {
              width: 44; height: 28; radius: 8
              color: bUp.containsMouse ? "#162A47" : "#0A1424"
              border.width: 1; border.color: "#1C2F4C"
              scale: bUp.pressed ? 0.96 : 1.0
              Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutQuint } }
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+"; color: "#F0F5FC"; font.family: root.fontUi; font.pixelSize: 15; font.bold: true }
              MouseArea { id: bUp; anchors.fill: parent; hoverEnabled: true; onClicked: { root.bar.run("brightnessctl set +10%"); root.refreshStatus() } }
            }
          }
        }
      }

      // Volume card with live progress track
      Rectangle {
        width: parent.width
        height: 70
        radius: 12
        color: "#0F1D33"
        border.width: 1
        border.color: "#1C2F4C"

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
              color: "#F0F5FC"
              font.family: root.fontUi
              font.pixelSize: 13
              font.weight: Font.Medium
            }
            Text {
              width: 70
              horizontalAlignment: Text.AlignRight
              textFormat: Text.PlainText
              text: root.volumeVal >= 0 ? (root.volumeVal + "%") : "N/A"
              color: "#9BB0CE"
              font.family: root.fontMono
              font.pixelSize: 12
            }
          }
          Row {
            width: parent.width
            spacing: 8
            Rectangle {
              width: 44; height: 28; radius: 8
              color: vDown.containsMouse ? "#162A47" : "#0A1424"
              border.width: 1; border.color: "#1C2F4C"
              scale: vDown.pressed ? 0.96 : 1.0
              Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutQuint } }
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "−"; color: "#F0F5FC"; font.family: root.fontUi; font.pixelSize: 15; font.bold: true }
              MouseArea { id: vDown; anchors.fill: parent; hoverEnabled: true; onClicked: { root.bar.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"); root.refreshStatus() } }
            }
            Rectangle {
              width: parent.width - 104; height: 8; radius: 4
              anchors.verticalCenter: parent.verticalCenter
              color: "#0A1424"
              Rectangle {
                width: root.volumeVal >= 0 ? Math.max(0, Math.min(parent.width, parent.width * root.volumeVal / 100)) : 0
                height: parent.height; radius: 4; color: root.mutedState ? "#6F85A6" : "#2E7CFF"
                Behavior on width { NumberAnimation { duration: 110; easing.type: Easing.OutCubic } }
              }
            }
            Rectangle {
              width: 44; height: 28; radius: 8
              color: vUp.containsMouse ? "#162A47" : "#0A1424"
              border.width: 1; border.color: "#1C2F4C"
              scale: vUp.pressed ? 0.96 : 1.0
              Behavior on scale { NumberAnimation { duration: 110; easing.type: Easing.OutQuint } }
              Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+"; color: "#F0F5FC"; font.family: root.fontUi; font.pixelSize: 15; font.bold: true }
              MouseArea { id: vUp; anchors.fill: parent; hoverEnabled: true; onClicked: { root.bar.run("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"); root.refreshStatus() } }
            }
          }
        }
      }

      // Power Profile segmented row
      Column {
        width: parent.width
        spacing: 6
        Text { textFormat: Text.PlainText; text: strings.t("powerProfile"); color: "#9BB0CE"; font.family: root.fontUi; font.pixelSize: 12; font.weight: Font.Medium }
        Row {
          width: parent.width
          spacing: 6
          Repeater {
            model: ["power-saver", "balanced", "performance"]
            Rectangle {
              required property string modelData
              width: (column.width - 12) / 3
              height: 44
              radius: 10
              color: root.powerProfile === modelData ? "#2E7CFF" : "#0F1D33"
              border.width: 1
              border.color: root.powerProfile === modelData ? "#6EB0FF" : "#1C2F4C"
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData === "power-saver" ? "Eco" : (modelData === "balanced" ? "Balanced" : "Perf")
                color: "#F0F5FC"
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

      // Adaptive Profile segmented row
      Column {
        width: parent.width
        spacing: 6
        Text { textFormat: Text.PlainText; text: strings.t("desktopProfile"); color: "#9BB0CE"; font.family: root.fontUi; font.pixelSize: 12; font.weight: Font.Medium }
        Row {
          width: parent.width
          spacing: 6
          Repeater {
            model: ["auto", "handheld", "workstation"]
            Rectangle {
              required property string modelData
              width: (column.width - 12) / 3
              height: 44
              radius: 10
              color: root.desktopProfile === modelData ? "#2E7CFF" : "#0F1D33"
              border.width: 1
              border.color: root.desktopProfile === modelData ? "#6EB0FF" : "#1C2F4C"
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: modelData === "auto" ? "Auto" : (modelData === "handheld" ? "Handheld" : "Workstation")
                color: "#F0F5FC"
                font.family: root.fontUi
                font.pixelSize: 13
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

      // Quick actions: Keyboard + Settings
      Row {
        width: parent.width
        spacing: 8
        Rectangle {
          width: (parent.width - 8) / 2
          height: 44; radius: 10
          color: oskArea.containsMouse ? "#162A47" : "#0F1D33"
          border.width: 1; border.color: "#1C2F4C"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("osk"); color: "#F0F5FC"; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
          MouseArea { id: oskArea; anchors.fill: parent; hoverEnabled: true; onClicked: { root.popupOpen = false; root.bar.run("/usr/local/bin/nord-osk-toggle") } }
        }
        Rectangle {
          width: (parent.width - 8) / 2
          height: 44; radius: 10
          color: ccArea.containsMouse ? "#162A47" : "#0F1D33"
          border.width: 1; border.color: "#1C2F4C"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("controlCenter"); color: "#F0F5FC"; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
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
          color: "#2E7CFF"
          border.width: 1; border.color: "#6EB0FF"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("gamingMode"); color: "#FFFFFF"; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.DemiBold }
          MouseArea { anchors.fill: parent; onClicked: { root.popupOpen = false; root.bar.run("nord-session-select gaming") } }
        }
        Rectangle {
          width: (parent.width - 12) / 3
          height: 46; radius: 10
          color: "#0F1D33"
          border.width: 1; border.color: "#1C2F4C"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("sleep"); color: "#9BB0CE"; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.Medium }
          MouseArea { anchors.fill: parent; onClicked: { root.popupOpen = false; root.bar.run("systemctl suspend") } }
        }
        Rectangle {
          width: (parent.width - 12) / 3
          height: 46; radius: 10
          color: "#2E141D"
          border.width: 1; border.color: "#5A2435"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("shutdown"); color: "#F06A7A"; font.family: root.fontUi; font.pixelSize: 13; font.weight: Font.DemiBold }
          MouseArea { anchors.fill: parent; onClicked: { root.popupOpen = false; root.bar.run("systemctl poweroff") } }
        }
      }
    }
  }
}
