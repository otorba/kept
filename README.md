# Kept

Native flashcards for Apple Silicon Macs and iPhone. Requires macOS 27 or iOS 27 or later.

## Mac

Open the installed app at `/Applications/Kept.app`. For development, open
`Apps/KeptMac/Package.swift` in Xcode and run the Kept scheme, or use the terminal from the repo root.

```sh
swift run --package-path Apps/KeptMac Kept
```

To build a development bundle with the Kept icon, run this from the repo root.

```sh
make -C Apps/KeptMac app
```

## iPhone

Open `Apps/KeptiOS/Kept.xcodeproj` in Xcode and run the Kept scheme. For a physical
iPhone, put your signing settings in `Apps/KeptiOS/Local.xcconfig`, which Git ignores:

```
DEVELOPMENT_TEAM = <team ID>
PRODUCT_BUNDLE_IDENTIFIER[sdk=iphoneos*] = <your bundle ID>
```

Selecting a team in Xcode writes it to the tracked project file instead.
Xcode places development apps in build folders
ending in `.noindex` so Spotlight only shows the installed Mac release.
The Kept scheme also removes the Mac development build from Launch Services after building.
To share a vault, choose a synced folder available in both Finder and Files. The folder
provider handles file transfers between devices.
After changing the shared Kept mark, run `make -C Apps/KeptMac iphone-icon` to
regenerate the opaque 1024-pixel icon in the iPhone asset catalog.

## Update personal builds after a push

On the development Mac, run `Scripts/release --push` from the repository root when
you want to publish the current commit to the same branch on `origin`. The command
tests KeptCore, KeptMac and KeptMCP, verifies the Mac bundle and builds for the iPhone simulator
before pushing. It builds from a temporary copy of the commit, so local edits stay
out of the release. Both apps use the commit count as the build number.

After a successful push, the command updates an installed, enabled Kept plugin. Open
a new chat to use the updated tools. When Mac, iPhone and shared package sources are
unchanged from the previous remote revision, it skips both app installations. The
iPhone renewal schedule continues using the last installed build.

When native code changes, the command installs or updates `/Applications/Kept.app` in place.
Quit and reopen Kept to use the new version if it was running. Other copies of the
app stay untouched. An ordinary `git push` has no installation step.

For iPhone updates, first install Kept once from Xcode with your Personal Team and a
unique bundle identifier. Keep Developer Mode enabled. Connect and unlock the phone
before the push and finish any edits or study session. The command uses the signing
settings from your local Xcode project. It skips the phone if it can't identify one
connected iPhone with the matching app. A signing or installation failure leaves
the push and Mac update in place.

- `Scripts/release --install` retries the update without another push. HEAD must match
  the local tracking ref for the current branch on `origin`.
- `Scripts/release --check` runs the tests and builds without pushing or installing.
  The signed iPhone build needs an available phone and valid signing setup.
- `Scripts/test-release` exercises the release workflow with simulated Git and
  device responses in a temporary repository.

### Renew the free iPhone build

