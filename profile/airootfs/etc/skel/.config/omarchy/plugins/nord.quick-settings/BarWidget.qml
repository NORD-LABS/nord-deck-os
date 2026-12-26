import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "nord.quick-settings"
  implicitWidth: Math.max(44, button.implicitWidth)
  implicitHeight: Math.max(32, button.implicitHeight)

  property bool popupOpen: false
  property string brightnessText: "--"
  property string volumeText: "--"
  property string batteryText: "--"
  property string wifiText: "--"
  property string powerProfile: "balanced"
  property string desktopProfile: "auto"

  function close() { popupOpen = false }

  function refreshStatus() {
    if (!statusProc.running) {
      statusProc.running = true
    }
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
          root.brightnessText = d.brightness !== undefined ? (d.brightness + "%") : "--"
          root.volumeText = d.muted ? "Muted" : (d.volume !== undefined ? (d.volume + "%") : "--")
          root.batteryText = d.battery !== undefined ? (d.battery + "% · " + (d.power_w || "--") + "W") : "--"
          root.wifiText = d.wifi || "Off"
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
    text: "\u{F069E}"
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton) {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Row {
        width: parent.width
        spacing: Style.space(8)
        Text {
          textFormat: Text.PlainText
          text: strings.t("title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
        Item { width: 1; height: 1 }
      }

      Text {
        textFormat: Text.PlainText
        text: "BAT " + root.batteryText + "   ·   Wi-Fi: " + root.wifiText
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }

      // Brightness controls (44px touch targets)
      Row {
        width: parent.width
        spacing: Style.space(6)
        Text {
          width: parent.width - 156
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("brightness") + ": " + root.brightnessText
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        Rectangle {
          width: 72; height: 44; radius: 10
          color: bDown.containsMouse ? "#1D3557" : "#12233D"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "-10%"; color: "#F2F6FC"; font.bold: true }
          MouseArea {
            id: bDown; anchors.fill: parent; hoverEnabled: true
            onClicked: { root.bar.run("brightnessctl set 10%-"); root.refreshStatus() }
          }
        }
        Rectangle {
          width: 72; height: 44; radius: 10
          color: bUp.containsMouse ? "#1D3557" : "#12233D"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+10%"; color: "#F2F6FC"; font.bold: true }
          MouseArea {
            id: bUp; anchors.fill: parent; hoverEnabled: true
            onClicked: { root.bar.run("brightnessctl set +10%"); root.refreshStatus() }
          }
        }
      }

      // Volume controls (44px touch targets)
      Row {
        width: parent.width
        spacing: Style.space(6)
        Text {
          width: parent.width - 156
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("volume") + ": " + root.volumeText
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        Rectangle {
          width: 72; height: 44; radius: 10
          color: vDown.containsMouse ? "#1D3557" : "#12233D"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "-5%"; color: "#F2F6FC"; font.bold: true }
          MouseArea {
            id: vDown; anchors.fill: parent; hoverEnabled: true
            onClicked: { root.bar.run("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"); root.refreshStatus() }
          }
        }
        Rectangle {
          width: 72; height: 44; radius: 10
          color: vUp.containsMouse ? "#1D3557" : "#12233D"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+5%"; color: "#F2F6FC"; font.bold: true }
          MouseArea {
            id: vUp; anchors.fill: parent; hoverEnabled: true
            onClicked: { root.bar.run("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"); root.refreshStatus() }
          }
        }
      }

      // Power Profile row
      Text {
        textFormat: Text.PlainText
        text: strings.t("powerProfile")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Row {
        width: parent.width
        spacing: Style.space(6)
        Repeater {
          model: ["power-saver", "balanced", "performance"]
          Rectangle {
            required property string modelData
            width: (column.width - Style.space(12)) / 3
            height: 44
            radius: 10
            color: root.powerProfile === modelData ? "#2E7CFF" : "#12233D"
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: modelData === "power-saver" ? "Eco" : (modelData === "balanced" ? "Balanced" : "Perf")
              color: "#F2F6FC"
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: root.powerProfile === modelData
            }
            MouseArea {
              anchors.fill: parent
              onClicked: {
                root.bar.run("powerprofilesctl set " + modelData)
                root.powerProfile = modelData
              }
            }
          }
        }
      }

      // Adaptive Desktop Profile row
      Text {
        textFormat: Text.PlainText
        text: strings.t("desktopProfile")
        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.72)
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
      Row {
        width: parent.width
        spacing: Style.space(6)
        Repeater {
          model: ["auto", "handheld", "workstation"]
          Rectangle {
            required property string modelData
            width: (column.width - Style.space(12)) / 3
            height: 44
            radius: 10
            color: root.desktopProfile === modelData ? "#2E7CFF" : "#12233D"
            Text {
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: modelData === "auto" ? "Auto" : (modelData === "handheld" ? "Handheld" : "Workstation")
              color: "#F2F6FC"
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
              font.bold: root.desktopProfile === modelData
            }
            MouseArea {
              anchors.fill: parent
              onClicked: {
                root.bar.run("/usr/local/bin/nord-adaptive-profile set " + modelData)
                root.desktopProfile = modelData
              }
            }
          }
        }
      }

      // Quick actions: Virtual Keyboard + Control Center
      Row {
        width: parent.width
        spacing: Style.space(8)
        Rectangle {
          width: (parent.width - Style.space(8)) / 2
          height: 44; radius: 10
          color: oskArea.containsMouse ? "#1D3557" : "#12233D"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("osk"); color: "#F2F6FC"; font.bold: true }
          MouseArea {
            id: oskArea; anchors.fill: parent; hoverEnabled: true
            onClicked: { root.popupOpen = false; root.bar.run("/usr/local/bin/nord-osk-toggle") }
          }
        }
        Rectangle {
          width: (parent.width - Style.space(8)) / 2
          height: 44; radius: 10
          color: ccArea.containsMouse ? "#1D3557" : "#12233D"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("controlCenter"); color: "#F2F6FC"; font.bold: true }
          MouseArea {
            id: ccArea; anchors.fill: parent; hoverEnabled: true
            onClicked: { root.popupOpen = false; root.bar.run("/usr/local/bin/nord-control-center") }
          }
        }
      }

      // Power & Gaming Mode row
      Row {
        width: parent.width
        spacing: Style.space(6)
        Rectangle {
          width: (parent.width - Style.space(12)) / 3
          height: 44; radius: 10
          color: "#2E7CFF"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("gamingMode"); color: "#F2F6FC"; font.pixelSize: Style.font.bodySmall; font.bold: true }
          MouseArea {
            anchors.fill: parent
            onClicked: { root.popupOpen = false; root.bar.run("nord-session-select gaming") }
          }
        }
        Rectangle {
          width: (parent.width - Style.space(12)) / 3
          height: 44; radius: 10
          color: "#12233D"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("sleep"); color: "#C9D8F2"; font.pixelSize: Style.font.bodySmall }
          MouseArea {
            anchors.fill: parent
            onClicked: { root.popupOpen = false; root.bar.run("systemctl suspend") }
          }
        }
        Rectangle {
          width: (parent.width - Style.space(12)) / 3
          height: 44; radius: 10
          color: "#3A1722"
          Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: strings.t("shutdown"); color: "#FF7A87"; font.pixelSize: Style.font.bodySmall; font.bold: true }
          MouseArea {
            anchors.fill: parent
            onClicked: { root.popupOpen = false; root.bar.run("systemctl poweroff") }
          }
        }
      }
    }
  }
}
