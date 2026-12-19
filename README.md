# Kept

Native flashcards for Apple Silicon Macs running macOS 27 or later. Open
`Apps/KeptMac/Package.swift` in Xcode and run the Kept scheme, or use the terminal from the repo root.

```sh
swift run --package-path Apps/KeptMac Kept
```

To build and open a local app bundle with the Kept icon, run the following from the repo root.

```sh
make -C Apps/KeptMac app
open Apps/KeptMac/.build/Kept.app
```

Choose an empty folder to create a vault or select the folder containing an existing
`vault.json`. Use **New set** to add cards. Tab moves between fields, Return in the last
field adds a row, and **Done** saves the set. Click the vault name to switch folders.

You can also put [flashcards/1 files](docs/format.md) in `sets/` and reopen the vault.
Kept fills in missing card IDs on disk. It stops loading if two cards share an ID.

## Study a set

Choose **Flashcards** for a single pass over active cards in file order. Click the card
or press Space to reveal its answer. Use 1 for Again, 2 for Hard, 3 for Good or 4 for Easy.
The interval shown uses the time the answer was revealed. Each grade goes straight to
this device's progress log. Escape ends a session early.

**Set aside** skips the card until its return date. The **Set aside** tab on the set
lets you restore cards without losing their schedules.

## Tests

```sh
swift test --package-path Packages/KeptCore
swift test --package-path Apps/KeptMac
```
