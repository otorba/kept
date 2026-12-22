# Decisions

## Made

| Date | Decision | Why |
|---|---|---|
| 2026-12-05 | Cards carry an optional `id`; Kept assigns missing ids and writes the set back. | Progress must survive edits to the card text and moves between sets. Files from an AI have no ids. |
| 2026-12-05 | Card ids are unique in the whole vault, so log events name only the card. | A card moved to another set keeps its progress. |
| 2026-12-05 | Progress logs are JSON Lines, merged by (`at`, device id, line number). | Every device gets the same order from the same files. A torn last line from sync is skipped. |
| 2026-12-05 | Set-aside return is derived from the log at read time, not written as an event. | No device has to be online at the return time. All devices agree. |
| 2026-12-05 | "6 months" is 6 calendar months in UTC. | Same answer on every device whatever its time zone. |
| 2026-12-05 | The scheduler is FSRS-6, mapped to Kept as in `scheduler.md` (approved). | The design grades Again/Hard/Good/Easy and has a memory target, which is FSRS desired retention. |
| 2026-12-05 | Review settings live in `vault.json`. | The design: "Saved in the vault. The iPhone uses the same settings." |
| 2026-12-05 | Match best time is a `match` log line per set, see `scheduler.md` section 8. | Owner left it to me. Progress lives in the logs; one line per round is tiny. |
| 2026-12-05 | Library and sidebar group sets by `kind` only: "Vocabulary" and "General". | The format has no language; "English" in the design is sample text. |
| 2026-12-19 | Keep Library and New set visible when empty. Use native Mac alerts for file errors and block conflicting card ids across sets. | Two files with the same card id would share progress. |
| 2026-12-19 | Compress the shared settings payload inside vault.json. | Keep one settings file for both devices. |
| 2026-12-19 | Use fewer choices or pairs on small sets. Fall back to typing for one possible answer and disable actions when no cards qualify. | Make small sets usable. |
| 2026-12-19 | Import basic text-only front/back Anki notes. Report skipped notes. | Defer cloze, media and other note layouts. |
| 2026-12-19 | Introduce new words and adapt Learn and automatic Review to vocabulary level. Require typed recall for Good. | Choosing the right word can mask a later recall miss. Keep FSRS, general cards and explicit study formats unchanged. |
| 2026-12-19 | Remember the open vault on each device. Choosing another vault clears the bookmark. | Mac and iPhone may reach the same folder through different providers and paths. |
| 2026-12-19 | Save a snapshot before removing a set. Restore backups into a separate vault. | Preserve work done since the backup and avoid overwriting another device's progress log. |
| 2026-12-22 | Add Study, a mixed session of up to 20 cards, above the single modes. It picks a random format among those that fit the card's level and recent mistakes. | Owner feedback. Pure chance would ask for recall of unseen words and give hints on known ones. Flashcards needs self-grading and Match needs a group, so both stay separate. |
| 2026-12-22 | "I was correct" follows every typed miss. | Owner feedback. A wrong choice leaves no answer to defend. |
| 2026-12-22 | New and imported sets start in Review. Existing sets and sets made in chat keep their behavior. | Owner feedback was about the checkbox. |
| 2026-12-22 | Answer sounds and spoken terms are on by default, with a switch for each per device. Tones are synthesized. | Owner feedback. Sound is a device preference, like the theme. |
| 2026-12-22 | On Mac the Kept mark is at the left of the sidebar, below the vault name. The artboards show it at the top right of the sidebar. | Owner feedback. |

## Open: ask the owner before building

- Other error and empty states.
- Rich Anki note types, cloze, media and review history.
