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

// Worth handing to qalc: has a digit, or is a known constant/function call.
function looksLikeMath(q) {
  if (/^(?:f|\/)\s/.test(q)) return false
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
