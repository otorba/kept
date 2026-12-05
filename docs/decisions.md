# Decisions

## Made

| Date | Decision | Why |
|---|---|---|
| 2026-12-05 | Cards carry an optional `id`; Kept assigns missing ids and writes the set back. | Progress must survive edits to the card text and moves between sets. Files from an AI have no ids. |
| 2026-12-05 | Card ids are unique in the whole vault, so log events name only the card. | A card moved to another set keeps its progress. |
| 2026-12-05 | Progress logs are JSON Lines, merged by (`at`, device id, line number). | Every device gets the same order from the same files. A torn last line from sync is skipped. |
| 2026-12-05 | Set-aside return is derived from the log at read time, not written as an event. | No device has to be online at the return time. All devices agree. |
| 2026-12-05 | "6 months" is 6 calendar months in UTC. | Same answer on every device whatever its time zone. |

## Open: ask the owner before building

- The scheduling algorithm. Defines the Review, Test and Sort log events.
- How Anki note types, cloze cards, images and audio map to Kept cards.
- Error and empty states. Includes two cards in different set files with the same id (a set file
  copied in Finder): KeptCore does not detect it yet.
- Where settings live (`vault.json` or the log): "Include in Review", daily limits, memory target,
  set-aside return.
