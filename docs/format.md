# Kept file format

Everything Kept knows lives in one folder, the vault. All files are UTF-8 text. A device may keep a local
cache, but only one it can rebuild from the vault.

```
<vault>/
  vault.json
  sets/<name>.json        one file per set, format "flashcards/1"
  progress/<device>.log   one append-only log per device
  media/
  backups/
```

## vault.json

```json
{ "format": "kept-vault/1" }
```

`format` is required. A reader rejects a vault whose `format` it does not know. The optional
`settings` string is Base64 of UTF-8 JSON compressed with Foundation's `.zlib` algorithm. The
decompressed object has these fields. A vault without `settings` uses these defaults.

```json
{"reviews":40,"newCards":10,"target":90,"mixed":true,"questions":"automatic",
 "included":[],"bringsBack":true,"reminder":false,"minuteOfDay":510,"sorting":[],"dailyBackup":true}
```

`included` and `sorting` hold set file names without extensions. The latter records an import
for which Sort has started, even before the first answer. A completed Sort needs no queue entry
when all cards have a placement. Limits are nonnegative, target is 85, 90 or 95 and questions
are `automatic`, `flashcards` or `typing`. An unreadable settings payload blocks loading and saving.

Statistics can store two optional integers in the same compressed settings object.
`dailyReviewGoal` is a positive number of grades per study day. `weeklyDayGoal`
is 1 through 7 active study days, starting Monday. Omission disables each goal.
They do not change Review limits, scheduling or which events get written.

When enabled, Kept makes one snapshot per local day while the vault is open.
Each `backups/kept-YYYY-MM-DD/` contains `vault.json`, `sets/`, `progress/` and a
`.kept-backup` marker. Rotation keeps 14 completed daily snapshots and ignores unmarked folders.
A confirmed set deletion first saves a separate snapshot with the same contents under
`backups/kept-YYYY-MM-DD-HHmmss-<UUID>/` even when daily backups are disabled. Kept retains
the 14 latest deletion snapshots separately. Removing a set clears its Review membership
and unfinished Sort, and keeps all append-only logs intact.

Recovery validates a staged copy and opens a new `Recovered <date> <suffix>/` vault in the
original folder. It never replaces existing sets or logs. Snapshots exclude media and
must contain regular files in place of symbolic links. The last vault bookmark belongs
to each device and is stored outside the vault.

## Set file: `flashcards/1`

The import format and the storage format are the same. A file written by an AI or by hand is a valid set file.

```json
{
  "format": "flashcards/1",
  "title": "Spanish verbs",
  "kind": "vocabulary",
  "cards": [
    { "id": "k7Q2mX9aP4", "front": "hablar", "back": "to speak", "example": "Hablo español." },
    { "front": "comer", "back": "to eat" }
  ]
}
```

| Field | Required | Rule |
|---|---|---|
| `format` | yes | exactly `"flashcards/1"` |
| `title` | yes | non-empty after trimming whitespace |
| `kind` | yes | `"vocabulary"` or `"general"` |
| `cards` | yes | array, may be empty |
| `cards[].front` | yes | non-empty after trimming whitespace |
| `cards[].back` | yes | non-empty after trimming whitespace |
| `cards[].example` | no | string; an empty string is the same as absent |
| `cards[].alternatives` | no | additional accepted vocabulary terms as an array of strings |
| `cards[].examples` | no | additional example sentences as an array of strings |
| `cards[].id` | no | card id, see below |

The original example stays first. If only examples are supplied, the first becomes the primary example.
Ignore blank and repeated additions after normalizing case and whitespace. Omit empty arrays on write.
Older clients read the original fields but may strip additions when saving, so update all writers together.

Readers ignore fields they do not know. Writers keep the key order above.

### Card ids

Progress refers to cards by id, so a card keeps its progress when its text is edited or it moves to another
set. An id is 1 to 64 characters from `A-Z a-z 0-9 - _` and is unique in the whole vault.

