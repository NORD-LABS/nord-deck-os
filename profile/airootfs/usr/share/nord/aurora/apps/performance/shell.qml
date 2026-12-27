import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../tokens"
import "../../components"

// NØRD Performance — Real TDP, Power Profiles, Zram, Shader Cache & Telemetry (Aurora 2.0)
ShellRoot {
  id: app
  property real memUsed: 0
  property real memTotal: 0
  property real swapTotal: 0
  property bool zramActive: false
  property string powerProfile: "balanced"
  property string bootSummary: "--"
  property string gpuBusy: "N/A"
  property string powerWatts: "N/A"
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
          app.powerProfile = d.power_profile || "balanced"
          app.bootSummary = d.boot_summary || "--"
          app.gpuBusy = (d.gpu_busy_pct !== null && d.gpu_busy_pct !== undefined) ? (d.gpu_busy_pct + "%") : "N/A"
          app.powerWatts = (d.power_watts !== null && d.power_watts !== undefined) ? (d.power_watts + " W") : "N/A"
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
              NordBadge { text: "GPU " + app.gpuBusy; tone: "neutral" }
              NordBadge { text: "Conso " + app.powerWatts; tone: "neutral" }
            }
          }

          NordSectionCard {
            title: "Profil énergétique système"
            NordSegmentedControl {
              currentValue: app.powerProfile
              options: [
                { value: "power-saver", label: "Économie (Eco)" },
                { value: "balanced", label: "Équilibré (Balanced)" },
                { value: "performance", label: "Performance" }
              ]
              onSelected: function(v) {
                app.powerProfile = v
                app.runCmd(["powerprofilesctl", "set", v])
              }
            }
          }

          NordSectionCard {
            title: "Limite TDP APU (Steam Deck 3–15 W)"
            subtitle: "Appliqué via ryzenadj (nécessite authentification root)."
            NordSlider {
              title: "Plafond TDP"
              value: app.tdpWatts
              minValue: 3
              maxValue: 15
              step: 1
              suffix: " W"
              onValueCommitted: function(w) {
                app.tdpWatts = w
                var mw = String(w * 1000)
                app.runCmd(["pkexec", "ryzenadj", "--stapm-limit=" + mw, "--fast-limit=" + mw, "--slow-limit=" + mw])
              }
            }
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
