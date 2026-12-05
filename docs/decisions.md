# Decisions

## Made

| Date | Decision | Why |
|---|---|---|
| 2026-12-05 | Cards carry an optional `id`; Kept assigns missing ids and writes the set back. | Progress must survive edits to the card text and moves between sets. Files from an AI have no ids. |
| 2026-12-05 | Card ids are unique in the whole vault, so log events name only the card. | A card moved to another set keeps its progress. |
| 2026-12-05 | Progress logs are JSON Lines, merged by (`at`, device id, line number). | Every device gets the same order from the same files. A torn last line from sync is skipped. |
| 2026-12-05 | Set-aside return is derived from the log at read time, not written as an event. | No device has to be online at the return time. All devices agree. |
| 2026-12-05 | "6 months" is 6 calendar months in UTC. | Same answer on every device whatever its time zone. |
| 2026-12-05 | The scheduler is FSRS-6. The mapping to Kept is a proposal in `scheduler.md`. | The design grades Again/Hard/Good/Easy and has a memory target, which is FSRS desired retention. |
| 2026-12-05 | Review settings live in `vault.json`. | The design: "Saved in the vault. The iPhone uses the same settings." |
| 2026-12-05 | Library and sidebar group sets by `kind` only: "Vocabulary" and "General". | The format has no language; "English" in the design is sample text. |

## Open: ask the owner before building

- The scheduler mapping in `scheduler.md`: events, levels, Sort, set-aside check, restore, queue.
- How Anki note types, cloze cards, images and audio map to Kept cards.
- Error and empty states. Includes two cards in different set files with the same id (a set file
  copied in Finder): KeptCore does not detect it yet.
- "Include in Review": the owner said "use json and compress it". `vault.json` is the likely home; what
  "compress" means is not clear yet.
- Match keeps "your best time for this set", which needs a place in the vault.
