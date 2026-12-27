# How a bug looks on GitHub

One issue per bug in the private bugs repository. The phone (`Packages/MothCore/Sources/MothCore/GitHub.swift`) and the agents' tool (`tools/moth.py`) both read and write it, so a change here is a change in both.

## The issue

**Title**: the bug's title, 40 characters at most (`Title.longest`), never cut with "…". `Untitled bug` when he said nothing and nobody named it yet; Moth then treats the bug as having no title.

**Labels**: `app:<name>` and one of `sent`, `fixing`, `fixed`. Without one of those the video isn't there yet. Closed means done. Closed as *not planned* means he deleted it, and Moth no longer shows it.

**Body**, parts with an empty line between them:

```text
<!-- moth {"again":12,"duration":14,"localID":"…","place":"Albums","quote":"It’s just blank","recordedAt":"2026-12-26T19:04:00Z","titleBy":"phone"} -->

> It’s just blank

- App: delune 0.1.0 (57)
- Screen: Albums
…
```

The hidden line is always first and always one line.

| Key | What |
|---|---|
| `localID`, `duration`, `recordedAt` | always there |
| `quote` | his words, the ones shown under the title. Issues from before titles lack it: there the issue's title is the quote |
| `titleBy` | `phone`, `agent` or `him`. **Never change a title that is `him`** |
| `place` | the app's screen it broke on, only when known |
| `again` | the issue this one records again, after Still broken |

Inside that line the characters `<` `>` `@` `#` `&` `[` are written as `\u003c`, `\u003e`, `\u0040`, `\u0023`, `\u0026`, `\u005b`. Any JSON reader gives them back. Whoever rewrites the line must write them that way again: otherwise recorded text could end the comment, or mention somebody.

To rename a bug, change the issue's title and `titleBy` in one call, keep every other key, and leave the rest of the body as it is.

## What agents say

A comment with one block:

````text
```moth-fix
{"cause": "The server lost the disc number.", "summary": "Albums load again.", "pullRequest": "https://github.com/…/pull/9", "build": "58", "after": "after/14.png", "before": 9}
```
````

Every key can be missing, null or empty, but at least one of `summary`, `cause` and `before` says something. Moth puts all notes on an issue together: a later one only replaces what it fills in. `before` is the number of an older bug with the same cause or on the same spot.

## The release

`bug-<issue number>` holds `video.mp4` and `recording.json` (`Tests/MothCoreTests/Fixtures/recording.json` is an example). An issue made from that recording is beside it, in `Fixtures/issue.md`. `recording.json` keeps the title the bug was sent with. The issue is the truth.
