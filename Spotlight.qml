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
  property var answer: null        // {key, title, subtitle, copy, source} for weather / define / ip
  property real spin: 0

  // Tab scoping: null, {type:"dir", name, path} or {type:"app", name, entry}.
  property var scope: null
  property var homeDirs: []
  readonly property string home: Quickshell.env("HOME")

  // Ctrl+Y preview of the selected File/Folder row.
  property bool previewOn: false
  property var preview: null       // Model.parsePreview() result for previewPath
  property string previewPath: ""

  readonly property var selectedRow: rows[selectedIndex] || null
  readonly property string selectedPath: selectedRow && selectedRow.action.type === "open" ? selectedRow.action.path : ""
  readonly property bool selectedIsFolder: !!selectedRow && selectedRow.label === "Folder"
  readonly property bool previewShown: previewOn && selectedPath !== ""
  readonly property var shownPreview: previewPath === selectedPath ? preview : null
  readonly property int previewHeight: Style.space(240)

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
      case "egg": case "exec": return "Run"
      case "appaction": return "Run Action"
      case "settext": return "Complete"
      case "none": return ""
    }
    return "Open"
  }

  // ---- open / close -------------------------------------------------------
  function open(payloadJson) {
    root.opened = true
    root.scope = null
    root.previewOn = false
    input.text = ""
    root.setQuery("")
    root.loadHomeDirs()
    Qt.callLater(function() { input.forceActiveFocus() })
  }

  // One-shot command runner: each job owns its Process, so a slow or killed
  // run can never deliver output under a newer query. Callers check staleness.
  Component {
    id: jobComponent
    Process {
      id: job
      property var done: null
      running: true
      stdout: StdioCollector {
        onStreamFinished: {
          if (job.done) job.done(text)
          job.destroy()
        }
      }
    }
  }
  function runJob(cmd, done) { jobComponent.createObject(root, { command: cmd, done: done }) }

  function loadHomeDirs() {
    root.runJob(["find", root.home, "-mindepth", "1", "-maxdepth", "1", "-type", "d", "-not", "-name", ".*", "-printf", "%f\n"], function(text) {
      root.homeDirs = text.split("\n").filter(function(l) { return l.length > 0 })
    })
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
    root.answer = null
    debounce.restart()
    answerDebounce.restart()
    root.rebuild()
  }

  // ---- scopes ---------------------------------------------------------------
  function setScope(s) {
    root.scope = s
    input.text = ""
    root.setQuery("")   // text may already be empty; still rebuild for the new scope
  }

  // Tab: scope into a selected folder, a typed home folder, or an app's actions.
  function tabScope() {
    var q = root.query.trim()
    var r = root.selectedRow
    if (root.selectedIsFolder) {
      var p = root.selectedPath.replace(/\/$/, "")
      root.setScope({ type: "dir", name: p.split("/").pop(), path: p })
      return
    }
    if (root.scope) return
    var dir = Model.matchScope(q, root.homeDirs)
    var exact = dir && dir.toLowerCase() === q.replace(/^~\//, "").replace(/\/$/, "").toLowerCase()
    var acts = r && r.action.type === "app" ? (r.action.entry.actions || []) : []
    if (dir && (exact || acts.length === 0)) root.setScope({ type: "dir", name: dir, path: root.home + "/" + dir })
    else if (acts.length > 0) root.setScope({ type: "app", name: r.title, entry: r.action.entry })
  }

  function scopeKey() { return root.scope ? root.scope.type + ":" + (root.scope.path || root.scope.name) : "" }

  function fileRowsFrom(text) {
    return text.split("\n").filter(function(l) { return l.length > 0 }).map(function(p) {
      var dir = p.charAt(p.length - 1) === "/"   // fd marks directories with a trailing slash
      var name = p.replace(/\/$/, "").split("/").pop() || p
      return { glyph: dir ? "󰉋" : "󰈔", title: name, subtitle: Model.tildify(p.replace(/\/$/, ""), root.home), label: dir ? "Folder" : "File", action: { type: "open", path: p.replace(/\/$/, "") } }
    })
  }

  function runFiles(search, dir) {
    var key = root.scopeKey() + "|" + root.query.trim()
    root.runJob(Model.fdCommand(search, dir), function(text) {
      if (key !== root.scopeKey() + "|" + root.query.trim()) return
      root.fileRows = root.fileRowsFrom(text)
      root.rebuild()
    })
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
    if (root.scope) { root.setRows(root.scopedRows(q)); return }
    if (q.length === 0) { root.rows = []; return }

    var egg = Model.easterEgg(q)
    if (egg) out.push({ glyph: "󰮯", title: egg.title, subtitle: egg.subtitle, label: "Easter Egg", action: { type: "egg", egg: egg.egg, q: q } })

    if (root.calcText) out.push({ kind: "calc", glyph: "󰃬", title: root.calcText, subtitle: q, label: "Calculator", action: { type: "copy", text: root.calcText } })

    var ans = root.answer
    if (ans && ans.key !== "ip")
      out.push({ glyph: ans.key === "weather" ? "󰖐" : "󰗚", title: ans.title, subtitle: ans.subtitle, label: ans.source, action: { type: "copy", text: ans.copy } })

    var acts = Model.matchActions(q)
    for (var a = 0; a < acts.length; a++) {
      var ar = acts[a]
      if (ar.answer === "ip" && ans && ans.key === "ip") {
        ar.title = ans.title
        ar.subtitle = ans.subtitle
        ar.action = { type: "copy", text: ans.copy }
      } else if (ar.answer === "ip" && Model.answerRequest(q)) ar.subtitle = "looking up…"
      out.push(ar)
    }
    if (q.charAt(0) === ">") { root.setRows(out); return }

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

    root.setRows(out)
  }

  function setRows(out) {
    hoverGate.reset()   // rows that slide under a resting pointer must not take the selection
    root.rows = out
    if (root.selectedIndex >= out.length) root.selectedIndex = Math.max(0, out.length - 1)
  }

  // Rows inside a Tab scope: a folder's files, or an app's desktop actions.
  function scopedRows(q) {
    var s = root.scope
    if (s.type === "dir") return root.fileRows
    var out = [{ icon: s.entry.icon, title: "Open " + s.name, subtitle: "", label: "Application", action: { type: "app", entry: s.entry } }]
    var acts = s.entry.actions || []
    var low = q.toLowerCase()
    for (var i = 0; i < acts.length; i++) {
      if (low && String(acts[i].name).toLowerCase().indexOf(low) < 0) continue
      out.push({ icon: acts[i].icon || s.entry.icon, title: acts[i].name, subtitle: "", label: "App Action", action: { type: "appaction", act: acts[i] } })
    }
    return out
  }

  Timer {
    id: debounce
    interval: 140
    onTriggered: {
      var q = root.query.trim()
      if (root.scope) {
        if (root.scope.type === "dir") root.runFiles(Model.parseFileSearch(q), root.scope.path)
        return
      }
      if (Model.looksLikeMath(q)) {
        calc.pendingQuery = q
        calc.command = ["qalc", "-t", Model.calcInput(q)]
        calc.running = false
        calc.running = true
      }
      var fq = Model.parseFileQuery(q)
      if (fq) root.runFiles(Model.parseFileSearch(fq), root.home)
    }
  }

  // Network answers (weather, define, ip) wait a little longer than local ones.
  Timer {
    id: answerDebounce
    interval: 350
    onTriggered: {
      var q = root.query.trim()
      var req = root.scope ? null : Model.answerRequest(q)
      if (!req) return
      root.runJob(req.cmd, function(text) {
        if (root.scope || q !== root.query.trim()) return
        var a = Model.parseAnswer(req.key, text)
        if (!a) return
        a.key = req.key
        a.source = req.source
        root.answer = a
        root.rebuild()
      })
    }
  }

  // ---- preview ----------------------------------------------------------------
  function updatePreview() {
    var p = root.selectedPath
    if (!root.previewOn || !p) return
    if (p === root.previewPath && root.preview) return
    root.previewPath = p
    root.preview = null
    root.runJob(["sh", "-c", Model.PREVIEW_SCRIPT, "_", p], function(text) {
      if (p !== root.previewPath) return
      root.preview = Model.parsePreview(text)
    })
  }
  onSelectedPathChanged: Qt.callLater(root.updatePreview)
  onPreviewOnChanged: Qt.callLater(root.updatePreview)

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
      case "exec":
        root.dismiss()
        Quickshell.execDetached(a.cmd)
        break
      case "appaction":
        root.dismiss()
        a.act.execute()
        break
      case "settext":
        input.text = a.text
        break
    }
  }

  // Ctrl+Enter: show the selected file/folder in Files.
  function reveal() {
    if (!root.selectedPath) return
    var p = root.selectedPath
    root.dismiss()
    Quickshell.execDetached(["uwsm-app", "--", "nautilus", "--new-window", "--select", p])
  }

  function copyPath() {
    if (!root.selectedPath) return
    Quickshell.execDetached(["wl-copy", "--", root.selectedPath])
    root.dismiss()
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

      // -- Ctrl+Y preview of the selected file/folder, under the card.
      RectangularShadow {
        anchors.fill: previewCard
        visible: previewCard.visible
        offset.y: Style.space(16)
        blur: Style.space(48)
        spread: -Style.space(2)
        radius: previewCard.radius
        color: Qt.rgba(0, 0, 0, 0.55)
      }

      BorderSurface {
        id: previewCard
        readonly property var pv: root.shownPreview
        readonly property string name: root.selectedPath.split("/").pop()
        visible: root.previewShown && root.opened
        y: card.height + Style.space(8)
        width: root.barWidth
        height: root.previewHeight + previewCard.borderTop + previewCard.borderBottom
        radius: root.cornerRadius
        color: root.background
        borderSpec: root.borderSpec
        clip: true

        MouseArea { anchors.fill: parent; onClicked: {} }

        Item {
          anchors.fill: parent
          anchors.topMargin: previewCard.contentTopInset
          anchors.rightMargin: previewCard.contentRightInset
          anchors.bottomMargin: previewCard.contentBottomInset
          anchors.leftMargin: previewCard.contentLeftInset

          Item {
            id: previewHead
            width: parent.width
            height: root.rowHeight

            Text {
              anchors.left: parent.left
              anchors.leftMargin: root.edgePad
              anchors.right: previewMeta.left
              anchors.rightMargin: root.textGap
              anchors.verticalCenter: parent.verticalCenter
              text: (root.selectedIsFolder ? "󰉋  " : "󰈔  ") + previewCard.name
              textFormat: Text.PlainText
              elide: Text.ElideMiddle
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.subtitle
            }
            Text {
              id: previewMeta
              anchors.right: parent.right
              anchors.rightMargin: root.edgePad
              anchors.verticalCenter: parent.verticalCenter
              text: previewCard.pv ? (previewCard.pv.kind === "folder" ? "" : Model.formatSize(previewCard.pv.size) + "  ·  ") + Model.formatDate(previewCard.pv.mtime) : ""
              color: root.foreground
              opacity: 0.4
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
          }

          Rectangle { id: previewRule; anchors.top: previewHead.bottom; width: parent.width; height: 1; color: root.hairline }

          Item {
            anchors.top: previewRule.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Style.space(10)

            Image {
              anchors.fill: parent
              visible: !!previewCard.pv && previewCard.pv.kind === "image"
              source: visible ? Model.fileUrl(root.selectedPath) : ""
              sourceSize: Qt.size(width * 2, height * 2)
              fillMode: Image.PreserveAspectFit
              asynchronous: true
              smooth: true
              mipmap: true
            }

            Text {
              anchors.fill: parent
              anchors.leftMargin: root.edgePad - Style.space(10)
              visible: !!previewCard.pv && (previewCard.pv.kind === "text" || previewCard.pv.kind === "folder")
              text: previewCard.pv ? (previewCard.pv.text || "(empty)") : ""
              textFormat: Text.PlainText
              wrapMode: Text.NoWrap
              clip: true
              color: root.foreground
              opacity: 0.8
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            Column {
              anchors.centerIn: parent
              visible: !!previewCard.pv && previewCard.pv.kind === "info"
              spacing: Style.space(6)
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "󰈔"
                color: root.foreground
                opacity: 0.5
                font.family: root.fontFamily
                font.pixelSize: Style.font.displayLarge
              }
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: previewCard.pv ? previewCard.pv.mime : ""
                color: root.foreground
                opacity: 0.5
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: previewCard.pv ? Model.formatSize(previewCard.pv.size) + "  ·  modified " + Model.formatDate(previewCard.pv.mtime) : ""
                color: root.foreground
                opacity: 0.4
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }
            }
          }
        }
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
              if (root.previewShown) root.previewOn = false
              else if (input.text) input.text = ""
              else if (root.scope) root.setScope(null)
              else root.dismiss()
              event.accepted = true
            } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
              root.tabScope(); event.accepted = true
            } else if (event.key === Qt.Key_Backspace && !input.text && root.scope) {
              root.setScope(null); event.accepted = true
            } else if (ctrl && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
              root.reveal(); event.accepted = true
            } else if (ctrl && event.key === Qt.Key_C && root.selectedPath) {
              root.copyPath(); event.accepted = true
            } else if (ctrl && event.key === Qt.Key_Y) {
              root.previewOn = !root.previewOn; event.accepted = true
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

            // Tab scope chip, e.g. [Downloads]; Backspace on empty input removes it.
            Rectangle {
              id: chip
              visible: !!root.scope
              anchors.left: lens.right
              anchors.leftMargin: root.textGap
              anchors.verticalCenter: parent.verticalCenter
              width: visible ? chipText.implicitWidth + Style.space(16) : 0
              height: Style.space(24)
              radius: root.cornerRadius > 0 ? Style.space(5) : 0
              color: root.tint(root.foreground, 0.07)
              border.width: 1
              border.color: root.tint(root.foreground, 0.14)
              Text {
                id: chipText
                anchors.centerIn: parent
                text: root.scope ? (root.scope.type === "dir" ? "󰉋 " : "") + root.scope.name : ""
                color: root.foreground
                opacity: 0.85
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
            }

            FilterInput {
              id: input
              anchors.left: root.scope ? chip.right : lens.right
              anchors.leftMargin: root.scope ? Style.space(8) : root.textGap
              anchors.right: parent.right
              anchors.rightMargin: root.edgePad
              anchors.verticalCenter: parent.verticalCenter
              keyHandler: keys
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.heading
              onTextChanged: {
                root.setQuery(text)
                // Typing keeps the caret solid, then the blink resumes.
                caretBlink.restart()
                caretOn = true
              }

              // The shared FilterInput hides its own caret (empty cursorDelegate).
              // This caret is drawn at Qt's cursor rectangle and blinks on a timer.
              property bool caretOn: true
              Timer {
                id: caretBlink
                interval: 530
                repeat: true
                running: input.activeFocus
                onTriggered: input.caretOn = !input.caretOn
              }
              Rectangle {
                x: input.cursorRectangle.x
                y: input.cursorRectangle.y
                width: Style.space(2)
                height: input.cursorRectangle.height
                radius: width / 2
                color: root.foreground
                visible: input.activeFocus
                opacity: input.caretOn ? 1 : 0
              }

              Text {
                visible: !input.text
                anchors.verticalCenter: parent.verticalCenter
                text: !root.scope ? "Spotlight Search"
                  : root.scope.type === "dir" ? "Search in " + root.scope.name + "  (kind:image, kind:pdf…)"
                  : "Search " + root.scope.name + " actions"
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

            // Selected file/folder: its path; otherwise the result count.
            Text {
              anchors.left: parent.left
              anchors.leftMargin: root.edgePad
              anchors.right: hints.left
              anchors.rightMargin: root.textGap
              anchors.verticalCenter: parent.verticalCenter
              text: root.selectedPath ? Model.tildify(root.selectedPath, root.home)
                : root.rows.length === 1 ? "1 result" : root.rows.length + " results"
              textFormat: Text.PlainText
              elide: Text.ElideMiddle
              color: root.foreground
              opacity: 0.4
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }

            Row {
              id: hints
              anchors.right: parent.right
              anchors.rightMargin: root.edgePad - Style.space(4)
              anchors.verticalCenter: parent.verticalCenter
              spacing: Style.space(14)
              Hint { visible: !root.selectedPath; label: "Navigate"; keys: "↑ ↓" }
              Hint { visible: root.primaryAction !== ""; label: root.selectedPath ? "Open" : root.primaryAction; keys: "󰌑" }
              Hint { visible: !!root.selectedPath; label: "Reveal"; keys: "⌃󰌑" }
              Hint { visible: !!root.selectedPath; label: "Copy Path"; keys: "⌃C" }
              Hint { visible: !!root.selectedPath; label: root.previewOn ? "Hide Preview" : "Preview"; keys: "⌃Y" }
            }
          }
        }
      }
    }
  }
}
