import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Nord.Tokens
import Nord.Components

// NØRD Control Center — AURORA 2.0 (Pistachio & Aurora Classic)
// Modular native Qt 6 / QML / Quickshell settings hub with full controller nav,
// FR/EN i18n, Handheld/Workstation/TV modes, accessibility, and NØRD Ecosystem links.
ShellRoot {
  id: app

  property int activeTab: Number(Quickshell.env("NORD_CC_TAB") || 0)
  property string kernelVer: "--"
  property string biosVer: "--"
  property string sbState: "Unknown"
  property string osVersion: "0.2.0"
  property string osChannel: "stable"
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
  property var displaysList: []

  // Bilingual FR / EN dictionary
  readonly property var i18n: ({
    fr: {
      appTitle: "NØRD Control Center",
      tabDisplay: "Affichage & Mode",
      tabAppearance: "Apparence & Accès",
      tabPower: "Énergie & Audio",
      tabEcosystem: "Écosystème NØRD",
      tabSystem: "Système & Sécurité",
      displayProfileTitle: "Profil adaptatif",
      displayProfileSub: "Adapte automatiquement les marges, la taille du texte et le dock.",
      connectedDisplays: "Écrans connectés",
      themeTitle: "Thème Aurora 2.0",
      themeSub: "Pistachio est le thème officiel NØRD DECK OS. Aurora Classic conserve le thème bleu marine.",
      langTitle: "Langue de l'interface",
      accessTitle: "Accessibilité & Mouvement",
      reducedMotion: "Réduire les animations",
      reducedMotionDesc: "Désactive les transitions QML et Hyprland globalement.",
      highContrast: "Contraste élevé",
      highContrastDesc: "Renforce les bordures et les anneaux de focus.",
      controllerNav: "Navigation à la manette",
      controllerNavDesc: "D-Pad, stick gauche et gâchettes en mode Desktop (sans conflit avec Gaming Mode).",
      textScale: "Taille du texte",
      brightness: "Luminosité écran",
      volume: "Volume système",
      powerProfile: "Profil énergétique",
      battery: "Batterie",
      wifi: "Réseau Wi-Fi",
      returnGaming: "Retourner en Gaming Mode",
      ecoTitle: "Applications natives NØRD",
      ecoSub: "Toutes partagent Aurora 2.0, les design tokens et les backends système réels.",
      sysTitle: "Informations matérielles & Sécurité",
      kernel: "Noyau Linux",
      bios: "BIOS Steam Deck",
      secureBoot: "NØRD Secure Boot",
      osVer: "Version NØRD DECK OS",
      openBtn: "Ouvrir"
    },
    en: {
      appTitle: "NØRD Control Center",
      tabDisplay: "Display & Mode",
      tabAppearance: "Appearance & Access",
      tabPower: "Power & Audio",
      tabEcosystem: "NØRD Ecosystem",
      tabSystem: "System & Security",
      displayProfileTitle: "Adaptive Profile",
      displayProfileSub: "Automatically adapts gaps, typography scale, and dock behavior.",
      connectedDisplays: "Connected Displays",
      themeTitle: "Aurora 2.0 Theme",
      themeSub: "Pistachio is the signature NØRD DECK OS palette. Aurora Classic preserves the original navy theme.",
      langTitle: "Interface Language",
      accessTitle: "Accessibility & Motion",
      reducedMotion: "Reduced Motion",
      reducedMotionDesc: "Disables QML and Hyprland animations globally.",
      highContrast: "High Contrast",
      highContrastDesc: "Boosts structural borders and controller focus rings.",
      controllerNav: "Controller Navigation",
      controllerNavDesc: "D-Pad, left stick, and triggers in Desktop Mode (never interferes with Gaming Mode).",
      textScale: "Text Scale",
      brightness: "Display Brightness",
      volume: "System Volume",
      powerProfile: "Power Profile",
      battery: "Battery",
      wifi: "Wi-Fi Network",
      returnGaming: "Return to Gaming Mode",
      ecoTitle: "Native NØRD Applications",
      ecoSub: "Every app shares Aurora 2.0 tokens and real hardware/system backends.",
      sysTitle: "Hardware & Security",
      kernel: "Linux Kernel",
      bios: "Steam Deck BIOS",
      secureBoot: "NØRD Secure Boot",
      osVer: "NØRD DECK OS Version",
      openBtn: "Open"
    }
  })

  function t(key) {
    var dict = i18n[NordTokens.lang] || i18n.fr
    return dict[key] || key
  }

  function runCmd(cmdArgs) {
    actionProc.command = cmdArgs
    actionProc.running = true
  }

  function savePref(key, val) {
    var vJson = JSON.stringify(val)
    var py = "import json,os; p=os.path.expanduser('~/.config/nord/desktop.json'); os.makedirs(os.path.dirname(p),exist_ok=True); d=json.load(open(p)) if os.path.exists(p) else {}; d[" + JSON.stringify(key) + "]=json.loads(" + JSON.stringify(vJson) + "); json.dump(d,open(p,'w'),indent=2)"
    runCmd(["python3", "-c", py])
  }

  function refresh() {
    if (!statusProc.running) statusProc.running = true
    if (!monProc.running) monProc.running = true
  }

  Process {
    id: actionProc
    onExited: app.refresh()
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
    id: statusProc
    command: ["/usr/local/bin/nord-desktop-status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.kernelVer = d.kernel || "--"
          app.biosVer = d.bios || "--"
          app.sbState = d.secure_boot || "Unknown"
          app.osVersion = (d.os_version || "0.2.0") + " · " + (d.os_codename || "Aurora")
          app.osChannel = d.os_channel || "stable"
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

          NordTokens.reducedMotion = Boolean(d.reduced_motion)
          NordTokens.highContrast = Boolean(d.high_contrast)
          NordTokens.fontScale = d.font_scale ? Number(d.font_scale) : 1.0
          NordTokens.themeName = d.theme || "pistachio"
          NordTokens.lang = d.lang || "fr"
          NordTokens.displayMode = (d.desktop_profile === "tv" || d.desktop_profile === "workstation")
            ? d.desktop_profile : "handheld"
        } catch (e) {}
      }
    }
  }

  Component.onCompleted: refresh()

  FloatingWindow {
    id: win
    title: app.t("appTitle")
    implicitWidth: 1020
    implicitHeight: 680
    color: NordTokens.bgCanvas

    Shortcut { sequence: "Escape"; onActivated: Qt.quit() }
    Shortcut { sequence: "Ctrl+Tab"; onActivated: app.activeTab = (app.activeTab + 1) % 5 }
    Shortcut { sequence: "Ctrl+Shift+Tab"; onActivated: app.activeTab = (app.activeTab + 4) % 5 }

    ColumnLayout {
      anchors.fill: parent
      spacing: 0

      RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 0

        // Left navigation rail
        Rectangle {
          Layout.preferredWidth: NordTokens.isTv ? 270 : 230
          Layout.fillHeight: true
          color: NordTokens.bgRail
          border.width: 1
          border.color: NordTokens.borderSubtle

          ColumnLayout {
            anchors.fill: parent
            anchors.margins: NordTokens.spaceLG
            spacing: NordTokens.spaceSM

            RowLayout {
              Layout.fillWidth: true
              spacing: NordTokens.spaceSM
              Rectangle {
                width: 30; height: 30; radius: 8
                color: NordTokens.accent
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: "Ø"
                  color: NordTokens.textOnAccent
                  font.family: NordTokens.fontUi
                  font.pixelSize: 16
                  font.bold: true
                }
              }
              ColumnLayout {
                spacing: 0
                Text {
                  textFormat: Text.PlainText
                  text: "NØRD DECK OS"
                  color: NordTokens.textPrimary
                  font.family: NordTokens.fontUi
                  font.pixelSize: NordTokens.typeLabel
                  font.bold: true
                }
                Text {
                  textFormat: Text.PlainText
                  text: "Aurora 2.0"
                  color: NordTokens.textMuted
                  font.family: NordTokens.fontMono
                  font.pixelSize: 11
                }
              }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: NordTokens.borderSubtle }

            Repeater {
              model: [
                app.t("tabDisplay"),
                app.t("tabAppearance"),
                app.t("tabPower"),
                app.t("tabEcosystem"),
                app.t("tabSystem")
              ]
              NordButton {
                required property string modelData
                required property int index
                Layout.fillWidth: true
                label: modelData
                active: app.activeTab === index
                onTriggered: app.activeTab = index
              }
            }

            Item { Layout.fillHeight: true }

            NordButton {
              Layout.fillWidth: true
              variant: "primary"
              label: app.t("returnGaming")
              onTriggered: app.runCmd(["nord-session-select", "gaming"])
            }
          }
        }

        // Main content pane
        Flickable {
          Layout.fillWidth: true
          Layout.fillHeight: true
          contentWidth: width
          contentHeight: contentCol.implicitHeight + NordTokens.spaceXL * 2
          clip: true

          ColumnLayout {
            id: contentCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: NordTokens.spaceXL
            spacing: NordTokens.spaceLG

            // TAB 0 — Display & Mode
            ColumnLayout {
              visible: app.activeTab === 0
              Layout.fillWidth: true
              spacing: NordTokens.spaceLG

              Text {
                textFormat: Text.PlainText
                text: app.t("tabDisplay")
                color: NordTokens.textPrimary
                font.family: NordTokens.fontUi
                font.pixelSize: NordTokens.typeDisplay
                font.bold: true
              }

              NordSectionCard {
                title: app.t("displayProfileTitle")
                subtitle: app.t("displayProfileSub")

                NordSegmentedControl {
                  currentValue: app.desktopProfile
                  options: [
                    { value: "auto", label: "Auto" },
                    { value: "handheld", label: "Handheld (1280×800)" },
                    { value: "workstation", label: "Workstation" },
                    { value: "tv", label: "TV (10-ft)" }
                  ]
                  onSelected: function(val) {
                    app.desktopProfile = val
                    NordTokens.displayMode = (val === "tv" || val === "workstation") ? val : "handheld"
                    app.runCmd(["/usr/local/bin/nord-adaptive-profile", "set", val])
                  }
                }
              }

              NordSectionCard {
                title: app.t("connectedDisplays")
                Repeater {
                  model: app.displaysList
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
                      anchors.margins: NordTokens.spaceMD
                      Text {
                        textFormat: Text.PlainText
                        text: modelData.name + "  —  " + modelData.role
                        color: NordTokens.textPrimary
                        font.family: NordTokens.fontUi
                        font.pixelSize: NordTokens.typeBody
                        Layout.fillWidth: true
                      }
                      NordBadge { text: modelData.spec; tone: "accent" }
                    }
                  }
                }
              }
            }

            // TAB 1 — Appearance & Accessibility
            ColumnLayout {
              visible: app.activeTab === 1
              Layout.fillWidth: true
              spacing: NordTokens.spaceLG

              Text {
                textFormat: Text.PlainText
                text: app.t("tabAppearance")
                color: NordTokens.textPrimary
                font.family: NordTokens.fontUi
                font.pixelSize: NordTokens.typeDisplay
                font.bold: true
              }

              NordSectionCard {
                title: app.t("themeTitle")
                subtitle: app.t("themeSub")
                NordSegmentedControl {
                  currentValue: NordTokens.themeName
                  options: [
                    { value: "pistachio", label: "Pistachio (Aurora 2.0)" },
                    { value: "sage", label: "Sage (Aurora 3.0)" },
                    { value: "aurora-classic", label: "Aurora Classic (Navy)" }
                  ]
                  onSelected: function(val) {
                    NordTokens.themeName = val
                    app.savePref("theme", val)
                    var omarchyTheme = val === "pistachio" ? "nord-pistachio"
                                     : val === "sage" ? "nord-sage"
                                     : "aurora-classic"
                    app.runCmd(["omarchy", "theme", "set", omarchyTheme])
                  }
                }
              }

              NordSectionCard {
                title: app.t("langTitle")
                NordSegmentedControl {
                  currentValue: NordTokens.lang
                  options: [
                    { value: "fr", label: "Français (Québec)" },
                    { value: "en", label: "English" }
                  ]
                  onSelected: function(val) {
                    NordTokens.lang = val
                    app.savePref("lang", val)
                  }
                }
              }

              NordSectionCard {
                title: app.t("accessTitle")

                NordSegmentedControl {
                  currentValue: String(NordTokens.fontScale)
                  options: [
                    { value: "0.9", label: "90%" },
                    { value: "1", label: "100%" },
                    { value: "1.15", label: "115%" },
                    { value: "1.3", label: "130%" }
                  ]
                  onSelected: function(val) {
                    NordTokens.fontScale = Number(val)
                    app.savePref("font_scale", Number(val))
                  }
                }

                NordToggleRow {
                  title: app.t("reducedMotion")
                  description: app.t("reducedMotionDesc")
                  checked: NordTokens.reducedMotion
                  onToggled: function(nv) {
                    NordTokens.reducedMotion = nv
                    app.savePref("reduced_motion", nv)
                    app.runCmd(["/usr/local/bin/nord-adaptive-profile", "apply"])
                  }
                }

                NordToggleRow {
                  title: app.t("highContrast")
                  description: app.t("highContrastDesc")
                  checked: NordTokens.highContrast
                  onToggled: function(nv) {
                    NordTokens.highContrast = nv
                    app.savePref("high_contrast", nv)
                  }
                }

                NordToggleRow {
                  title: app.t("controllerNav")
                  description: app.t("controllerNavDesc")
                  checked: app.controllerNav
                  onToggled: function(nv) {
                    app.controllerNav = nv
                    app.savePref("controller_nav", nv)
                  }
                }
              }
            }

            // TAB 2 — Power & Audio
            ColumnLayout {
              visible: app.activeTab === 2
              Layout.fillWidth: true
              spacing: NordTokens.spaceLG

              Text {
                textFormat: Text.PlainText
                text: app.t("tabPower")
                color: NordTokens.textPrimary
                font.family: NordTokens.fontUi
                font.pixelSize: NordTokens.typeDisplay
                font.bold: true
              }

              NordSectionCard {
                title: app.t("brightness") + " & " + app.t("volume")
                NordSlider {
                  title: app.t("brightness")
                  value: app.brightnessVal
                  available: app.brightnessAvail
                  minValue: 5
                  maxValue: 100
                  step: 5
                  onValueCommitted: function(v) {
                    app.runCmd(["brightnessctl", "set", v + "%"])
                  }
                }
                NordSlider {
                  title: app.mutedState ? (app.t("volume") + " (Muted)") : app.t("volume")
                  value: app.volumeVal
                  available: app.volumeAvail
                  minValue: 0
                  maxValue: 100
                  step: 5
                  onValueCommitted: function(v) {
                    app.runCmd(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", (v / 100.0).toFixed(2)])
                  }
                }
              }

              NordSectionCard {
                title: app.t("powerProfile")
                subtitle: app.t("battery") + ": " + (app.batteryPct >= 0 ? (app.batteryPct + "% (" + app.batteryStatus + ")" + (app.powerWatts ? " · " + app.powerWatts + " W" : "")) : "N/A") + "  |  " + app.t("wifi") + ": " + app.wifiName
                NordSegmentedControl {
                  currentValue: app.powerProfile
                  options: [
                    { value: "power-saver", label: "Eco" },
                    { value: "balanced", label: "Balanced" },
                    { value: "performance", label: "Performance" }
                  ]
                  onSelected: function(val) {
                    app.powerProfile = val
                    app.runCmd(["powerprofilesctl", "set", val])
                  }
                }
              }
            }

            // TAB 3 — NØRD Ecosystem Apps
            ColumnLayout {
              visible: app.activeTab === 3
              Layout.fillWidth: true
              spacing: NordTokens.spaceLG

              Text {
                textFormat: Text.PlainText
                text: app.t("ecoTitle")
                color: NordTokens.textPrimary
                font.family: NordTokens.fontUi
                font.pixelSize: NordTokens.typeDisplay
                font.bold: true
              }

              NordSectionCard {
                title: app.t("ecoTitle")
                subtitle: app.t("ecoSub")

                Repeater {
                  model: [
                    { name: "NØRD Update", desc: "Mises à jour OS, canaux, snapshots Btrfs & rollback", cmd: "/usr/local/bin/nord-update-gui" },
                    { name: "NØRD Performance", desc: "TDP, profils par jeu, zram, ventilateur & télémétrie réelle", cmd: "/usr/local/bin/nord-performance" },
                    { name: "NØRD Connect", desc: "Wi-Fi, Bluetooth, manettes, dock & écrans externes", cmd: "/usr/local/bin/nord-connect" },
                    { name: "NØRD Storage", desc: "NVMe, microSD, bibliothèques Steam/Heroic & caches shaders", cmd: "/usr/local/bin/nord-storage" },
                    { name: "NØRD Store", desc: "Découverte & installation Flatpak / pacman natif", cmd: "/usr/local/bin/nord-store" },
                    { name: "NØRD Diagnostics", desc: "État matériel, Secure Boot, logs systemd & rapport de bug", cmd: "/usr/local/bin/nord-diagnostics" },
                    { name: "NØRD Welcome", desc: "Assistant de configuration initiale Aurora 2.0", cmd: "/usr/local/bin/nord-welcome" }
                  ]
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
                        spacing: 2
                        Text {
                          textFormat: Text.PlainText
                          text: modelData.name
                          color: NordTokens.textPrimary
                          font.family: NordTokens.fontUi
                          font.pixelSize: NordTokens.typeBody
                          font.weight: Font.DemiBold
                        }
                        Text {
                          textFormat: Text.PlainText
                          text: modelData.desc
                          color: NordTokens.textSecondary
                          font.family: NordTokens.fontUi
                          font.pixelSize: NordTokens.typeCaption
                          elide: Text.ElideRight
                          Layout.fillWidth: true
                        }
                      }
                      NordButton {
                        label: app.t("openBtn")
                        onTriggered: app.runCmd([modelData.cmd])
                      }
                    }
                  }
                }
              }
            }

            // TAB 4 — System & Security
            ColumnLayout {
              visible: app.activeTab === 4
              Layout.fillWidth: true
              spacing: NordTokens.spaceLG

              Text {
                textFormat: Text.PlainText
                text: app.t("sysTitle")
                color: NordTokens.textPrimary
                font.family: NordTokens.fontUi
                font.pixelSize: NordTokens.typeDisplay
                font.bold: true
              }

              NordSectionCard {
                title: app.t("sysTitle")
                Repeater {
                  model: [
                    { k: app.t("osVer"), v: app.osVersion + " (" + app.osChannel + ")", tone: "accent" },
                    { k: app.t("kernel"), v: app.kernelVer, tone: "neutral" },
                    { k: app.t("bios"), v: app.biosVer, tone: "neutral" },
                    { k: app.t("secureBoot"), v: app.sbState, tone: app.sbState === "Enabled" ? "success" : "warning" }
                  ]
                  Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 52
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
                        text: modelData.k
                        color: NordTokens.textSecondary
                        font.family: NordTokens.fontUi
                        font.pixelSize: NordTokens.typeBody
                        Layout.fillWidth: true
                      }
                      NordBadge { text: modelData.v; tone: modelData.tone }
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