[Personal Team profiles](https://developer.apple.com/help/account/basics/about-your-developer-account)
expire seven days after Apple issues them. A rebuild can reuse the same profile.
After installing a phone build, the release command records its Git revision,
build number, device, signing details and expiry in the ignored `.build/iphone/`
folder. Keep that folder private. A manual Xcode install can make this record stale.

Run `Scripts/release --renew` daily from the development Mac. The owner's Mac has
a local Codex schedule for this. A new checkout needs its own schedule and an
initial install through the release command. The check exits early until 48 hours
before expiry. When due, it needs the Mac awake, Xcode signed in, and the paired
iPhone unlocked and reachable over Wi-Fi or USB with Developer Mode enabled.

Renewal rebuilds the recorded revision for that phone only. It sets aside the
[cached profile](https://developer.apple.com/help/account/provisioning-profiles/edit-download-or-delete-profiles/)
only when its contents match the last installed profile. It keeps a backup in
`.build/iphone/` and restores a missing cache entry on failure. Installation
requires a later, valid expiry. If the device is unavailable or Apple returns
the same expiry, retry with `Scripts/release --renew`. A missed renewal can
temporarily prevent Kept from opening. Leave the app installed for the retry.

## Private ChatGPT plugin for Mac

[Connect Kept to a local desktop chat](Apps/KeptMCP/Plugin/README.md) to create sets,
edit cards, manage Review membership, check for similar vocabulary, practice weak words and get weekly reports in the selected vault. Run the server tests with
`swift test -c release --package-path Apps/KeptMCP`. The Swift MCP SDK is a dependency
of the separate Mac helper only.

## Vault and cards

Choose an empty folder to create a vault or select the folder containing an existing
`vault.json`. Use **New set** to add cards. Tab moves between fields, Return in the last
field adds a row, and **Done** saves the set. On Mac, click the vault name to
show it in Finder, move the whole folder or open another vault. On iPhone, use **Settings**.

Kept reopens the last vault on this device when you launch it. Choose **Open another vault**
in **Vault** on Mac or **Settings** on iPhone to forget that folder and return to Welcome.
If the remembered folder is unavailable, Kept retries every four seconds. You can
choose another folder while it waits.

You can also put [flashcards/1 files](docs/format.md) in `sets/`. Kept checks for
changes every four seconds while browsing sets, Library or Review. Refresh pauses
while editing or studying. Kept fills in missing card IDs on disk and stops loading
if two cards share an ID.

### Using a vault on two devices

Keep the vault downloaded on both devices for offline study. Each device appends
grades to its own file. Once the folder provider transfers both logs, Kept replays
them in the same order on both devices. If the folder becomes unreadable while
browsing, Kept keeps the last view and pauses changes until it reconnects. If a
grade cannot be saved, retry the same answer when the folder is available.

Kept checks for edits on disk before replacing sets or settings. If another edit
has arrived, keep a copy of your draft text and reopen the editor to apply it to
the latest version. Two offline devices cannot see each other's pending edits.
Avoid editing the same set or settings on both until sync finishes. If iCloud
reports conflicting versions, resolve them in the provider before continuing.

## Delete a set or recover a backup

Open a set, choose **Edit set**, then select the trash icon in the header. Check
the set name before confirming **Delete**. This removes the set on all synced
devices, including its Review membership and unfinished Sort. Study logs stay
intact. Kept saves a copy of the vault before deletion, even when daily backups
are off. The copy includes saved changes only.

Open **Vault → Backups** on Mac or **Settings → Backups** on iPhone.
Choose a daily copy or a **Before deletion** entry, then select **Restore copy**.
Kept opens a separate vault named `Recovered <date> <suffix>` inside the original
folder. It contains the settings, sets and progress from that snapshot. Newer
changes stay in the original vault. To continue in the recovered copy on another
device, choose **Open another vault** there and select the recovered folder.

If Kept can access the folder but the vault fails to load, it offers available
backups after the error. Select the original vault folder when opening it.
Kept protects marked snapshots from direct editing.

Daily backup is on by default and runs while browsing a nonempty vault. Kept retains
up to 14 daily and 14 pre-deletion snapshots separately in `backups/`. They share
the vault's storage and exclude media. Keep a separate copy to protect against
losing the entire folder.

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

Choose **Study** for a mixed session of up to 20 cards. Due cards come first, then recent misses,
new cards and the next ones due. Kept picks each question from what it knows about the card.

- New and Learning cards start with a choice or a true or false question, then ask for the term from memory.
- Familiar and Mastered cards go straight to recall, from the definition or a sentence with a gap.
- A word you misspelled before starts with dictation. Two words you mixed up twice appear together.

The other modes stay under **Choose one mode**. Press Space or Return to continue after an answer.
If you typed a right answer that Kept did not accept, choose **I was correct**.
Kept plays a sound for each answer and at the end of a session, and reads the vocabulary term aloud.
Turn either off in **Kept → Settings** on Mac or **Settings → Sound** on iPhone. Each device keeps its own choice.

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
General cards keep their first answer. **Match** records your best time. **Test** scores up to
ten questions. Match and Test leave the Review schedule unchanged.

For small sets Kept offers fewer choices or pairs and switches to typing when
there is only one possible answer. Study actions require eligible cards.

### Vocabulary tools

In **Edit set**, open **More answers and examples** on a word. Add another accepted
answer such as “postpone” for “put off”, or add sentences for practice. Search finds
those answers and sentences. Write accepts minor typos unless you entered an actual
answer for another card. When you save a term that already appears in another vocabulary
set, Kept shows the set name. Choose **Save anyway** for a separate meaning.

Use the speaker button to hear the full term with the system US English voice.
**Spelling** asks for exactly what you heard, ignoring case and extra spaces.
**Focus practice** appears when you have unresolved mistakes in the set. It picks
up to ten active words and may ask you to distinguish two words before typing.
Both exercises save practice history and leave Review dates unchanged.

## Statistics

Open **Statistics** in the Mac sidebar or iPhone tab bar. Select four or twelve weeks.
Kept reads the merged progress logs locally. Study days start at 4 am local time.

- Select a day in **Activity** to see its reviews, practice answers, matches and sorts.
- **Vocabulary growth** counts distinct active terms from their first grade, including
  earlier study as the starting balance. A first grade records exposure. Mastery is tracked separately.
- **Retention** compares the chosen period with the preceding period of equal length.
  Each card contributes its first grade on each day after its first graded day.
  Hard, Good and Easy count as remembered. An empty sample shows no rate.
- **Recognition and recall** compares choices and true/false answers with typed answers
  and fill-in-the-blank questions. It excludes retries, hints, dictation and self-grading.
  Accepted typos and manual overrides do not count as exact answers.
- **Frequently forgotten words** ranks active vocabulary by misses, then Hard grades.
  Open a word here or in **Word history** for its attempts and levels. **Practice this word**
  starts an unscheduled Focus session. Set-aside words remain available for history only.

**Edit goals** sets independent targets for grades per day and active days per week.
Weeks start Monday at 4 am. Goals are optional, sync with the vault and leave Review limits unchanged.
If another device changes the settings while you edit goals, Kept blocks the stale save.
Cancel and reopen the editor after the vault refreshes.

## Daily Review

New and imported sets are in Review by default. Change **Include in Review** for a set or choose sets in **Review settings**.
The default limits are 40 reviews and 10 new cards per study day, starting at
4 a.m. local time. Short learning steps return when due. The default memory
target is 90%. Shared settings and set membership are compressed in `vault.json`.
See [scheduling](docs/scheduler.md) for grading and six-month checks.

To enable reminders, use the app bundle and allow notifications. While browsing,
Kept schedules reminders for days with work in the next seven days. It refreshes
them after changes and on a new day. Disabling reminders or closing the vault
cancels its pending requests. Failed backups and scheduling attempts retry
independently while browsing. An incomplete daily backup is left in place for
the folder provider to finish syncing.

## Tests

```sh
swift test --package-path Packages/KeptCore
swift test --package-path Apps/KeptMac
```

## Native UI tests

The Kept scheme in `Apps/KeptiOS/Kept.xcodeproj` also builds the Mac sources for UI tests.
Select My Mac or an iPhone simulator, then use Product → Test. The Mac test build has its
own bundle identifier. Tests use temporary vaults and isolated bookmark keys, including
across relaunches. They never need your vault or a cloud account.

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

To check real notification delivery separately, add both arguments below before
`test` in either command. Use the development build with a disposable vault.
Allow notifications on the Mac when prompted. On the simulator the test accepts
the permission dialog. It waits for the next scheduled minute, checks foreground
delivery, turns reminders off and checks that no Review requests remain.

```sh
'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG KEPT_NOTIFICATION_TESTS' \
  -only-testing:KeptUITests/KeptUITests/testReminderDeliveryAndCancellation
```
