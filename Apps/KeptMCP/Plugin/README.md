# Kept for ChatGPT on Mac

Use a private desktop plugin to practice vocabulary, analyze progress, create sets and add words to an existing Kept vault.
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

## Study with Kept

Try “Use my Kept words in a short story and quiz me without highlighting them,”
“Which words do I recognize but struggle to type?” or “Compare my last two weeks
and plan tomorrow’s practice.” Tutoring stays in the chat. Ask explicitly to save cards.

Reports are computed locally from the selected vault when requested. Chat receives
the requested results, including word text for word lists, confusion pairs, searches
and individual histories. No full progress log or device IDs are returned. The plugin
cannot grade cards. Both desktop and iPhone study sessions contribute once their
logs reach this vault.

- `get_learning_summary` counts active cards by level and distinct normalized vocabulary fronts.
- `get_weak_words` ranks active vocabulary by recent misses, then Hard grades. Misses include
  Again and incorrect first attempts on tests. `get_mastered_words` uses Kept’s FSRS level.
- `get_card_history` takes one `card_id` from search and returns recent events with the level after each.
- `get_study_activity` reports daily totals, active days and the streak through today in the selected window.
- `get_retention_stats` compares consecutive windows. Each card contributes at most one grade
  per study day after its first graded day. Hard counts as remembered. This is observed
  graded recall, which can include self-assessment. Missing samples return a null rate.
- `get_review_forecast` uses the in-app seven-day Review plan. Day one reflects limits and
  available cards now. Later counts include already scheduled reviews before limits.
- `get_practice_diagnostics` compares recognition and production, strict correctness, response
  times, spelling and possible mix-ups. The spelling drill has its own mode and is
  excluded from production. Retries and hints are counted separately.
  Timing includes pauses. Test and Match have no individual response times. Older
  grades still count for retention but cannot supply missing diagnostics.

Study days start at 4 a.m. on the Mac. Time-based reports accept `days` from 1 to 365
(default 30), except the fixed forecast. Word lists, histories and diagnostics accept
`limit` from 1 to 50 (default 10). Set-aside cards stay out of recommendations.
Kept saves answer categories and related card IDs in synced logs and backups.
Raw typed responses stay in the study session.

## Set tools

- `list_sets` returns the vault name and each set's title, type, ID and card count.
- `search_cards` returns up to 50 cards matching a term, definition, alternative answer or example.
- `create_set` creates a vocabulary or general set with at least one card. Enable
  Include in Review in Kept if you want to schedule the new set.
- `add_cards` appends to a set selected by ID. Both write tools skip matching fronts
  regardless of capitalization or extra spaces. Existing definitions are preserved.
  Duplicate titles are rejected on creation. A matching vocabulary term in another
  set stops the save. Only retry with `allow_repeated_terms` after confirming the repeat.

Vocabulary cards accept an `alternatives` list of additional answers and an `examples`
list of extra sentences alongside the first `example`. Update the Mac app, phone and
plugin together before editing these cards. Older writers can discard these fields.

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
