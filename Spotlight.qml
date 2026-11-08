import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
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
  readonly property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(1)))
  readonly property color selectedBackground: Commons.Color.menu.selectedBackground
  readonly property color selectedText: Commons.Color.menu.selectedText
  readonly property int cornerRadius: Style.cornerRadius
  readonly property string fontFamily: Style.font.menuFamily

  // Proportions follow Raycast (cmdk's Raycast theme) and Vicinae: a ~640px
  // card, one 16px input line, 40px single-line rows with 13-14px titles and a
  // muted inline subtitle, a right-aligned kind label, and a 36px hint footer.
  readonly property int barWidth: Math.min(Style.space(640), panel.width - Style.gapsOut * 2)
  readonly property int inputHeight: Style.space(52)
  readonly property int rowHeight: Style.space(40)
  readonly property int calcHeight: Style.space(76)
  readonly property int footerHeight: Style.space(36)
  readonly property int listPad: Style.space(6)
  readonly property int edgePad: Style.space(16)         // lens / footer inset from the card edge
  readonly property int rowPad: edgePad - listPad         // so row icons line up under the lens
  readonly property int iconSize: Style.space(22)
  readonly property int textGap: Style.space(12)
  readonly property int rowRadius: cornerRadius > 0 ? Math.max(Style.space(4), cornerRadius - Style.space(4)) : 0
  readonly property int maxRows: 8

  readonly property color hairline: tint(foreground, 0.08)
  readonly property real mutedOpacity: 0.5

  function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function heightOf(row) { return row && row.kind === "calc" ? root.calcHeight : root.rowHeight }
  readonly property int listHeight: {
    var h = 0
    for (var i = 0; i < Math.min(rows.length, maxRows); i++) h += heightOf(rows[i])
    return h
  }
  // The footer names what Enter does for the selected row.
  readonly property string primaryAction: {
    var r = rows[selectedIndex]
    if (!r) return ""
    switch (r.action.type) {
      case "app": return "Open Application"
      case "url": return "Open in Browser"
      case "open": return "Open File"
      case "copy": return "Copy Result"
      case "summon": case "menu": return "Open"
      case "egg": return "Run"
    }
    return "Open"
  }

  // ---- open / close -------------------------------------------------------
  function open(payloadJson) {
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
    if (egg) out.push({ glyph: "󰮯", title: egg.title, subtitle: egg.subtitle, label: "Easter Egg", action: { type: "egg", egg: egg.egg, q: q } })

    if (root.calcText) out.push({ kind: "calc", glyph: "󰃬", title: root.calcText, subtitle: q, label: "Calculator", action: { type: "copy", text: root.calcText } })

    var pre = Model.parsePrefix(q)
    if (pre) {
      var s = Model.SEARCHES[pre.key]
      out.push({ logo: s.logo || "", glyph: s.glyph || "", title: "Search " + s.name + " for \"" + pre.text + "\"", subtitle: "", label: "Web Search", action: { type: "url", url: Model.searchUrl(pre.key, pre.text) } })
    }

    var low = q.toLowerCase()
    if (low.indexOf("clip") === 0) out.push({ glyph: "󰅍", title: "Clipboard history", subtitle: "", label: "Omarchy", action: { type: "summon", id: "omarchy.clipboard" } })
    if (low.indexOf("emoji") === 0 || low === ":") out.push({ glyph: "󰞅", title: "Emoji picker", subtitle: "", label: "Omarchy", action: { type: "summon", id: "omarchy.emojis" } })
    if (low === "menu" || low === "omarchy") out.push({ glyph: "󱓞", title: "Omarchy menu", subtitle: "", label: "Omarchy", action: { type: "menu" } })

    var apps = Model.rankApps(root.appEntries(), q, 5)
    for (var i = 0; i < apps.length; i++) {
      out.push({ icon: apps[i].icon, title: apps[i].name, subtitle: apps[i].genericName || "", label: "Application", action: { type: "app", entry: apps[i].entry } })
    }

    for (var f = 0; f < root.fileRows.length; f++) out.push(root.fileRows[f])

    out.push({ logo: "google", title: "Search Google for \"" + (pre ? pre.text : q) + "\"", subtitle: "", label: "Web Search", action: { type: "url", url: Model.searchUrl("g", pre ? pre.text : q) } })
    out.push({ logo: "youtube", title: "Search YouTube for \"" + (pre ? pre.text : q) + "\"", subtitle: "", label: "Web Search", action: { type: "url", url: Model.searchUrl("yt", pre ? pre.text : q) } })

    hoverGate.reset()   // rows that slide under a resting pointer must not take the selection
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
        calc.command = ["qalc", "-t", Model.calcInput(q)]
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
          var dir = p.charAt(p.length - 1) === "/"   // fd marks directories with a trailing slash
          var name = p.replace(/\/$/, "").split("/").pop() || p
          return { glyph: dir ? "󰉋" : "󰈔", title: name, subtitle: p.replace(home, "~"), label: dir ? "Folder" : "File", action: { type: "open", path: p } }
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

  PointerMoveGate { id: hoverGate; referenceItem: content }

  function move(delta) {
    if (root.rows.length === 0) return
    hoverGate.reset()
    root.selectedIndex = (root.selectedIndex + delta + root.rows.length) % root.rows.length
    list.positionViewAtIndex(root.selectedIndex, ListView.Contain)
  }

  // Footer hint: muted label plus a keycap (quiet fill and hairline, like
  // Vicinae's ShortcutBadge). Inline components cannot see `root`, so the
  // palette is read from the theme directly.
  component Hint: Row {
    id: hint
    property string label: ""
    property string keys: ""
    readonly property color fg: Commons.Color.menu.text
    spacing: Style.space(6)
    Text {
      anchors.verticalCenter: parent.verticalCenter
      text: hint.label
      color: hint.fg
      opacity: 0.55
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.bodySmall
    }
    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: Math.max(height, capText.implicitWidth + Style.space(10))
      height: Style.space(18)
      radius: Style.cornerRadius > 0 ? Style.space(4) : 0
      color: Qt.rgba(hint.fg.r, hint.fg.g, hint.fg.b, 0.07)
      border.width: 1
      border.color: Qt.rgba(hint.fg.r, hint.fg.g, hint.fg.b, 0.12)
      Text {
        id: capText
        anchors.centerIn: parent
        text: hint.keys
        color: hint.fg
        opacity: 0.8
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.bodySmall
      }
    }
  }

  // ---- view ---------------------------------------------------------------
  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "raja-spotlight"

    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    // Settles in from 97% once the surface is revealed (OverlayWindow keeps it
    // transparent until the output scale arrives).
    Connections {
      target: panel
      function onContentRevealedChanged() { if (panel.contentRevealed) openAnim.restart() }
    }
    ParallelAnimation {
      id: openAnim
      NumberAnimation { target: frame; property: "opacity"; from: 0; to: 1; duration: Style.duration(140); easing.type: Easing.OutCubic }
      NumberAnimation { target: frame; property: "scale"; from: 0.97; to: 1; duration: Style.duration(180); easing.type: Easing.OutCubic }
    }

    // Shadow and card turn together for the barrel roll.
    Item {
      id: frame
      width: card.width
      height: card.height
      x: (panel.width - width) / 2
      y: panel.height * 0.2
      rotation: root.spin
      transformOrigin: Item.Center

      RectangularShadow {
        anchors.fill: card
        offset.y: Style.space(16)
        blur: Style.space(48)
        spread: -Style.space(2)
        radius: card.radius
        color: Qt.rgba(0, 0, 0, 0.55)
      }

      BorderSurface {
        id: card
        width: root.barWidth
        height: root.inputHeight + (root.rows.length > 0 ? 1 + root.listHeight + root.listPad * 2 + 1 + root.footerHeight : 0)
          + card.borderTop + card.borderBottom
        radius: root.cornerRadius
        color: root.background
        borderSpec: root.borderSpec
        clip: true

        Behavior on height { NumberAnimation { duration: Style.duration(110); easing.type: Easing.OutCubic } }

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
          id: content
          anchors.fill: parent
          anchors.topMargin: card.contentTopInset
          anchors.rightMargin: card.contentRightInset
          anchors.bottomMargin: card.contentBottomInset
          anchors.leftMargin: card.contentLeftInset

          // -- search line
          Item {
            id: inputRow
            width: parent.width
            height: root.inputHeight

            Text {
              id: lens
              x: root.edgePad
              width: root.iconSize
              anchors.verticalCenter: parent.verticalCenter
              horizontalAlignment: Text.AlignHCenter
              text: "󰍉"
              color: root.foreground
              opacity: 0.5
              font.family: root.fontFamily
              font.pixelSize: Style.font.iconLarge
            }

            FilterInput {
              id: input
              anchors.left: lens.right
              anchors.leftMargin: root.textGap
              anchors.right: parent.right
              anchors.rightMargin: root.edgePad
              anchors.verticalCenter: parent.verticalCenter
              keyHandler: keys
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.heading
              onTextChanged: root.setQuery(text)

              Text {
                visible: !input.text
                anchors.verticalCenter: parent.verticalCenter
                text: "Search apps, math, files, the web…"
                color: root.foreground
                opacity: 0.4
                font: input.font
              }
            }
          }

          Rectangle {
            id: topRule
            anchors.top: inputRow.bottom
            width: parent.width
            height: 1
            color: root.hairline
            visible: root.rows.length > 0
          }

          // -- results
          ListView {
            id: list
            anchors.top: topRule.bottom
            anchors.topMargin: root.listPad
            anchors.left: parent.left
            anchors.leftMargin: root.listPad
            anchors.right: parent.right
            anchors.rightMargin: root.listPad
            height: root.listHeight
            visible: root.rows.length > 0
            model: root.rows
            clip: true
            interactive: root.rows.length > root.maxRows
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
              id: row
              required property int index
              required property var modelData
              readonly property bool current: index === root.selectedIndex
              readonly property bool isCalc: modelData.kind === "calc"

              width: list.width
              height: root.heightOf(modelData)
              radius: root.rowRadius
              color: current ? root.selectedBackground : "transparent"
              Behavior on color { ColorAnimation { duration: Style.duration(80) } }

              // Standard row: icon, title, muted inline subtitle, kind label.
              Item {
                anchors.fill: parent
                visible: !row.isCalc

                Item {
                  id: iconBox
                  x: root.rowPad
                  anchors.verticalCenter: parent.verticalCenter
                  width: root.iconSize
                  height: width

                  Image {
                    anchors.fill: parent
                    visible: !!row.modelData.logo
                    source: row.modelData.logo ? Qt.resolvedUrl("assets/" + row.modelData.logo + ".svg") : ""
                    sourceSize: Qt.size(width * 2, height * 2)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                  }
                  Image {
                    anchors.fill: parent
                    visible: !!row.modelData.icon
                    source: row.modelData.icon ? Quickshell.iconPath(row.modelData.icon, true) : ""
                    sourceSize: Qt.size(width * 2, height * 2)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    mipmap: true
                  }
                  Text {
                    anchors.centerIn: parent
                    visible: !row.modelData.logo && !row.modelData.icon
                    text: row.modelData.glyph || ""
                    color: row.current ? root.selectedText : root.foreground
                    opacity: row.current ? 1 : 0.75
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.iconLarge
                  }
                }

                Text {
                  id: kind
                  anchors.right: parent.right
                  anchors.rightMargin: root.rowPad
                  anchors.verticalCenter: parent.verticalCenter
                  text: row.modelData.label || ""
                  color: root.foreground
                  opacity: row.current ? 0.6 : 0.4
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                }

                Item {
                  id: texts
                  anchors.left: iconBox.right
                  anchors.leftMargin: root.textGap
                  anchors.right: kind.left
                  anchors.rightMargin: root.textGap
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom

                  readonly property bool hasSub: !!row.modelData.subtitle
                  readonly property int gap: Style.space(10)
                  // Give the subtitle up to half the line, the title the rest.
                  readonly property real subRoom: hasSub ? Math.min(sub.implicitWidth + gap, width * 0.5) : 0

                  Text {
                    id: title
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, texts.width - texts.subRoom)
                    text: row.modelData.title
                    textFormat: Text.PlainText
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.subtitle
                    elide: Text.ElideRight
                  }
                  Text {
                    id: sub
                    anchors.baseline: title.baseline
                    x: title.width + texts.gap
                    width: Math.max(0, texts.width - x)
                    visible: texts.hasSub
                    text: row.modelData.subtitle || ""
                    textFormat: Text.PlainText
                    color: root.foreground
                    opacity: root.mutedOpacity
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    elide: Text.ElideMiddle
                  }
                }
              }

              // Calculator card: question on the left, answer on the right.
              Item {
                anchors.fill: parent
                visible: row.isCalc

                Column {
                  anchors.left: parent.left
                  anchors.leftMargin: root.rowPad
                  anchors.right: arrow.left
                  anchors.rightMargin: root.textGap
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(4)
                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: row.modelData.subtitle || ""
                    textFormat: Text.PlainText
                    color: root.foreground
                    opacity: 0.7
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title + Style.space(4)
                    elide: Text.ElideRight
                  }
                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "Expression"
                    color: root.foreground
                    opacity: 0.4
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }

                Text {
                  id: arrow
                  anchors.centerIn: parent
                  text: "→"
                  color: root.foreground
                  opacity: 0.35
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.heading
                }

                Column {
                  anchors.left: arrow.right
                  anchors.leftMargin: root.textGap
                  anchors.right: parent.right
                  anchors.rightMargin: root.rowPad
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: Style.space(4)
                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: row.modelData.title
                    textFormat: Text.PlainText
                    color: row.current ? root.selectedText : root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.title + Style.space(4)
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                  }
                  Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "Result"
                    color: root.foreground
                    opacity: 0.4
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                }
              }

              MouseArea {
                id: hit
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPositionChanged: function(mouse) { if (hoverGate.moved(hit, mouse)) root.selectedIndex = row.index }
                onClicked: root.activate(row.index)
              }
            }
          }

          // -- footer: what Enter does, plus navigation keys
          Rectangle {
            id: bottomRule
            anchors.bottom: footer.top
            width: parent.width
            height: 1
            color: root.hairline
            visible: footer.visible
          }

          Item {
            id: footer
            anchors.bottom: parent.bottom
            width: parent.width
            height: root.footerHeight
            visible: root.rows.length > 0

            Text {
              anchors.left: parent.left
              anchors.leftMargin: root.edgePad
              anchors.verticalCenter: parent.verticalCenter
              text: root.rows.length === 1 ? "1 result" : root.rows.length + " results"
              color: root.foreground
              opacity: 0.4
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              anchors.right: parent.right
              anchors.rightMargin: root.edgePad - Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(14)
              Hint { label: "Navigate"; keys: "↑ ↓" }
              Hint { label: root.primaryAction; keys: "󰌑" }
            }
          }
        }
      }
    }
  }
}
