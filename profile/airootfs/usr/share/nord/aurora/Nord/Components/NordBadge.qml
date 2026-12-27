import QtQuick
import Nord.Tokens

Rectangle {
  id: badge
  property string text: ""
  property string tone: "neutral" // "neutral" | "accent" | "success" | "warning" | "danger"

  implicitWidth: txt.implicitWidth + 18
  implicitHeight: 28
  radius: NordTokens.radiusSM
  color: tone === "success" ? NordTokens.successSoft
       : tone === "warning" ? NordTokens.warningSoft
       : tone === "danger" ? NordTokens.dangerSurface
       : tone === "accent" ? NordTokens.accentSoft
       : NordTokens.bgSurface
  border.width: 1
  border.color: tone === "success" ? NordTokens.success
              : tone === "warning" ? NordTokens.warning
              : tone === "danger" ? NordTokens.dangerBorder
              : tone === "accent" ? NordTokens.accent
              : NordTokens.borderSubtle

  Text {
    id: txt
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: badge.text
    color: badge.tone === "success" ? NordTokens.success
         : badge.tone === "warning" ? NordTokens.warning
         : badge.tone === "danger" ? NordTokens.danger
         : badge.tone === "accent" ? NordTokens.accent
         : NordTokens.textSecondary
    font.family: NordTokens.fontMono
    font.pixelSize: NordTokens.typeCaption
    font.weight: Font.Medium
  }
}
