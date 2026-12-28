import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Nord.Tokens
import Nord.Components

// NØRD Welcome — Native First-Run Setup Wizard (Aurora 2.0)
ShellRoot {
  id: app
  property int step: 0
  property string desktopProfile: "auto"

  function runCmd(args) { proc.command = args; proc.running = true }
  Process { id: proc }

  FloatingWindow {
    title: "NØRD Welcome"
    implicitWidth: 860
    implicitHeight: 580
    color: NordTokens.bgCanvas

    Shortcut { sequence: "Escape"; onActivated: Qt.quit() }

    ColumnLayout {
      anchors.fill: parent
      spacing: 0

      ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.margins: NordTokens.spaceXL
        spacing: NordTokens.spaceLG

        RowLayout {
          Layout.fillWidth: true
          Text {
            textFormat: Text.PlainText
            text: NordTokens.lang === "fr" ? "Bienvenue sur NØRD DECK OS" : "Welcome to NØRD DECK OS"
            color: NordTokens.textPrimary
            font.family: NordTokens.fontUi
            font.pixelSize: NordTokens.typeDisplay
            font.bold: true
            Layout.fillWidth: true
          }
          NordBadge { text: "Aurora 2.0 · Step " + (app.step + 1) + "/3"; tone: "accent" }
        }

        // Step 0: Language & Theme
        NordSectionCard {
          visible: app.step === 0
          title: NordTokens.lang === "fr" ? "Langue & Identité visuelle" : "Language & Visual Theme"
          subtitle: NordTokens.lang === "fr" ? "Choisis ta langue et ton thème Aurora 2.0." : "Choose your language and Aurora 2.0 palette."

          NordSegmentedControl {
            currentValue: NordTokens.lang
            options: [
              { value: "fr", label: "Français (Québec)" },
              { value: "en", label: "English" }
            ]
            onSelected: function(v) {
              NordTokens.lang = v
              app.runCmd(["/usr/local/bin/nord-prefs", "set", "lang", v])
            }
          }

          NordSegmentedControl {
            currentValue: NordTokens.themeName
            options: [
              { value: "pistachio", label: "Pistachio (Signature)" },
              { value: "sage", label: "Sage (Aurora 3.0)" },
              { value: "aurora-classic", label: "Aurora Classic (Navy)" }
            ]
            onSelected: function(v) {
              NordTokens.themeName = v
              app.runCmd(["/usr/local/bin/nord-prefs", "set", "theme", v])
            }
          }
        }

        // Step 1: Display Mode & Accessibility
        NordSectionCard {
          visible: app.step === 1
          title: NordTokens.lang === "fr" ? "Mode d'affichage & Accessibilité" : "Display Mode & Accessibility"
          NordSegmentedControl {
            currentValue: app.desktopProfile
            options: [
              { value: "auto", label: "Auto" },
              { value: "handheld", label: "Handheld" },
              { value: "workstation", label: "Workstation" },
              { value: "tv", label: "TV" }
            ]
            onSelected: function(v) {
              app.desktopProfile = v
              app.runCmd(["/usr/local/bin/nord-adaptive-profile", "set", v])
            }
          }
          NordToggleRow {
            title: NordTokens.lang === "fr" ? "Réduire les animations" : "Reduced Motion"
            description: NordTokens.lang === "fr" ? "Animations désactivées globalement (économie d'énergie et confort)." : "Disables animations globally."
            checked: NordTokens.reducedMotion
            onToggled: function(nv) {
              NordTokens.reducedMotion = nv
              app.runCmd(["/usr/local/bin/nord-prefs", "set", "reduced_motion", nv ? "true" : "false"])
            }
          }
        }

        // Step 2: Ready
        NordSectionCard {
          visible: app.step === 2
          title: NordTokens.lang === "fr" ? "Ton Steam Deck est prêt" : "Your Steam Deck is ready"
          subtitle: NordTokens.lang === "fr"
            ? "Tu peux ouvrir NØRD Update, NØRD Store, ou retourner en Gaming Mode à tout moment."
            : "Open NØRD Update, NØRD Store, or switch to Gaming Mode anytime."
          RowLayout {
            Layout.fillWidth: true
            spacing: NordTokens.spaceSM
            NordButton { Layout.fillWidth: true; label: "NØRD Update"; onTriggered: app.runCmd(["/usr/local/bin/nord-update-gui"]) }
            NordButton { Layout.fillWidth: true; label: "NØRD Store"; onTriggered: app.runCmd(["/usr/local/bin/nord-store"]) }
            NordButton { Layout.fillWidth: true; variant: "primary"; label: "Gaming Mode"; onTriggered: app.runCmd(["nord-session-select", "gaming"]) }
          }
        }

        Item { Layout.fillHeight: true }

        RowLayout {
          Layout.fillWidth: true
          NordButton {
            visible: app.step > 0
            label: NordTokens.lang === "fr" ? "Précédent" : "Back"
            onTriggered: app.step -= 1
          }
          Item { Layout.fillWidth: true }
          NordButton {
            variant: "primary"
            label: app.step < 2 ? (NordTokens.lang === "fr" ? "Suivant" : "Next") : (NordTokens.lang === "fr" ? "Terminer" : "Finish")
            onTriggered: {
              if (app.step < 2) {
                app.step += 1
              } else {
                app.runCmd(["/usr/local/bin/nord-prefs", "set", "welcome_completed", "true"])
                Qt.quit()
              }
            }
          }
        }
      }
      NordControllerBar {}
    }
  }
}
