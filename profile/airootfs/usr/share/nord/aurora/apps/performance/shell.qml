import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Nord.Tokens
import Nord.Components

// NØRD Performance — Real TDP, Power Profiles, Zram, Shader Cache & Telemetry (Aurora 2.0)
ShellRoot {
  id: app
  property real memUsed: 0
  property real memTotal: 0
  property real swapTotal: 0
  property bool zramActive: false
  property string powerProfile: "balanced"
  property string bootSummary: "--"
  property string gpuBusy: "Indisponible"
  property string powerWatts: "Indisponible"
  property string cpuBusy: "Indisponible"
  property string fanRpm: "Indisponible"
  property string diskFree: "Indisponible"
  property string tempsText: "Indisponible"
  property int tdpWatts: 15
  property string kernelVer: "--"

  function refresh() { if (!benchProc.running) benchProc.running = true }
  function runCmd(args) { actProc.command = args; actProc.running = true }

  Process {
    id: benchProc
    command: ["/usr/local/bin/nord-velocity", "benchmark", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(this.text)
          app.memUsed = d.memory ? d.memory.used_mib : 0
          app.memTotal = d.memory ? d.memory.total_mib : 0
          app.swapTotal = d.memory ? d.memory.swap_total_mib : 0
          app.zramActive = Boolean(d.zram_active)
          app.powerProfile = (d.velocity_profile && d.velocity_profile.profile) || "balanced"
          app.bootSummary = d.boot_summary || "--"
          app.gpuBusy = (d.gpu_busy_pct !== null && d.gpu_busy_pct !== undefined) ? (d.gpu_busy_pct + "%") : "Indisponible"
          app.powerWatts = (d.power_watts !== null && d.power_watts !== undefined) ? (d.power_watts + " W") : "Indisponible"
          var t = d.telemetry || {}
          app.cpuBusy = (t.cpu_busy_pct !== null && t.cpu_busy_pct !== undefined) ? (t.cpu_busy_pct + "%") : "Indisponible"
          app.fanRpm = (t.fan_rpm !== null && t.fan_rpm !== undefined) ? (t.fan_rpm + " RPM") : "Indisponible"
          app.diskFree = (t.disk_root_free_gib !== null && t.disk_root_free_gib !== undefined) ? (t.disk_root_free_gib + " GiB libres") : "Indisponible"
          if (t.temps_c && Object.keys(t.temps_c).length > 0) {
            var parts = []
            for (var k in t.temps_c) parts.push(k + " " + t.temps_c[k] + " °C")
            app.tempsText = parts.join("  ·  ")
          } else {
            app.tempsText = "Indisponible"
          }
          app.kernelVer = d.kernel || "--"
        } catch (e) {}
      }
    }
  }
  Process { id: actProc; onExited: app.refresh() }
  Timer { interval: 3000; running: true; repeat: true; onTriggered: app.refresh() }
  Component.onCompleted: refresh()

  FloatingWindow {
    title: "NØRD Performance"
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
              text: "NØRD Performance"
              color: NordTokens.textPrimary
              font.family: NordTokens.fontUi
              font.pixelSize: NordTokens.typeDisplay
              font.bold: true
              Layout.fillWidth: true
            }
            NordBadge { text: app.zramActive ? ("Zram " + Math.round(app.swapTotal) + " MiB") : "Zram Off"; tone: app.zramActive ? "success" : "warning" }
          }

          NordSectionCard {
            title: "Télémétrie matérielle en temps réel"
            subtitle: "Kernel : " + app.kernelVer + "  ·  " + app.bootSummary
            RowLayout {
              Layout.fillWidth: true
              spacing: NordTokens.spaceSM
              NordBadge { text: "RAM " + Math.round(app.memUsed) + " / " + Math.round(app.memTotal) + " MiB"; tone: "accent" }
              NordBadge { text: "CPU " + app.cpuBusy; tone: "neutral" }
              NordBadge { text: "GPU " + app.gpuBusy; tone: "neutral" }
              NordBadge { text: "Conso " + app.powerWatts; tone: "neutral" }
            }
            RowLayout {
              Layout.fillWidth: true
              spacing: NordTokens.spaceSM
              NordBadge { text: "Temp " + app.tempsText; tone: "neutral" }
              NordBadge { text: "Ventilateur " + app.fanRpm; tone: "neutral" }
              NordBadge { text: "Disque " + app.diskFree; tone: "neutral" }
            }
          }

          NordSectionCard {
            title: "Profil système (Velocity III)"
            subtitle: "Conservateur et réversible — TDP ≤ 15 W, protections thermiques Valve préservées. Le TDP n'est appliqué que sur Steam Deck détecté."
            NordSegmentedControl {
              currentValue: app.powerProfile
              options: [
                { value: "battery-saver", label: "Économie" },
                { value: "balanced", label: "Équilibré" },
                { value: "performance", label: "Performance" },
                { value: "docked", label: "Docké" }
              ]
              onSelected: function(v) {
                app.powerProfile = v
                app.runCmd(["pkexec", "/usr/local/bin/nord-velocity", "profile", v])
              }
            }
          }

          NordSectionCard {
            title: "TDP APU"
            subtitle: "Le réglage TDP manuel est désormais intégré aux profils Velocity III (ci-dessus) — appliqué uniquement sur Steam Deck détecté, plafonné à 15 W, réversible. Les protections thermiques Valve restent actives."
            NordBadge { text: "Géré par profil — 3 à 15 W selon profil"; tone: "neutral" }
          }

          NordSectionCard {
            title: "Cache de shaders Vulkan / Mesa"
            subtitle: "Nettoie uniquement les caches compilés Mesa/RADV (ne touche jamais aux sauvegardes de jeux)."
            NordButton {
              label: "Nettoyer le cache Mesa/RADV"
              onTriggered: app.runCmd(["/usr/local/bin/nord-velocity", "shader-cache", "clean"])
            }
          }
        }
      }
      NordControllerBar {}
    }
  }
}
