<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="ezNote icon" />
</p>

<h1 align="center">ezNote</h1>

<p align="center">
  <strong>The notepad that never asks “Save changes?”</strong><br />
  Open a tab, type, quit. Your notes are still there next time.<br />
  Open a Markdown file and it reads like a finished page, while you edit it.
</p>

<p align="center">
  <a href="https://github.com/AvvaMobile/AvvaMobile.ezNote/releases/latest"><strong>Download for macOS</strong></a>
  ·
  <a href="https://avvamobile.github.io/AvvaMobile.ezNote/">Website</a>
  ·
  <a href="https://buymeacoffee.com/muratyilmaz">Buy me a coffee</a>
</p>

<p align="center">
  <img src="docs/images/ezNote.png" alt="ezNote with three note tabs: Groceries, Meeting notes and Ideas" />
</p>

> **Your notes stay yours.** No account, no cloud, no analytics. Every note is a plain `.txt` file in your Documents folder.

## Markdown, formatted while you write

Open any `.md` file and edit it right where you read it. No preview pane, no switching back and forth. Markdown marks appear only on the line you are editing, and the file on disk stays plain Markdown.

<img src="docs/images/markdown.png" alt="A Markdown file in ezNote with headings, bold text, a task list, a table and a quote, all formatted" />

- **Tables you can actually edit.** Click a cell and type; the columns resize as you go. `Tab` moves to the next cell, `Return` adds a row. Right-click to add or delete columns and rows.
- **New tables in one line.** Type `| Drink | Price |` and press `Return`, or right-click and choose *Insert Table*.
- **Tasks and lists.** Tick a checkbox with a click. Lists continue on `Return` and indent with `Tab`.
- **Headings from a menu.** Right-click a line, or select several, and turn them into Heading 1 to 6 or back into text.
- **Code, links and images.** Code blocks are highlighted, `⌘`-click opens a link, and images stored on your Mac show up in place.
- **Raw source any time.** `⌘/` switches between the formatted view and the plain Markdown.

<table>
  <tr>
    <td width="50%"><img src="docs/images/table-menu.png" alt="Right-click menu on a table cell with commands to add and delete columns and rows" /></td>
    <td width="50%"><img src="docs/images/markdown-dark.png" alt="A Markdown file in dark mode with a highlighted code block, a table and a task list" /></td>
  </tr>
  <tr>
    <td align="center">Right-click a table to change it</td>
    <td align="center">Code, lists and tasks in dark mode</td>
  </tr>
</table>

## What it does

- **Every new tab is a note that saves itself.** No file name, no location, no Save button. Each tab is a plain `.txt` file in `~/Documents/ezNote`, written as you type.
- **Quit whenever you like.** ezNote never asks anything when you quit. Reopen it and the same tabs come back in the same order, with the same tab selected.
- **Closing a tab is quick.** An empty note closes silently and its file is removed. A note with text asks once: *Save*, *Delete* or *Cancel*. Delete moves the note to the Trash, so nothing is lost by accident.
- **Save As when a note deserves a real place.** From then on that tab works like a classic editor: a dot marks unsaved changes and `⌘S` writes them. If you quit with unsaved changes, they are kept aside and come back on the next launch; the file itself is only written when you press `⌘S`.
- **Opens any text file.** Notes, Markdown, JSON, source code, config files. Drop them on the window or the Dock icon.
- **Plain text underneath.** UTF-8, line wrapping on, no smart quotes or auto-correct. Paste rich text and you get plain text.
- **Your font, your size.** Pick any font and size in Settings (`⌘,`). Zoom with `⌘+` and `⌘−`.
- **Plays well with other apps.** If a file you have open changes in another app and you have no unsaved edits in that tab, ezNote reloads it.

### One question, only when it counts

ezNote asks something only when you close a tab that still has text in it. Empty tabs just go away, and quitting never asks.

<img src="docs/images/close-prompt.png" alt="ezNote asking “Do you want to save this note?” with Save, Delete and Cancel buttons" />

## Keyboard

| Shortcut | Action |
| --- | --- |
| `⌘T` | New tab |
| `⌘W` | Close tab |
| `⌘O` | Open a text file |
| `⌘S` | Save (asks for a location the first time) |
| `⇧⌘S` | Save As |
| `⌘F` | Find |
| `⌘B` / `⌘I` / `⌘E` | Bold, italic, code (Markdown files) |
| `⌘/` | Show or hide the Markdown source |
| `⌘+` / `⌘−` | Zoom in / out (`⌘=` and, on a Turkish Q keyboard, `⌘*` also zoom in) |
| `⌘,` | Settings |

## Install

Download `ezNote-<version>.dmg` from [Releases](https://github.com/AvvaMobile/AvvaMobile.ezNote/releases/latest), open it and drag ezNote to Applications. The app is signed and notarized by Apple.

Requires macOS 14 Sonoma or later, on Apple silicon or Intel.

## Where your notes live

- Notes: `~/Documents/ezNote`, as plain `.txt` files you can open with any editor.
- App state (open tabs, unsaved changes of saved files): `~/Library/Application Support/ezNote`.

## Privacy

ezNote has no account, no cloud and no analytics. It contains no networking code at all. The only time anything goes online is when you choose *Buy Me a Coffee…* or `⌘`-click a web link; both open in your browser.

## Support the project

ezNote is free and open source. If it saves you time, you can [buy me a coffee](https://buymeacoffee.com/muratyilmaz).

## Development

```sh
swift test                 # unit tests (core logic and the AppKit layer)
scripts/build-app.sh       # build/ezNote.app, ad-hoc signed, for local use
scripts/release.sh         # signed, notarized DMG uploaded to a draft release; see docs/RELEASING.md
```

Swift Package with two targets: `NotepadCore` (tabs, files, session; no UI) and `Notepad` (the AppKit app). No third-party dependencies. Builds and releases happen locally; there is no CI.

ezNote is an independent app by [Avva Mobile](https://avvamobile.com). MIT licensed.
