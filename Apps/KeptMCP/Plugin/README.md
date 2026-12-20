# Kept for ChatGPT on Mac

Use a private desktop plugin to practice vocabulary, analyze progress, create sets, add or edit cards and manage Review membership in an existing Kept vault.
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

- `get_weekly_report` compares the last seven study days including today with the preceding seven for retention. It returns activity, new terms, recall and recognition, goal progress, a forecast and up to five practice prompts. Weekly goals start Monday at 4 am. Ask for the report in chat whenever you want it.
- `generate_exercises` selects active words with unresolved mistakes in the requested period. Practice confusion pairs, spelling, missing terms or recall from definitions. Chat receives an answer key. Ask it to present one prompt at a time.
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
- `find_similar_cards` checks a proposed front, optional definition and up to ten related terms against saved vocabulary. It returns up to ten candidates with reasons. Local English language models supplement matching saved answers, definitions and supplied synonyms when available. Similar meaning is a suggestion and never triggers a merge.
- `create_set` creates a vocabulary or general set with at least one card. Pass `include_in_review: true` to opt in. If the set saves but the settings change concurrently, the result includes `review_error`. Check membership with `list_sets` and retry only the membership change.
- `set_review_membership` takes the set ID and a boolean `include_in_review`.
- `update_card` takes the set ID, card ID and revision from search plus a `changes` object containing only fields to edit. Edits preserve card IDs and history. Lists replace the specified field. A changed card requires a fresh lookup.
- `add_cards` appends to a set selected by ID. Creation and append skip matching fronts
  regardless of capitalization or extra spaces. Existing definitions are preserved.
  Duplicate titles are rejected on creation. A matching vocabulary term in another
  set stops the save. Only retry with `allow_repeated_terms` after confirming the repeat.

Vocabulary cards accept an `alternatives` list of additional answers and an `examples`
list of extra sentences alongside the first `example`. Update the Mac app, phone and
plugin together before editing these cards. Older writers can discard these fields.

The tools cannot select another folder, delete cards, or modify progress. Card edits and Review membership can change what you study next.
Kept loads the changed sets when browsing. If you use iCloud Drive, the folder
provider syncs the changes to the iPhone. Avoid editing the same set on both devices
while offline.

After a push, the release script updates an enabled local plugin from the tested commit. A new chat picks up the changes. The selected vault stays the same. Plugin-only pushes leave the installed apps and signing renewal record in place.

## Troubleshooting

If Kept is missing, check Plugins for Kept on this Mac, then reopen the desktop app
and try a fresh chat. A local plugin requires a host with local tool access.
If a set changed during an edit, reopen it in Kept and check which words are already
present before retrying. Opening a manually imported set in Kept first lets Kept
assign any missing card IDs.

To stop using the plugin, remove Kept from Plugins or run
`codex plugin remove kept@kept-local`. This leaves your vault in place.
