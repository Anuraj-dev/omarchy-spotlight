.pragma library
// Pure query logic (no QML types) so it can be tested with plain node.

var SEARCHES = {
  g:    { name: "Google",         url: "https://www.google.com/search?q=%s",               logo: "google" },
  yt:   { name: "YouTube",        url: "https://www.youtube.com/results?search_query=%s", logo: "youtube" },
  ddg:  { name: "DuckDuckGo",     url: "https://duckduckgo.com/?q=%s",                    glyph: "󰇥" },
  gh:   { name: "GitHub",         url: "https://github.com/search?q=%s",                  glyph: "" },
  w:    { name: "Wikipedia",      url: "https://en.wikipedia.org/w/index.php?search=%s",  glyph: "󰖬" },
  maps: { name: "Google Maps",    url: "https://www.google.com/maps/search/%s",           glyph: "󰍎" },
  so:   { name: "Stack Overflow", url: "https://stackoverflow.com/search?q=%s",           glyph: "󰓌" },
  npm:  { name: "npm",            url: "https://www.npmjs.com/search?q=%s",               glyph: "" },
  tr:   { name: "Google Translate", url: "https://translate.google.com/?sl=auto&text=%s", glyph: "󰗊" }
}

function searchUrl(key, text) {
  return SEARCHES[key].url.replace("%s", encodeURIComponent(text))
}

// "yt lofi" -> {key:"yt", text:"lofi"}; otherwise null.
function parsePrefix(q) {
  var m = /^(\w+)\s+(.+)$/.exec(q)
  if (!m) return null
  var key = m[1].toLowerCase()
  if (!SEARCHES.hasOwnProperty(key)) return null
  return { key: key, text: m[2].trim() }
}

// "f notes" or "/ notes" -> "notes"
function parseFileQuery(q) {
  var m = /^(?:f|\/)\s+(.+)$/.exec(q)
  return m ? m[1].trim() : ""
}

// ---- file search: kind filters, scopes, fd ---------------------------------

