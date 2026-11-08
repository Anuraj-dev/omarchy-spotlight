import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Spotlight-style single search bar. One input, one ranked result list:
// easter egg > calculator > prefixed web search > omarchy tools > apps > files > Google > YouTube.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property string query: ""
  property int selectedIndex: 0
  property var rows: []

  // async result slots
  property string calcText: ""
  property var fileRows: []
  property real spin: 0

  readonly property color background: Commons.Color.menu.background
  readonly property color foreground: Commons.Color.menu.text
  readonly property color border: Commons.Color.menu.border
  readonly property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  readonly property color selectedBackground: Commons.Color.menu.selectedBackground
  readonly property color selectedText: Commons.Color.menu.selectedText
  readonly property int cornerRadius: Style.cornerRadius
  readonly property string fontFamily: Style.font.menuFamily

  readonly property int barWidth: Math.min(Style.space(680), panel.width - Style.gapsOut * 2)
  readonly property int inputHeight: Style.space(58)
  readonly property int rowHeight: Style.space(50)
  readonly property int maxRows: 8

  // ---- open / close -------------------------------------------------------
  function open(payloadJson) {
    console.log("spotlight open")
    root.opened = true
    input.text = ""
    root.setQuery("")
    Qt.callLater(function() { input.forceActiveFocus() })
  }
  function close() { root.opened = false }
  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "raja.spotlight")
  }
  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  // ---- query -> rows ------------------------------------------------------
  function setQuery(q) {
    root.query = q
    root.selectedIndex = 0
    root.calcText = ""
    root.fileRows = []
    debounce.restart()
    root.rebuild()
  }

  function appEntries() {
    var values = DesktopEntries.applications.values || []
    var out = []
    for (var i = 0; i < values.length; i++) {
      var e = values[i]
      if (e.noDisplay) continue
      out.push({ name: e.name, genericName: e.genericName, keywords: e.keywords, id: e.id, icon: e.icon, entry: e })
    }
    return out
  }

  function rebuild() {
    var q = root.query.trim()
    var out = []
    if (q.length === 0) { root.rows = []; return }

    var egg = Model.easterEgg(q)
    if (egg) out.push({ glyph: "󰮯", title: egg.title, subtitle: egg.subtitle, action: { type: "egg", egg: egg.egg, q: q } })

    if (root.calcText) out.push({ glyph: "󰃬", title: root.calcText, subtitle: "Copy result", action: { type: "copy", text: root.calcText } })

    var pre = Model.parsePrefix(q)
    if (pre) {
      var s = Model.SEARCHES[pre.key]
      out.push({ logo: s.logo || "", glyph: s.glyph || "", title: "Search " + s.name + " for \"" + pre.text + "\"", subtitle: Model.searchUrl(pre.key, pre.text), action: { type: "url", url: Model.searchUrl(pre.key, pre.text) } })
    }

    var low = q.toLowerCase()
    if (low.indexOf("clip") === 0) out.push({ glyph: "󰅍", title: "Clipboard history", subtitle: "Omarchy", action: { type: "summon", id: "omarchy.clipboard" } })
    if (low.indexOf("emoji") === 0 || low === ":") out.push({ glyph: "󰞅", title: "Emoji picker", subtitle: "Omarchy", action: { type: "summon", id: "omarchy.emojis" } })
    if (low === "menu" || low === "omarchy") out.push({ glyph: "󱓞", title: "Omarchy menu", subtitle: "Omarchy", action: { type: "menu" } })

    var apps = Model.rankApps(root.appEntries(), q, 5)
    for (var i = 0; i < apps.length; i++) {
      out.push({ icon: apps[i].icon, title: apps[i].name, subtitle: apps[i].genericName || "Application", action: { type: "app", entry: apps[i].entry } })
    }

    for (var f = 0; f < root.fileRows.length; f++) out.push(root.fileRows[f])

    out.push({ logo: "google", title: "Search Google for \"" + (pre ? pre.text : q) + "\"", subtitle: "", action: { type: "url", url: Model.searchUrl("g", pre ? pre.text : q) } })
    out.push({ logo: "youtube", title: "Search YouTube for \"" + (pre ? pre.text : q) + "\"", subtitle: "", action: { type: "url", url: Model.searchUrl("yt", pre ? pre.text : q) } })

    root.rows = out
    if (root.selectedIndex >= out.length) root.selectedIndex = Math.max(0, out.length - 1)
  }

  Timer {
    id: debounce
    interval: 140
    onTriggered: {
      var q = root.query.trim()
      if (Model.looksLikeMath(q)) {
        calc.pendingQuery = q
        calc.command = ["qalc", "-t", q]
        calc.running = false
        calc.running = true
      }
      var fq = Model.parseFileQuery(q)
      if (fq) {
        files.pendingQuery = q
        files.command = ["fd", "-i", "--max-results", "8", "--max-depth", "6", "--exclude", "node_modules", "--exclude", ".cache", "--exclude", ".git", fq, Quickshell.env("HOME")]
        files.running = false
        files.running = true
      }
    }
  }

  Process {
    id: calc
    property string pendingQuery: ""
    stdout: StdioCollector {
      onStreamFinished: {
        if (calc.pendingQuery !== root.query.trim()) return
        root.calcText = Model.cleanCalc(calc.pendingQuery, text)
        root.rebuild()
      }
    }
  }

  Process {
    id: files
    property string pendingQuery: ""
    stdout: StdioCollector {
      onStreamFinished: {
        if (files.pendingQuery !== root.query.trim()) return
        var lines = text.split("\n").filter(function(l) { return l.length > 0 })
        var home = Quickshell.env("HOME")
        root.fileRows = lines.map(function(p) {
          var name = p.split("/").pop() || p
          return { glyph: "󰈔", title: name, subtitle: p.replace(home, "~"), action: { type: "open", path: p } }
        })
        root.rebuild()
      }
    }
  }

  // ---- actions ------------------------------------------------------------
  function activate(index) {
    if (index < 0 || index >= root.rows.length) return
    var a = root.rows[index].action
    switch (a.type) {
      case "app":
        root.dismiss()
        a.entry.execute()
        break
      case "url":
        root.dismiss()
        Quickshell.execDetached(["omarchy-launch-browser", a.url])
        break
      case "open":
        root.dismiss()
        Quickshell.execDetached(["xdg-open", a.path])
        break
      case "copy":
        Quickshell.execDetached(["wl-copy", a.text])
        root.dismiss()
        break
      case "summon":
        root.dismiss()
        Quickshell.execDetached(["omarchy-shell", "shell", "summon", a.id, "{}"])
        break
      case "menu":
        root.dismiss()
        Quickshell.execDetached(["omarchy-menu", "toggle", "root"])
        break
      case "egg":
        root.runEgg(a)
        break
    }
  }

  function runEgg(a) {
    if (a.egg === "reroll") root.rebuild()
    else if (a.egg === "roll") rollAnim.restart()
    else if (a.egg === "matrix") {
      root.dismiss()
      Quickshell.execDetached(["omarchy-launch-browser", "https://www.youtube.com/watch?v=9ZBQL6FSM3k"])
    }
  }

  NumberAnimation { id: rollAnim; target: root; property: "spin"; from: 0; to: 360; duration: 900; easing.type: Easing.InOutCubic }

  function move(delta) {
    if (root.rows.length === 0) return
    root.selectedIndex = (root.selectedIndex + delta + root.rows.length) % root.rows.length
    list.positionViewAtIndex(root.selectedIndex, ListView.Contain)
  }

  // ---- view ---------------------------------------------------------------
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "raja-spotlight"

    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    BorderSurface {
      id: card
      width: root.barWidth
      height: root.inputHeight + (root.rows.length > 0 ? Math.min(root.rows.length, root.maxRows) * root.rowHeight + Style.space(10) : 0)
      x: (panel.width - width) / 2
      y: panel.height * 0.2
      radius: root.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      padding: Style.space(6)
      rotation: root.spin
      transformOrigin: Item.Center

      Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keys
        anchors.fill: parent
        Keys.onPressed: function(event) {
          var ctrl = event.modifiers & Qt.ControlModifier
          if (event.key === Qt.Key_Escape) {
            if (input.text) input.text = ""
            else root.dismiss()
            event.accepted = true
          } else if (event.key === Qt.Key_Down || (ctrl && event.key === Qt.Key_N) || (ctrl && event.key === Qt.Key_J)) {
            root.move(1); event.accepted = true
          } else if (event.key === Qt.Key_Up || (ctrl && event.key === Qt.Key_P) || (ctrl && event.key === Qt.Key_K)) {
            root.move(-1); event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.activate(root.selectedIndex); event.accepted = true
          }
        }
      }

      Item {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset

        Item {
          id: inputRow
          width: parent.width
          height: root.inputHeight - Style.space(12)

          Text {
            id: lens
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            text: "󰍉"
            color: root.foreground
            opacity: 0.7
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
          }

          FilterInput {
            id: input
            anchors.left: lens.right
            anchors.leftMargin: Style.space(12)
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            keyHandler: keys
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.display
            onTextChanged: root.setQuery(text)

            Text {
              visible: !input.text
              anchors.verticalCenter: parent.verticalCenter
              text: "Search apps, math, files, the web…"
              color: root.foreground
              opacity: 0.45
              font: input.font
            }
          }
        }

        ListView {
          id: list
          anchors.top: inputRow.bottom
          anchors.topMargin: Style.space(4)
          width: parent.width
          height: Math.min(root.rows.length, root.maxRows) * root.rowHeight
          model: root.rows
          clip: true
          interactive: root.rows.length > root.maxRows
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            required property int index
            required property var modelData
            readonly property bool current: index === root.selectedIndex

            width: list.width
            height: root.rowHeight
            radius: root.cornerRadius
            color: current ? root.selectedBackground : "transparent"

            Item {
              id: iconBox
              anchors.left: parent.left
              anchors.leftMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter
              width: Style.space(28)
              height: width

              Image {
                anchors.fill: parent
                visible: !!modelData.logo
                source: modelData.logo ? Qt.resolvedUrl("assets/" + modelData.logo + ".svg") : ""
                sourceSize: Qt.size(width * 2, height * 2)
                fillMode: Image.PreserveAspectFit
              }
              Image {
                anchors.fill: parent
                visible: !!modelData.icon
                source: modelData.icon ? Quickshell.iconPath(modelData.icon, true) : ""
                sourceSize: Qt.size(width * 2, height * 2)
                fillMode: Image.PreserveAspectFit
              }
              Text {
                anchors.centerIn: parent
                visible: !modelData.logo && !modelData.icon
                text: modelData.glyph || ""
                color: current ? root.selectedText : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }

            Column {
              anchors.left: iconBox.right
              anchors.leftMargin: Style.space(12)
              anchors.right: parent.right
              anchors.rightMargin: Style.space(10)
              anchors.verticalCenter: parent.verticalCenter

              Text {
                width: parent.width
                text: modelData.title
                textFormat: Text.PlainText
                color: current ? root.selectedText : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.heading
                elide: Text.ElideRight
              }
              Text {
                width: parent.width
                visible: !!modelData.subtitle
                text: modelData.subtitle || ""
                textFormat: Text.PlainText
                color: current ? root.selectedText : root.foreground
                opacity: 0.55
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption !== undefined ? Style.font.caption : Style.font.heading - 3
                elide: Text.ElideRight
              }
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: root.selectedIndex = index
              onClicked: root.activate(index)
            }
          }
        }
      }
    }
  }
}
