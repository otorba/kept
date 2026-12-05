# Kept

Native flashcard app. Swift and SwiftUI only. Mac app first (Apple Silicon), iPhone app later.
Minimum versions: macOS 27 and iOS 27. Use the newest APIs.

## Repository

```
Packages/KeptCore  - models, vault files, scheduler, import. No UI.
Packages/KeptUI    - color tokens, type, shared components.
Apps/KeptMac, Apps/KeptiOS
docs/              - format specification, AI prompt, decisions.
docs/design/       - the design export: one .dc.html per screen, light and dark, Mac and iPhone.
```

The file format is specified in `docs/format.md`. Decisions and open questions are in `docs/decisions.md`.
Run the KeptCore tests with `swift test --package-path Packages/KeptCore`. With Command Line Tools only (no Xcode),
SwiftPM does not find the Swift Testing macros; add
`-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`.

## Rules that the screens do not show

- Vault: the user selects a folder. All sets and all progress are plain files in that folder.
  A local cache is allowed only if the app can build it again from the vault.
- Vault layout: `vault.json`, `sets/<name>.json`, `progress/<device>.log`, `media/`, `backups/`.
- Each device appends only to its own progress log. The app merges all logs when it reads them.
  No device writes to the log of another device.
- Set file format "flashcards/1": title, kind (vocabulary or general), cards with front, back, example.
  The import format and the storage format are the same.
- Card levels: New, Learning, Familiar, Mastered.
- "Set aside" is a mark in the progress log, not in the set file. A set-aside card is not in sessions,
  not in Review, and not counted. It comes back one time after 6 months (setting, default on).
- Review takes cards only from sets with "Include in Review".
  Defaults: 40 reviews each day, 10 new cards, 90% memory target.
- A Test does not change the Review schedule.
- Sort results are progress. A Sort can continue on another device.

## Not decided: ask the owner before building

- The scheduling algorithm.
- How Anki note types, cloze cards, images and audio map to Kept cards.
- Error and empty states.

Do not invent screens or features that are not in the design. Ask.
The design is in `docs/design/`; `README.md` there lists each screen. To view it, serve the folder
(`python3 -I -m http.server`) and open a `.dc.html` file.
