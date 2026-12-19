# Kept

Native flashcards for Apple Silicon Macs and iPhone. Requires macOS 27 or iOS 27 or later.

## Mac

Open
`Apps/KeptMac/Package.swift` in Xcode and run the Kept scheme, or use the terminal from the repo root.

```sh
swift run --package-path Apps/KeptMac Kept
```

To build and open a local app bundle with the Kept icon, run the following from the repo root.

```sh
make -C Apps/KeptMac app
open Apps/KeptMac/.build/Kept.app
```

## iPhone

Open `Apps/KeptiOS/Kept.xcodeproj` in Xcode and run the Kept scheme. For a physical
iPhone, select your signing team. To share a vault, choose a synced folder available in
both Finder and Files. The folder provider handles file transfers between devices.

## Vault and cards

Choose an empty folder to create a vault or select the folder containing an existing
`vault.json`. Use **New set** to add cards. Tab moves between fields, Return in the last
field adds a row, and **Done** saves the set. On Mac, click the vault name to
show it in Finder, move the whole folder or open another vault. On iPhone, use **Settings**.

You can also put [flashcards/1 files](docs/format.md) in `sets/`. Kept checks for
changes every four seconds while browsing sets, Library or Review. Refresh pauses
while editing or studying. Kept fills in missing card IDs on disk and stops loading
if two cards share an ID.

Daily backup is on by default. While browsing a nonempty vault, Kept keeps the
latest 14 daily copies of settings, sets and progress in `backups/`. These copies
share the vault's storage and exclude media.

## Import and sort

Open **Import** on Mac or **Settings → Import JSON or text** on iPhone.
Choose a file or paste text, then use **Check** to preview the cards.

- **AI-generated set** accepts the same JSON as a set file. Copy the prompt to
  your preferred assistant and paste the JSON response.
- **CSV or text** accepts a term, definition and optional example separated by
  commas or tabs. You can also paste rows into the set editor.
- **Anki deck** on Mac reads basic text-only notes with two fields named Front
  and Back and a single template. The preview reports skipped notes by reason.
  Media, cloze, markup and review history are excluded. For modern `.apkg` files,
  install `zstd` or export with older Anki compatibility.

**Include in Review** and **Sort after import** are independent. Sort lets you
place cards as new, familiar or set aside. Use Stop before switching devices
so Kept writes the last answer held for Undo.

## Study a set

Choose **Flashcards** for a single pass over active cards in file order. Click the card
or press Space to reveal its answer. Use 1 for Again, 2 for Hard, 3 for Good or 4 for Easy.
The interval shown uses the time the answer was revealed. Each grade goes straight to
this device's progress log. Escape ends a session early.

**Set aside** skips the card until its return date. The **Set aside** tab on the set
lets you restore cards without losing their schedules.

**Learn** and **Automatic** Review introduce new vocabulary in groups of up to five.
Read the word, definition and example, then start practice. New and Learning words move
from choices to typing. Familiar words start with typing. For Mastered words, fill in
the missing term in your saved example when possible, or type it from the definition.

A correct vocabulary choice alone leaves the schedule unchanged.
Recall the word without a miss to earn Good. A miss at either stage earns Again,
even if you get the retry right.
General cards keep their first answer. **Write** lets you correct a grading
mistake before continuing. **Match** records your best time. **Test** scores up to
ten questions. Match and Test leave the Review schedule unchanged.

For small sets Kept offers fewer choices or pairs and switches to typing when
there is only one possible answer. Study actions require eligible cards.

## Daily Review

Turn on **Include in Review** for a set or choose sets in **Review settings**.
The default limits are 40 reviews and 10 new cards per study day, starting at
4 a.m. local time. Short learning steps return when due. The default memory
target is 90%. Shared settings and set membership are compressed in `vault.json`.
See [scheduling](docs/scheduler.md) for grading and six-month checks.

To enable reminders, use the app bundle and allow notifications. While browsing,
Kept schedules reminders for days with work in the next seven days. It refreshes
them after changes and on a new day.

## Tests

```sh
swift test --package-path Packages/KeptCore
swift test --package-path Apps/KeptMac
```

## Native UI tests

The Kept scheme in `Apps/KeptiOS/Kept.xcodeproj` also builds the Mac sources for UI tests.
Select My Mac or an iPhone simulator, then use Product → Test. The Mac test build has its
own bundle identifier. Tests launch the debug app with a new temporary vault on each run
except when checking the welcome screen. They never need your vault or a cloud account.

To run from the repository root, use a simulator name from `xcrun simctl list devices available`.

```sh
xcodebuild -project Apps/KeptiOS/Kept.xcodeproj -scheme Kept -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO test
xcodebuild -project Apps/KeptiOS/Kept.xcodeproj -scheme Kept -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -parallel-testing-enabled NO test
```

XCTest drives the UI in light and dark mode. The test report contains named screenshots for
comparison with the [original artboards](docs/design/README.md). Assertions check navigation,
control positions, labels and interactions. Review the screenshots for colors and typography.
