<h1 align="center">Spotlight Search</h1>

<p align="center">
  A Spotlight-style search bar for the Omarchy Shell. Apps, files, math, web search and quick actions in one list.<br />
  Type a query, pick a row, and press Enter to launch, copy or open it.
</p>

<p align="center">
  <a href="#installation">Install</a>
  ·
  <a href="#what-you-get">Features</a>
  ·
  <a href="#development">Development</a>
</p>

<p align="center">
  <img src="screenshots/apps.png" alt="Spotlight Search with chrome typed: Google Chrome is the top application row, above the Google and YouTube search rows" />
</p>

Spotlight Search is one search bar for Omarchy. Type `firefox` and matching apps rank first. Type `128*37` and the calculator result sits above the web rows. Start with a prefix such as `yt` or `gh` and the query goes straight to that site.

It is an overlay plugin for the Omarchy Shell, written in QML with Quickshell. The query and ranking logic lives in plain JavaScript, so Node can test it without the shell. There is no account or API key. Only the lookups you trigger, such as `weather` or `define`, make a network request.

## What you get

- **One ranked list.** Easter eggs come first, then the calculator, live answers and quick actions, prefixed web search, Omarchy tools, up to five apps, up to eight files, and finally the Google and YouTube rows. The list shows at most eight rows at a time.
- **Calculator through `qalc`.** A query with a digit, or a function such as `sqrt`, goes to libqalculate. The word `in` becomes `to`, so `5km in miles` works, and Enter copies the answer.
- **Tab scopes into a folder or an app.** Tab on a home folder name such as `Projects` lists that folder's top level. Tab on an app with desktop actions lists those actions. Esc or Backspace on an empty input returns you to the full list.
- **File search with kind filters.** `f` or `/` runs `fd` under your home folder, returns up to eight matches, and skips `node_modules`, `.cache` and `.git`. Add `kind:pdf` or `kind:code` to narrow the results. The kinds are image, pdf, video, audio, text, code and folder.
- **Preview and path actions.** Ctrl+Y opens a preview under the selected file or folder. It shows the size, modification time and MIME type, plus the first lines of a text file, the first 30 entries of a folder, or the picture itself for image files. Ctrl+Enter shows the file in Nautilus, and Ctrl+C copies its path with `wl-copy`.
- **Quick actions behind a keyword.** `timer 5m` starts a transient systemd user timer and sends a notification when it ends, with a background `sleep` as the fallback. Screenshot, screen recording and lock call the matching Omarchy commands. Type `>` to list all eight actions.
- **Live answers over `curl`.** `weather Tokyo` reads wttr.in, `define ephemeral` reads the Dictionary API, and `ip` reads your local route and ipify. Each request times out after 4 seconds and starts 350 ms after you stop typing.

## Queries

| You type | What happens |
| --- | --- |
| `firefox` | Ranks installed desktop entries by name. Enter opens the top one. |
| `128*37`, `5km in miles`, `10 USD in EUR` | Shows the calculator result. Enter copies it. |
| `yt lofi` | Opens a YouTube search in the browser. |
| `f report` or `/ report` | Searches your home folder. Add `kind:image` or another kind to filter. |
| `Projects`, then Tab | Lists the top level of `~/Projects`. |
| `>` | Lists every quick action. |
| `timer 5m`, `translate bonjour`, `random 5 10` | Runs a quick action. |
| `weather Tokyo`, `define ephemeral`, `ip` | Shows a live answer. Enter copies it. |
| `flip a coin`, `roll a die`, `tell me a joke`, `matrix`, `42` | Easter eggs. |

Web search prefixes are `g`, `yt`, `ddg`, `gh`, `w`, `maps`, `so`, `npm` and `tr`. Each one opens the query in the browser.

### Screenshots

![Calculator result for 128*37](screenshots/calculator.png)

![File search results for f Model.js](screenshots/file-search.png)

![Preview of Spotlight.qml showing its import lines and opening comment](screenshots/file-preview.png)

![Folder scope inside Projects](screenshots/folder-scope.png)

![Quick actions list](screenshots/quick-actions.png)

![Weather answer for Tokyo from wttr.in, showing 18 degrees and light drizzle](screenshots/weather.png)

![Dictionary definition of ephemeral as a noun, with the Dictionary label](screenshots/define.png)

## Installation

Spotlight Search is an Omarchy plugin, so there is no separate program to run. Clone it into your Omarchy plugins directory, then add its ID to the `plugins` list in `~/.config/omarchy/shell.json`.

```sh
git clone https://github.com/Anuraj-dev/omarchy-spotlight.git \
  ~/.config/omarchy/plugins/raja.spotlight
```

```json
{
  "id": "raja.spotlight"
}
```

Restart the Omarchy Shell to load the plugin. Then bind a key in your Hyprland config. This example uses Alt+Space:

```lua
o.bind("ALT + SPACE", "Spotlight search", { panel = "raja.spotlight" })
```

### Optional tools

The plugin runs without these, but each one switches on a feature.

| Command | Enables |
| --- | --- |
| `qalc` | Calculator and unit or currency conversion, from libqalculate. |
| `fd` | File search with `f` and `/`, and folder scopes. |
| `curl` | Weather, definition and public IP lookups. |
| `file` | The MIME type shown in the file preview. |
| `wl-copy` | Copying results and paths to the clipboard. |
| `nautilus` | Ctrl+Enter to show a file in Files. |
| `systemd-run` and `notify-send` | Timers and their notifications. |
| `ip` | The local address in the `ip` answer. |

The Omarchy Shell is required. The plugin also calls `omarchy-launch-browser`, `omarchy-menu`, `omarchy-system-lock`, `omarchy-capture-screenshot` and `omarchy-capture-screenrecording`, and it opens files with `xdg-open`.

## Development

`Model.js` holds the query, ranking and parsing logic with no QML types, so you can test it with Node.js:

```sh
node test.js
```

The script prints `ok` when every assertion passes. `Spotlight.qml` is the plugin entry point that `manifest.json` declares as the overlay.

## License

MIT. See [LICENSE](LICENSE).
