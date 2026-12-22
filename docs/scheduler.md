# Scheduler

The algorithm is FSRS-6. The owner approved this mapping on 2026-12-05.

## 1. The log stores answers, not state

A review event records what the user answered. Each device rebuilds every card's FSRS state by replaying the
merged log (see `format.md`, "Reading and merging"). All devices get the same state from the same files, and
nothing in the log goes stale when the memory target changes.

```
{"at":"2026-12-05T09:14:03.120Z","card":"k7Q2mX9aP4","type":"review","grade":3}
```

`grade` is 1 Again, 2 Hard, 3 Good, 4 Easy.

FSRS adds random "fuzz" to intervals so cards learned together spread out. Replay must be deterministic, so
the fuzz is seeded from the card id and the event's `at`.

## 2. Parameters

- FSRS-6 default weights. No per-user optimization for now.
- Memory target from the settings (85, 90 or 95%, default 90) is FSRS desired retention.
- Learning steps 1 min and 10 min. Relearning step 10 min. Fixed, not in settings: the design has no
  setting for them.
- A day starts at 04:00 local time, as in Anki, so a session after midnight still counts for the evening.

## 3. Which answers are reviews

| Mode | Review event |
|---|---|
| Flashcards | the grade the user taps |
| Learn and automatic Review, vocabulary | A correct choice leads to typing without a grade. The first miss (choice or typing) gives Again. A correct typed answer with no prior miss gives Good. Retries never change this grade. Leaving after a correct choice alone leaves the schedule unchanged. |
| Learn and automatic Review, general | The first answer to each card in a session gives Good if correct and Again otherwise. Later rounds are practice only. |
| Study, both kinds | As Learn for vocabulary. Choice, true or false and dictation never give Good. Dictation never gives Again either. |
| Write | the first answer to each card in a session: correct = Good, wrong or "I do not know" = Again. |
| Match, Test, Focus practice, Spelling | Practice only. These attempts leave the schedule unchanged. |

After a typed miss in any mode, "I was correct" accepts the answer before it is written, so Again becomes Good.

Study takes up to 20 active cards from the set: due cards and six-month checks by due date, unresolved misses by
count, new cards in file order, then the next due. It picks a random format that fits the card.

| Card | First question | Recall |
|---|---|---|
| Unresolved spelling miss | dictation | definition or example |
| New or Learning | choice or true/false | definition or example |
| Familiar | none | definition or example |
| Mastered | none | example when usable |

Two mix-ups still show both words together. General cards have no example recall or dictation. Study writes
`learn` attempts, and `spelling` for dictation, so older readers need no change.

Vocabulary in Learn and automatic Review uses the existing levels on both devices.

- Before each group of five first-round questions, show only the new vocabulary in that group
  with its definition and optional example. A preview never writes progress or consumes a slot.
  An ungraded word remains new when the session ends.
- New and Learning words start with choices where possible, then require typing in a later round.
  Familiar words go straight to typing. Mastered words use the saved example with the term
  blanked out, plus the definition. Fall back to the definition if no usable sentence exists.
- A six-month vocabulary check starts with typing from the definition, without a preview.
- Once a typed answer is missed, retries use the definition. After two misses on a word in
  the session, typed retries show its initial letter if it starts with a letter and has another.
  Only the graded attempt counts in the Review summary. Progress files still contain ordinary FSRS grades.

Practice uses the merged logs from all devices. A first miss, Hard or accepted typo
adds a word to Focus. A successful independent typed recall or successful self-grade
clears it. Hints and retries do neither. Focus selects up to ten active words in the
set by unresolved miss count, then latest miss. Spelling prioritizes spelling errors.
Dictating a word gives away the answer, so a correct spelling clears its spelling
priority and leaves meaning practice intact.

After one mix-up, Focus can present the two terms together. After two, Learn and
automatic Review do the same for New or Learning words when both are in the session.
The terms must have distinct answers and definitions. The usual typing step still
follows a correct choice. For Mastered words, start at a random example and try
each sentence until one can hide the term or an accepted alternative.

## 4. Levels

| Level | Rule |
|---|---|
| New | no review event |
| Learning | in learning or relearning steps |
| Familiar | in review, stability under 21 days |
| Mastered | in review, stability 21 days or more (Anki's "mature") |

## 5. Sort

| Answer | Event | Result |
|---|---|---|
| New to me | `{"type":"sort","result":"new"}` | stays New |
| I know it a little | `{"type":"sort","result":"familiar"}` | starts in review with FSRS's first-Good stability (about 2.3 days), so it is Familiar |
| I know it well | `aside` | set aside |

Sort continues on any device: it resumes at the first card of the set with no `sort` or `aside` event.
"Undo the last card" works because the app holds the last answer in memory and writes it only when the next
card is answered or the user stops. The log stays append-only and needs no undo event. If the app quits
during a sort, the one held answer is lost.

## 6. Set-aside check and restore

- The 6-month check shows the card once. Correct writes `aside`, which by the existing rule sets the card
  aside for good. Wrong writes a review with grade 1, which puts the card in relearning (Learning).
- The "Restore" button on the Set aside screen writes `{"type":"restore"}`. The card returns with the FSRS
  state it had before it was set aside.

## 7. Review queue

- Due cards: in review, due before the next 04:00. At most "Reviews each day" (default 40).
- Learning and relearning steps appear at their exact due time. Repeating a card on the same study day
  uses no additional daily slot.
- New cards: at most "New cards each day" (default 10), from sets in Review, in set file order.
- Order "Sets are mixed" shuffles the queue with a seed from the date; "Set by set" keeps the sets apart.

## 8. Match best time

Match writes one line when a round is complete, with the set file name instead of a card:

```
{"at":"2026-12-05T09:14:03.120Z","set":"phrasal-verbs-work","type":"match","ms":24000}
```

"Your best time for this set" is the smallest `ms` for the set in the merged log. Renaming the set file changes
the key for its best time, Review membership and unfinished Sort.