var KINDS = {
  image:  { ext: ["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "avif", "heic", "tiff"] },
  pdf:    { ext: ["pdf"] },
  video:  { ext: ["mp4", "mkv", "webm", "mov", "avi", "m4v"] },
  audio:  { ext: ["mp3", "flac", "wav", "ogg", "opus", "m4a", "aac"] },
  text:   { ext: ["txt", "md", "rst", "log", "csv", "org"] },
  code:   { ext: ["js", "mjs", "ts", "tsx", "jsx", "py", "rs", "go", "c", "h", "cpp", "hpp", "java", "kt", "qml",
                  "sh", "lua", "rb", "json", "toml", "yaml", "yml", "html", "css", "scss", "sql"] },
  folder: { type: "d" }
}

// "kind:image report" -> {pattern:"report", kind:"image"}. Unknown kinds stay in the pattern.
function parseFileSearch(text) {
  var kind = null
  var rest = String(text || "").replace(/(^|\s)kind:(\w+)(?=\s|$)/i, function (all, lead, k) {
    k = k.toLowerCase()
    if (!KINDS.hasOwnProperty(k)) return all
    kind = k
    return lead
  })
  return { pattern: rest.replace(/\s+/g, " ").trim(), kind: kind }
}

// fd argv for a pattern/kind under `dir`. An empty pattern lists the folder's top level.
function fdCommand(search, dir) {
  var args = ["fd", "-i", "--max-results", "8", "--exclude", "node_modules", "--exclude", ".cache", "--exclude", ".git"]
  args.push("--max-depth", search.pattern || search.kind ? "6" : "1")
  var k = search.kind ? KINDS[search.kind] : null
  if (k && k.type) args.push("-t", k.type)
  if (k && k.ext) {
    args.push("-t", "f")
    for (var i = 0; i < k.ext.length; i++) args.push("-e", k.ext[i])
  }
  args.push("--", search.pattern || ".", dir)
  return args
}

function tildify(p, home) {
  p = String(p || "")
  if (home && (p === home || p.indexOf(home + "/") === 0)) return "~" + p.slice(home.length)
  return p
}

// Absolute path -> file:// URL that survives spaces, '#' and '?'.
function fileUrl(p) {
  return "file://" + String(p).split("/").map(encodeURIComponent).join("/")
}

var SCOPE_PREFERRED = ["Downloads", "Documents", "Projects", "Pictures", "Videos", "Music", "Desktop"]

// Query typed before Tab -> top-level home folder name to scope into, or "".
// Exact (case-insensitive) match wins; otherwise a prefix match, preferring
// the XDG folders, then the shortest name.
function matchScope(q, dirs) {
  var s = String(q || "").trim().replace(/^~\//, "").replace(/\/$/, "").toLowerCase()
  if (!s || /\s/.test(s)) return ""
  var hits = []
  for (var i = 0; i < dirs.length; i++) {
    var d = dirs[i], low = d.toLowerCase()
    if (low === s) return d
    if (low.indexOf(s) === 0) hits.push(d)
  }
  if (hits.length === 0) return ""
  hits.sort(function (a, b) {
    var pa = SCOPE_PREFERRED.indexOf(a), pb = SCOPE_PREFERRED.indexOf(b)
    if ((pa >= 0) !== (pb >= 0)) return pa >= 0 ? -1 : 1
    return a.length - b.length
  })
  return hits[0]
}

// ---- preview -------------------------------------------------------------

// Shell script for the preview Process: line 1 "size mtime", line 2 mime,
// then the first 4000 bytes for text, or a listing for folders.
var PREVIEW_SCRIPT =
  'stat -Lc "%s %Y" -- "$1" || exit 1; m=$(file -Lb --mime-type -- "$1"); echo "$m"; ' +
  'case "$m" in inode/directory) ls -1p -- "$1" | head -n 30 ;; ' +
  'text/*|application/json|application/javascript|application/x-shellscript|application/xml|application/toml|application/x-yaml) head -c 4000 -- "$1" ;; esac'

var PREVIEW_IMAGE_MIME = /^image\/(png|jpeg|gif|webp|svg\+xml|bmp)$/

function parsePreview(out) {
  var s = String(out || "")
  var nl1 = s.indexOf("\n"), nl2 = nl1 < 0 ? -1 : s.indexOf("\n", nl1 + 1)
  if (nl1 < 0) return null
  var head = s.slice(0, nl1).split(" ")
  var mime = (nl2 < 0 ? s.slice(nl1 + 1) : s.slice(nl1 + 1, nl2)).trim()
  var body = nl2 < 0 ? "" : s.slice(nl2 + 1)
  var size = parseInt(head[0], 10), mtime = parseInt(head[1], 10)
  if (isNaN(size) || isNaN(mtime)) return null
  var kind = mime === "inode/directory" ? "folder" : PREVIEW_IMAGE_MIME.test(mime) ? "image" : body ? "text" : "info"
  var lines = body.replace(/\r/g, "").split("\n").slice(0, 30)
  return { size: size, mtime: mtime, mime: mime, kind: kind, text: lines.join("\n").replace(/\s+$/, "") }
}

function formatSize(n) {
  if (n < 1024) return n + " B"
  var units = ["KB", "MB", "GB", "TB"], v = n
  for (var i = 0; i < units.length; i++) {
    v /= 1024
    if (v < 1024 || i === units.length - 1) return (v < 10 ? v.toFixed(1) : Math.round(v)) + " " + units[i]
  }
}

function pad2(n) { return (n < 10 ? "0" : "") + n }

function formatDate(epochSec) {
  var d = new Date(epochSec * 1000)
  return d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate()) + " " + pad2(d.getHours()) + ":" + pad2(d.getMinutes())
}

// ---- quick actions -------------------------------------------------------

// arg: "duration" | "range" | "text" | "" (none). Commands are built in actionRow.
var ACTIONS = [
  { id: "timer",      title: "Start timer",          glyph: "󱎫", keywords: ["timer"], arg: "duration" },
  { id: "screenshot", title: "Screenshot region",    glyph: "󰹑", keywords: ["screenshot", "capture"] },
  { id: "record",     title: "Start screen recorder", glyph: "󰑋", keywords: ["record", "screenrecord", "recorder"] },
  { id: "lock",       title: "Lock screen",          glyph: "󰌾", keywords: ["lock"] },
  { id: "translate",  title: "Translate",            glyph: "󰗊", keywords: ["translate"], arg: "text" },
  { id: "random",     title: "Random number",        glyph: "󰒝", keywords: ["random", "rand"], arg: "range" },
  { id: "date",       title: "Copy current date",    glyph: "󰃭", keywords: ["date", "today"] },
  { id: "ip",         title: "Show IP address",      glyph: "󰩟", keywords: ["ip", "my ip", "ip address"] }
]

// "5m" "90s" "1h30m" "2" (minutes) -> seconds, or 0.
function parseDuration(s) {
  s = String(s || "").trim().toLowerCase().replace(/\s+/g, "")
  if (!s) return 0
  if (/^\d+(\.\d+)?$/.test(s)) return Math.round(parseFloat(s) * 60)
  var re = /(\d+(?:\.\d+)?)(hours?|hrs|hr|h|minutes?|mins|min|m|seconds?|secs|sec|s)/g, total = 0, used = 0, m
  while ((m = re.exec(s))) {
    var v = parseFloat(m[1]), u = m[2].charAt(0)
    total += u === "h" ? v * 3600 : u === "m" ? v * 60 : v
    used += m[0].length
  }
  return used === s.length ? Math.round(total) : 0
}

function formatDuration(secs) {
  var h = Math.floor(secs / 3600), m = Math.floor((secs % 3600) / 60), s = secs % 60
  var parts = []
  if (h) parts.push(h + "h")
  if (m) parts.push(m + "m")
  if (s || parts.length === 0) parts.push(s + "s")
  return parts.join(" ")
}

// "random" -> [1,100], "random 6" -> [1,6], "random 5 10" -> [5,10]
function parseRange(s) {
  var n = String(s || "").trim().split(/[\s,\-–]+/).filter(function (x) { return x }).map(Number)
  if (n.length === 0) return [1, 100]
  if (n.some(isNaN)) return null
  if (n.length === 1) return n[0] >= 1 ? [1, Math.floor(n[0])] : null
  var lo = Math.floor(Math.min(n[0], n[1])), hi = Math.floor(Math.max(n[0], n[1]))
  return [lo, hi]
}

function shellQuote(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }

// Timer through a transient systemd user timer; falls back to a detached sleep.
function timerCommand(secs) {
  var label = formatDuration(secs) + " timer"
  var script = 'notify-send "Timer started" "$2"; ' +
    'systemd-run --user --quiet --on-active="$1"s --timer-property=AccuracySec=1s notify-send -u critical "Timer done" "$2" ' +
    '|| { nohup sh -c ' + shellQuote('sleep "$0"; notify-send -u critical "Timer done" "$1"') + ' "$1" "$2" >/dev/null 2>&1 & }'
  return ["sh", "-c", script, "_", String(secs), label]
}

// One action + the text after its keyword -> a result row (QML adds nothing but rendering).
// `now` and `rand` are injectable for tests.
function actionRow(a, arg, now, rand) {
  var row = { glyph: a.glyph, title: a.title, subtitle: "", label: "Action", action: { type: "none" } }
  // Captures run after the bar has unmapped so it is not in the shot.
  var later = function (cmd) { return { type: "exec", cmd: ["sh", "-c", "sleep 0.35; exec " + cmd] } }
  switch (a.id) {
    case "timer":
      var secs = parseDuration(arg)
      if (secs > 0) {
        row.title = "Start timer for " + formatDuration(secs)
        row.subtitle = "notifies when done"
        row.action = { type: "exec", cmd: timerCommand(secs) }
      } else {
        row.subtitle = arg ? "can't read \"" + arg + "\"" : "type a duration, e.g. timer 5m"
        row.action = { type: "settext", text: "timer " }
      }
      break
    case "screenshot": row.action = later("omarchy-capture-screenshot region"); break
    case "record": row.action = later("omarchy-capture-screenrecording"); break
    case "lock": row.action = { type: "exec", cmd: ["omarchy-system-lock"] }; break
    case "translate":
      if (arg) {
        row.title = "Translate \"" + arg + "\""
        row.subtitle = "Google Translate"
        row.action = { type: "url", url: searchUrl("tr", arg) }
      } else {
        row.subtitle = "type text, e.g. translate bonjour"
        row.action = { type: "settext", text: "translate " }
      }
      break
    case "random":
      var r = parseRange(arg)
      if (r) {
        var v = r[0] + Math.floor((rand || Math.random)() * (r[1] - r[0] + 1))
        row.title = String(v)
        row.subtitle = "random " + r[0] + "–" + r[1]
        row.action = { type: "copy", text: String(v) }
      } else row.subtitle = "e.g. random 1 6"
      break
    case "date":
      var d = now || new Date()
      var iso = d.getFullYear() + "-" + pad2(d.getMonth() + 1) + "-" + pad2(d.getDate())
      row.title = iso
      row.subtitle = d.toDateString()
      row.action = { type: "copy", text: iso }
      break
    case "ip":
      row.answer = "ip"   // filled in by the answer fetch for "ip"
      row.action = { type: "settext", text: "ip" }
      break
  }
  return row
}

// Query -> action rows. "> ..." lists/filters every action; otherwise the
// query must start with a keyword (args after it), or be a 3+ letter prefix of one.
function matchActions(q, now, rand) {
  var s = String(q || "").trim()
  var forced = s.charAt(0) === ">"
  if (forced) s = s.slice(1).trim()
  var low = s.toLowerCase()
  var out = []
  for (var i = 0; i < ACTIONS.length; i++) {
    var a = ACTIONS[i], arg = null
    for (var k = 0; k < a.keywords.length && arg === null; k++) {
      var kw = a.keywords[k]
      if (low === kw) arg = ""
      else if (a.arg && low.indexOf(kw + " ") === 0) arg = s.slice(kw.length + 1).trim()
      else if (low.length >= (forced ? 1 : 3) && kw.indexOf(low) === 0) arg = ""
    }
    if (arg === null && forced && (!low || a.title.toLowerCase().indexOf(low) >= 0)) arg = ""
    if (arg !== null) out.push(actionRow(a, arg, now, rand))
  }
  return out
}

// ---- answers: weather, definitions, ip -------------------------------------

var WEATHER_FORMAT = "%l:+%c+%t+%C"

// Query -> {key, cmd, source} for an async answer fetch, or null.
function answerRequest(q) {
  var s = String(q || "").trim(), m
  if ((m = /^weather(?:\s+(.+))?$/i.exec(s))) {
    var city = m[1] ? encodeURIComponent(m[1].trim()) : ""
    return { key: "weather", source: "wttr.in", cmd: ["curl", "-sf", "--max-time", "4", "https://wttr.in/" + city + "?format=" + WEATHER_FORMAT] }
  }
  if ((m = /^(?:define|def|meaning of)\s+([A-Za-z][A-Za-z' -]*)$/i.exec(s)))
    return { key: "define", source: "Dictionary", cmd: ["curl", "-sf", "--max-time", "4", "https://api.dictionaryapi.dev/api/v2/entries/en/" + encodeURIComponent(m[1].trim().toLowerCase())] }
  if (/^>?\s*(?:ip|my ip|ip address)$/i.test(s))
    return { key: "ip", source: "IP address", cmd: ["sh", "-c",
      'ip -4 -o route get 1.1.1.1 2>/dev/null | sed -n "s/.* src \\([0-9.]*\\).*/\\1/p"; curl -sf --max-time 4 https://api.ipify.org; echo'] }
  return null
}

// Fetch output -> {title, subtitle, copy} or null when it is not a real answer.
function parseAnswer(key, out) {
  var s = String(out || "").trim()
  if (!s) return null
  if (key === "weather") {
    if (/not found|unknown|error|<|sorry/i.test(s) || !/:/.test(s)) return null
    var line = s.split("\n")[0].replace(/\s+/g, " ").trim()
    return { title: line, subtitle: "", copy: line }
  }
  if (key === "define") {
    var data
    try { data = JSON.parse(s) } catch (e) { return null }
    if (!Array.isArray(data) || !data[0] || !data[0].meanings || !data[0].meanings[0]) return null
    var meaning = data[0].meanings[0], def = meaning.definitions && meaning.definitions[0]
    if (!def || !def.definition) return null
    var text = data[0].word + " (" + meaning.partOfSpeech + "): " + def.definition
    return { title: text, subtitle: "", copy: text }
  }
  if (key === "ip") {
    var parts = s.split("\n").map(function (x) { return x.trim() })
    var isIp = function (x) { return /^\d{1,3}(\.\d{1,3}){3}$/.test(x) }
    var local = isIp(parts[0]) ? parts[0] : "", pub = isIp(parts[1] || "") ? parts[1] : ""
    if (!local && !pub) return null
    return { title: pub || local, subtitle: pub && local ? "local " + local : (pub ? "public" : "local"), copy: pub || local }
  }
  return null
}

// Worth handing to qalc: has a digit, or is a known constant/function call.
function looksLikeMath(q) {
  if (/^(?:f|\/)\s/.test(q)) return false
  if (/^>/.test(q) || /^(?:timer|random|rand|translate|weather|define|def)\b/i.test(q)) return false
  if (parsePrefix(q)) return false
  return /\d/.test(q) || /^(pi|e|tau|sqrt|sin|cos|tan|log|ln)\b/i.test(q)
}

// "5km in miles": qalc reads bare "in" as inches, so make it "to".
function calcInput(q) {
  return String(q).replace(/\s+in\s+/gi, " to ")
}

// qalc -t output -> display text, or "" when it is not a real answer.
function cleanCalc(query, out) {
  var s = String(out || "").trim().split("\n").pop().trim()
  if (!s) return ""
  if (/error|warning|unknown|^\s*$/i.test(s)) return ""
  var a = s.replace(/\s+/g, "").toLowerCase()
  var b = String(query).replace(/\s+/g, "").toLowerCase()
  if (a === b) return ""
  // qalc echoes "2 + 3 = 5": keep the part after the last "=" / "≈".
  var parts = s.split(/\s[=≈]\s/)
  return parts[parts.length - 1].trim()
}

// Rank desktop-entry-like objects {name, genericName, keywords, id}.
function rankApps(entries, query, limit) {
  var q = query.toLowerCase().trim()
  if (!q) return []
  var scored = []
  for (var i = 0; i < entries.length; i++) {
    var e = entries[i]
    var name = String(e.name || "").toLowerCase()
    var hay = [name, e.genericName, (e.keywords || []).join(" "), e.id].join(" ").toLowerCase()
    var score = -1
    if (name === q) score = 100
    else if (name.indexOf(q) === 0) score = 80
    else if (name.split(/[\s\-_.]+/).some(function (w) { return w.indexOf(q) === 0 })) score = 60
    else if (name.indexOf(q) >= 0) score = 40
    else if (hay.indexOf(q) >= 0) score = 20
    if (score >= 0) scored.push({ e: e, score: score - name.length / 100 })
  }
  scored.sort(function (a, b) { return b.score - a.score })
  return scored.slice(0, limit).map(function (s) { return s.e })
}

var JOKES = [
  "There are 10 kinds of people: those who read binary and those who don't.",
  "A SQL query walks into a bar, walks up to two tables: \"Can I join you?\"",
  "It works on my machine.",
  "!false — it's funny because it's true.",
  "There's no place like 127.0.0.1."
]

// Easter eggs. Returns {title, subtitle, egg} or null. `rand` is injectable for tests.
function easterEgg(q, rand) {
  rand = rand || Math.random
  var s = q.toLowerCase().trim().replace(/[?!.]+$/, "")
  switch (s) {
    case "flip a coin": case "coin": case "flip coin":
      return { title: rand() < 0.5 ? "Heads" : "Tails", subtitle: "Enter to flip again", egg: "reroll" }
    case "roll a dice": case "roll dice": case "roll a die": case "dice":
      return { title: "You rolled a " + (1 + Math.floor(rand() * 6)), subtitle: "Enter to roll again", egg: "reroll" }
    case "42": case "meaning of life": case "the answer to life the universe and everything":
      return { title: "42", subtitle: "Deep Thought took 7.5 million years", egg: "none" }
    case "hi": case "hello": case "hey":
      return { title: "Hello, Raja 👋", subtitle: "What are we building today?", egg: "none" }
    case "tell me a joke": case "joke":
      return { title: JOKES[Math.floor(rand() * JOKES.length)], subtitle: "Enter for another", egg: "reroll" }
    case "sudo make me a sandwich":
      return { title: "🥪 Okay.", subtitle: "xkcd 149", egg: "none" }
    case "make me a sandwich":
      return { title: "What? Make it yourself.", subtitle: "Try it with sudo", egg: "none" }
    case "do a barrel roll": case "barrel roll":
      return { title: "Do a barrel roll!", subtitle: "Enter to spin", egg: "roll" }
    case "matrix": case "wake up neo":
      return { title: "Wake up, Neo…", subtitle: "Enter to follow the white rabbit", egg: "matrix" }
    case "konami": case "up up down down left right left right b a":
      return { title: "+30 lives", subtitle: "Cheat mode enabled (it does nothing)", egg: "none" }
    case "who am i":
      return { title: "raja", subtitle: "full-stack, realtime, fond of simple systems", egg: "none" }
    case "is the cake a lie":
      return { title: "The cake is a lie.", subtitle: "Still alive", egg: "none" }
  }
  return null
}
