# Kept for ChatGPT on Mac

Use a private desktop plugin to find cards, create sets and add words to an existing Kept vault.
The Swift helper runs locally over standard input and output. It does not open a network port.
The helper sends tool results to the calling chat. A search can return card text, and a set
listing includes titles and counts. Use a vault whose contents you are comfortable sharing
with that chat.

## Set up

From the Kept checkout on a Mac with Xcode and the Codex CLI, run these commands.

```sh
Scripts/kept-plugin install
Scripts/kept-plugin demo
```

Open a new desktop chat with local tools available. Select Kept in the plugin picker
and ask it to list your Kept sets. The demo has a single set named Discovery followed
by a random code. Try “Create a Kept set called Weekend with three English travel
expressions and examples.” Then ask “Add check in to Weekend twice and tell me
how many cards you saved.” Look for the returned set name and counts.

Use `Scripts/kept-plugin choose` to connect one existing vault with the native folder
picker. Choose the folder containing `vault.json`. The plugin remembers that selection
separately from Kept. It stays connected to that folder when you switch vaults inside
the app. Use the same command to change it. Running `demo` selects a new test vault.
The plugin reads its current selection on each call.

## What changes

- `list_sets` returns the vault name and each set's title, type, ID and card count.
- `search_cards` returns up to 50 cards containing the query on either side.
- `create_set` creates a vocabulary or general set with at least one card. Enable
  Include in Review in Kept if you want to schedule the new set.
- `add_cards` appends to a set selected by ID. Both write tools skip matching fronts
  regardless of capitalization or extra spaces. Existing definitions are preserved.
  Duplicate titles are rejected on creation.

The tools cannot select another folder, delete or replace cards, or modify progress.
Kept loads the changed sets when browsing. If you use iCloud Drive, the folder
provider syncs the changes to the iPhone. Avoid editing the same set on both devices
while offline.

## Troubleshooting

If Kept is missing, check Plugins for Kept on this Mac, then reopen the desktop app
and try a fresh chat. A local plugin requires a host with local tool access.
If a set changed during an edit, reopen it in Kept and check which words are already
present before retrying. Opening a manually imported set in Kept first lets Kept
assign any missing card IDs.

To stop using the plugin, remove Kept from Plugins or run
`codex plugin remove kept@kept-local`. This leaves your vault in place.
