# Spotlight Search

A Spotlight-style launcher and search bar for the [Omarchy](https://omarchy.org/) Quickshell. Press **Alt+Space**, type once, and open apps and files, calculate, search the web, or run desktop actions.

The screenshots below are captures of the running plugin in Omarchy.

## Features

| Feature | How to use |
| --- | --- |
| App launcher | Type an app name; results are ranked from installed desktop entries. Press Enter to launch. |
| Calculator and conversions | Type an expression such as `128*37`, `5km in miles`, or `10 USD in EUR`. Uses `qalc` and copies the result with Enter. |
| Web search | Type a query for Google or YouTube, or use a prefix such as `gh quickshell`, `w search term`, `maps cafe`, or `yt lofi`. |
| File search | Type `f report` or `/ report`. Filter with `kind:image`, `kind:pdf`, `kind:code`, `kind:folder`, and other supported kinds. |
| Folder and app scopes | Type a home folder name and press Tab, or select a folder and press Tab. Select an app and press Tab to see its desktop actions. |
| File preview and paths | Select a file or folder, then press Ctrl+Y to preview it. Ctrl+Enter reveals it in Files; Ctrl+C copies its path. |
| Quick actions | Type a keyword such as `timer 5m`, `translate bonjour`, or `random 5 10`. Type `>` to browse all actions. |
| Weather, definitions, and IP | Type `weather Tokyo`, `define ephemeral`, or `ip`. Network answers use wttr.in, Dictionary API, and ipify. |
| Easter eggs | Try `flip a coin`, `roll a die`, `tell me a joke`, `matrix`, or `42`. |

### App search

![Searching installed apps](screenshots/apps.png)

### Calculator and unit conversion

![Calculator result](screenshots/calculator.png)

![Unit conversion](screenshots/conversion.png)

### Web search shortcuts

![GitHub search shortcut](screenshots/web-search.png)

Prefixes: `g`, `yt`, `ddg`, `gh`, `w`, `maps`, `so`, `npm`, and `tr`.

### File search, preview, and folder scope

![File search results](screenshots/file-search.png)

![Selected file preview](screenshots/file-preview.png)

![Scoped search inside Projects](screenshots/folder-scope.png)

Supported file kinds include image, pdf, video, audio, text, code, and folder. Search results are limited to eight and skip `.git`, `.cache`, and `node_modules`.

### Quick actions

![Quick actions list](screenshots/quick-actions.png)

Actions include timers, region screenshots, screen recording, screen lock, translation, random numbers, copying the current date, and showing the IP address. Some actions call Omarchy commands from the running desktop.

### Live answers

![Weather lookup](screenshots/weather.png)

![Dictionary definition](screenshots/define.png)

Network lookups need an internet connection. Their results can be copied with Enter.

## Install

Spotlight is an Omarchy plugin. Install it in your Omarchy plugins directory, then add its ID to the `plugins` list in `~/.config/omarchy/shell.json`:

```sh
git clone https://github.com/Anuraj-dev/omarchy-spotlight.git \
  ~/.config/omarchy/plugins/raja.spotlight
```

```json
{
  "id": "raja.spotlight"
}
```

Restart the Omarchy Shell to load the plugin. Bind a shortcut in your Hyprland bindings, for example:

```lua
o.bind("ALT + SPACE", "Spotlight search", { panel = "raja.spotlight" })
```

`qalc` (libqalculate) enables calculator and conversion results. `fd` enables file search. `curl` enables weather, definition, and public IP lookups. These are optional features; the Omarchy shell and its desktop integrations are required.

## Development

The pure query and result logic lives in `Model.js`; it can be exercised with Node.js:

```sh
node test.js
```

Plugin entry point: `Spotlight.qml`  ·  Plugin ID: `raja.spotlight`  ·  License: MIT