Imported files usually have no ids. When Kept opens a set with cards that have no id, it gives each one a
new random id and writes the file back. A file with two cards that share an id is rejected.
Before writing assigned ids during Library loading, Kept checks all sets. If two files share an id,
loading stops and the error identifies the id and both files. Edits keep the original file name.

## Progress log: `progress/<device>.log`

`<device>` is the device id: 1 to 64 characters from `a-z 0-9 -`. A device creates its id once and
keeps it. It appends only to its own log and never writes the log of another device.

The log is JSON Lines: one event per line, each line ends with `\n`.

```
{"at":"2026-12-05T09:14:03.120Z","card":"k7Q2mX9aP4","type":"aside"}
```

| Field | Rule |
|---|---|
| `at` | time of the event, ISO 8601, UTC, milliseconds |
| `card` | card id for all events except Match |
| `type` | event type, see below |

Event types defined so far:

| `type` | Meaning |
|---|---|
| `match` | completed round with `set` (file name without extension) and `ms` (elapsed milliseconds including penalties) instead of `card` |
| `sort` | initial placement with `result` equal to `new` or `familiar` |
| `aside` | the user set the card aside |
| `restore` | the user brought a set-aside card back with its previous schedule |
| `practice` | diagnostics only. Requires an `attempt`. Never changes scheduling, placement, limits or set-aside state. |
| `review` | the user answered the card; `grade` is 1 Again, 2 Hard, 3 Good, 4 Easy |

```
{"at":"2026-12-05T09:14:03.120Z","card":"k7Q2mX9aP4","type":"review","grade":3}
```

Reviews and automatic return checks may carry an optional `attempt`. Ungraded
recognition, retries, submitted Test questions and completed Match pairs use separate
`practice` lines. Older readers ignore the new fields and event type. A malformed
attempt never invalidates an otherwise valid grade. Example

```json
{"at":"2026-12-05T09:14:03.120Z","card":"abc","type":"practice","attempt":{"mode":"learn","prompt":"choice","outcome":"wrong","ms":1542,"confusedWith":"def"}}
```

- `mode` is flashcards, learn, write, review, test, match, focus or spelling. Focus and spelling use practice lines only.
- `prompt` is selfGrade, choice, trueFalse, typing, cloze or pair.
- `outcome` is correct, wrong, blank, typo, acceptedTypo or overridden.
- Optional `ms` measures elapsed time to first reveal or submission for individual prompts.
  Test allows answering in any order and Match keeps round timing on the match line.
- Optional `confusedWith` identifies another card by ID. Optional `retry` and `hint`
  flag repeated attempts and initial-letter assistance. No typed response text is stored.
  These fields travel with the progress log through sync and backup.

A `review` line without a `grade` from 1 to 4 is skipped. How reviews become a schedule is in
`scheduler.md`. A Match round has a nonnegative integer time. Its best time is the minimum across devices.
A Familiar sort starts the card in review with first-Good stability. New leaves it unscheduled.
A later sort never replaces an existing review schedule.

### Reading and merging

1. Read every `progress/*.log` file. The device id is the file name without `.log`.
2. Skip a line that is not valid JSON, misses a field, or has a `type` the reader does not know. A sync
   tool can leave a half-written last line; skipping it loses nothing that was complete.
3. Order all events by `at`, then by device id, then by line number in the file. The result is the same on
   every device for the same set of files. Device clocks are not trusted to be monotonic, so a reader does
   not assume one file is already sorted.

### Appending

Open the device's own log for append and write one complete line. If the file does not end with `\n`
(an earlier write was cut off), write `\n` first, so the new event does not join the broken line.

## Set aside

A card is set aside when the merged log has an `aside` event for it. A set-aside card is not in sessions,
not in Review and not counted.

It comes back one time, 6 calendar months after its first `aside` event, when the setting
"bring back set-aside cards after 6 months" is on (default on). An `aside` event at or after that return
time sets the card aside again, and that time it does not come back. `aside` events between the first one
and its return time change nothing.

A `restore` line ends the current set-aside period. The next `aside` starts a new period.
Neither action changes the card's FSRS schedule.
