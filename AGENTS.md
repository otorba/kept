# Kept

Native flashcard app. Swift and SwiftUI only. Apple Silicon Mac and iPhone.
Minimum versions: macOS 27 and iOS 27. Use the newest APIs.

## Workflow

Share a short plan and start work. No formal spec process. Test KeptCore first. Share study and vault logic
between the Mac and iPhone targets. Cover file formats, log merging and scheduling with unit tests.
Document format changes in `docs/format.md` before changing the reader or writer.

Use the light and dark artboards in `docs/design/` for layout, copy and colors. Build native SwiftUI
with system controls, SF Pro, SF Symbols and the semantic colors in KeptUI. Use real vault data for
sample names, counts and dates. The browser runtime and HTML stay in the design folder.
If a mockup looks broken or contradicts a written decision, follow the written decision and ask
about the discrepancy. Ask before adding screens or features outside the design.

## Repository

```
Packages/KeptCore  - models, vault files, scheduler, import. No UI.
Packages/KeptUI    - color tokens, type, shared components.
Apps/KeptMac, Apps/KeptiOS
docs/              - format specification, AI prompt, decisions.
docs/design/       - the design export: one .dc.html per screen, light and dark, Mac and iPhone.
```

Read `docs/decisions.md` for current decisions and open questions, `docs/format.md` for the file format
and `docs/scheduler.md` for the approved FSRS-6 mapping. Keep decisions there as they change.
`docs/design/README.md` lists the screens. To inspect an artboard, serve the design directory with
`python3 -I -m http.server --bind 127.0.0.1` and open its `.dc.html` file.

## Verification

When the owner explicitly requests a push, use `Scripts/release --push` from the repo root after
the relevant feature tests pass. It runs both unit suites, builds the Mac app and iPhone simulator
target, pushes the tested commit, then updates `/Applications/Kept.app` and an available paired iPhone
when native sources change. Plugin-only pushes skip both app installations.
Report the push, Mac update and phone update or skip separately. Never commit personal Xcode signing
overrides. For a missed device update, use `Scripts/release --install` on the already pushed commit.
Use `Scripts/release --check` to validate builds without pushing or installing.

From the repository root, run `swift test --package-path Apps/KeptMac` to build the app with KeptUI
and run the Mac tests. Launch it with `swift run --package-path Apps/KeptMac Kept`.
Build the local release bundle with `make -C Apps/KeptMac app`. It includes an icon rendered from KeptUI.
Run the KeptCore tests with `swift test --package-path Packages/KeptCore`. With Command Line Tools only (no Xcode),
SwiftPM does not find the Swift Testing macros; add
`-Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing`.

The iPhone project shares Swift sources from `Apps/KeptMac/Sources/Kept`.
For shared UI changes, also build the iPhone target from the repository root with Xcode.

```sh
xcodebuild -project Apps/KeptiOS/Kept.xcodeproj -scheme Kept -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath Apps/KeptiOS/DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

For UI regressions, use the shared Kept scheme and the native UI test commands in `README.md`.
Compare the light and dark test attachments with the corresponding artboards.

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
- For the first Mac build, keep Library and New set visible in an empty vault. Use native alerts
  for file errors and block conflicting card IDs across sets.

Ask the owner before implementing any unresolved decision listed in `docs/decisions.md`.
