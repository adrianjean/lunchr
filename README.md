# Lunchr

Opens apps. Nothing else. Ok, with themes, but nothing else.

(Also, no telemetry... literally just opens apps)

Enjoy!

![Lunchr opening, searching and closing in five themes](docs/media/lunchr.gif)

[Full quality video](docs/media/lunchr.mp4)

## Install

Needs macOS 14 or later.

1. Download `Lunchr-<version>.dmg` from [Releases](https://github.com/adrianjean/lunchr/releases/latest).
2. Open it and drag Lunchr to Applications.
3. Start Lunchr, then press ⌥Space.

### Build from source

Needs Xcode 26 or later, opened once to finish its setup.

```sh
git clone https://github.com/adrianjean/lunchr.git
cd lunchr
./build.sh install
```

Lunchr runs in Apple's App Sandbox. To include apps in `~/Applications` or another folder, choose it once in Settings › General › Additional App Locations.

Lunchr looks 4 levels of subfolders deep in each folder. Change it with Settings › General › Scan depth (0 to 10).

To use ⌘Space instead:

1. Turn off System Settings › Keyboard › Keyboard Shortcuts › Spotlight › Show Spotlight search.
2. Click Lunchr Settings › General › Use ⌘Space instead.

## Keys

| Key | |
|---|---|
| ↑ ↓ / Tab | move |
| ↩ | open (and remember it for this search) |
| ⌘↩ | pin it to this search and open |
| ⌘H | hide the app from results (Settings › Hidden brings it back) |
| ⌘, | Settings |
| esc | close |

Right-click a result to pin, unpin, show it in Finder or hide it.

## Order

1. Pinned for this search
2. Last picked for this search
3. Full name typed
4. Pinned or picked for a longer or shorter version of this search (2+ letters)
5. Match: start of name, start of a word, initials, middle of a word. Most used first inside each.

Loose matches only show when nothing better does.

## Themes

![The Naked theme: the screen darkens and a glow traces the search](docs/media/naked.gif)

| | |
|---|---|
| ![Graphite](docs/media/graphite.png) Graphite | ![Paper](docs/media/paper.png) Paper |
| ![Clear Glass](docs/media/clear.png) Clear Glass | ![Midnight](docs/media/midnight.png) Midnight |
| ![Ember](docs/media/ember.png) Ember | ![Meadow](docs/media/meadow.png) Meadow |
| ![Console](docs/media/console.png) Console | ![Naked](docs/media/naked.png) Naked: no panel, only a darkened screen |

![Theme editor with the launcher beside it](docs/media/settings.png)

Settings › Themes: edit colors, transparency, blur, darkening, font, sizes, position, glow and animation speed with the launcher beside it. Saved as you go. Restore Original brings a built-in back; Duplicate makes your own.

Or put a `.json` in the themes folder (Settings › Themes › Open Themes Folder; it's `~/Library/Containers/ca.axonz.lunchr/Data/Library/Application Support/Lunchr/Themes`). Changes show on save. Every field is optional:

| Field | Values |
|---|---|
| `name`, `dark` | text, true/false |
| `background`, `text`, `secondaryText`, `accent`, `selection`, `selectedText`, `border` | `#RRGGBB` or `#RRGGBBAA` |
| `opacity` | 0 (only blur) to 1 (solid) |
| `blur` | `none` `soft` `frosted` `heavy` `glass` (glass needs macOS 26) |
| `dim`, `dimColor` | how much the screen darkens, 0 to 1, and `#RRGGBB` |
| `font` | `system` `rounded` `mono` `serif` or a font family |
| `cornerRadius`, `querySize`, `rowSize`, `iconSize`, `width` | points |
| `animationSpeed` | 0.25 to 3 (1 is normal, 2 twice as fast) |
| `position` | `top` `upper` (default) `center` `bottom` |
| `glow`, `glowColor` | glow around the border as it opens, true/false (default true), and `#RRGGBB` (default: the `accent`, or white on light themes) |

A file named after a built-in (`graphite.json`) replaces it.

## Reveal

Settings › General › Reveal: Off or Pop (default). Whether it glows, and in what colour, is part of each theme (`glow`, `glowColor`). With Reduce Motion on it only fades.

Darkening the screen is part of each theme (`dim`, `dimColor`; only Naked darkens). It covers the screen the launcher opens on, menu bar and Dock included.

## License

[PolyForm Noncommercial 1.0.0](LICENSE.md): use, copy and change it for any noncommercial purpose, and keep the copyright notice with every copy. No commercial use.
