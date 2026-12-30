import QtQuick
import QtQuick.Window
Window {
 id: win
 width: 1024; height: 650; minimumWidth: 820; minimumHeight: 580
 visible: true; color: "#0c151c"; title: "NØRD Recovery"
 property bool busy: false
 property bool dryMode: false
 property int pct: 0
 property string note: "Choisis les éléments à restaurer. Ferme Steam avant de lancer."
 property string history: ""
 property var ids: ["longshot","decky","unifideck","steam","emu","rayman"]
 property var labels: ["Longshot et progression","Decky Loader et plugins","UnifiDeck","Steam et raccourcis","Émulateurs et réglages","Rayman Legends · guide"]
 property color sage: "#b1e5c6"
 function launch(apply) {
  let keys=[]
  for(let i=0;i<rows.count;i++) if(rows.itemAt(i).chosen) keys.push(ids[i])
  if(!keys.length || busy) return
  busy=true; dryMode=!apply; pct=0; history=""; runner.start(keys,apply)
 }
 Connections {
  target: runner
  function onUpdate(n,msg) { pct=n; note=msg; history=(history+msg+"\n").slice(-12000) }
  function onDone(code) { busy=false; if(code) note="Opération interrompue · voir le journal"; if(smoke) Qt.exit(code) }
 }
 Timer { running: smoke; interval: 350; onTriggered: win.launch(false) }
 Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop {position:0;color:"#172e32"} GradientStop {position:1;color:"#081118"} } }
 Text { x:36;y:24;text:"NØRD   /   PHOENIX                       SAGE     01"; color:win.sage;font.letterSpacing:2;font.pixelSize:12 }
 Text { x:34;y:52;text:"Restaurer mon Deck";color:"white";font.pixelSize:33;font.weight:600 }
 Text { anchors.right:parent.right;anchors.rightMargin:36;y:65;text:win.busy?(win.dryMode?"SIMULATION EN COURS":"RESTAURATION EN COURS"):"PRÊT  ·  OTA NEUTRALISÉ AU LANCEMENT";color:win.sage;font.pixelSize:13 }
 Column {
  x:36;y:116;spacing:7;width:parent.width*0.43
  Repeater { id:rows; model:6
   Rectangle {
    required property int index
    property bool chosen: index<4 || smoke
    width:parent.width;height:50;radius:10;color:chosen?"#27433f":"#18262d"
    Text { x:17;anchors.verticalCenter:parent.verticalCenter;text:win.labels[index];font.pixelSize:16;color:"white" }
    Rectangle { width:22;height:22;radius:7;anchors.right:parent.right;anchors.rightMargin:15;anchors.verticalCenter:parent.verticalCenter;color:parent.chosen?win.sage:"transparent";border.color:win.sage
     Text {anchors.centerIn:parent;text:parent.parent.chosen?"✓":"";color:"#10271f"} }
    MouseArea { anchors.fill:parent;enabled:!win.busy;onClicked: parent.chosen=!parent.chosen }
   }
  }
 }
 Rectangle {
  x:win.width*0.49;y:116;width:win.width-x-36;height:335;radius:12;color:"#0c1a21"
  Text {x:16;y:15;text:"JOURNAL    /    "+win.pct+" %";color:win.sage;font.letterSpacing:1}
  Flickable { id:scroll;x:16;y:46;width:parent.width-32;height:238;clip:true;contentHeight:lines.height;onContentHeightChanged:contentY=Math.max(0,contentHeight-height)
   Text {id:lines;width:scroll.width;text:win.history || "SHA-256 avant copie\nConflits préservés\nReprise par comparaison des fichiers\n\nRayman nécessite une connexion Ubisoft séparée. Aucun jeu ne sera lancé.";textFormat:Text.PlainText;wrapMode:Text.WrapAnywhere;color:"#c4d8db";font.pixelSize:14} }
  Text { x:16;y:300;text:logName;color:"#9bb1b3";font.pixelSize:12 }
 }
 Rectangle {x:36;y:476;width:parent.width-72;height:5;color:"#2c4046";radius:3
  Rectangle {width:parent.width*win.pct/100;height:5;color:win.sage;radius:3} }
 Text {x:36;y:500;width:parent.width-480;wrapMode:Text.WrapAnywhere;text:win.note;textFormat:Text.PlainText;color:"white";font.pixelSize:15;maximumLineCount:3}
 Rectangle {anchors.right:parent.right;anchors.rightMargin:274;y:497;width:166;height:54;radius:12;color:win.busy?"#1d2e32":"#182c30";border.color:win.sage
  Text {anchors.centerIn:parent;text:"Simuler";font.pixelSize:15;font.bold:true;color:win.sage}
  MouseArea {anchors.fill:parent;enabled:!win.busy;onClicked:win.launch(false)} }
 Rectangle {anchors.right:parent.right;anchors.rightMargin:36;y:497;width:224;height:54;radius:12;color:win.busy?"#638377":win.sage
  Text {anchors.centerIn:parent;text:win.busy?(win.dryMode?"Simulation…":"Restauration…"):"Restaurer";font.pixelSize:16;font.bold:true;color:"#10231f"}
  MouseArea {anchors.fill:parent;enabled:!win.busy;onClicked:win.launch(true)} }
}
