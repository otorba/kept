# Kept

Native flashcards for Apple Silicon Macs running macOS 27 or later. Open
`Apps/KeptMac/Package.swift` in Xcode and run the Kept scheme, or use the terminal from the repo root.

```sh
swift run --package-path Apps/KeptMac Kept
```

Choose an empty folder to create a vault or select the folder containing an existing
`vault.json`. Use **New set** to add cards. Tab moves between fields, Return in the last
field adds a row, and **Done** saves the set. Click the vault name to switch folders.

You can also put [flashcards/1 files](docs/format.md) in `sets/` and reopen the vault.
Kept fills in missing card IDs on disk. It stops loading if two cards share an ID.

## Tests

```sh
swift test --package-path Packages/KeptCore
swift test --package-path Apps/KeptMac
```
