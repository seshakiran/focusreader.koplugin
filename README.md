# Focus Reader — timed and adaptive reading

A personal fork of [tvventykeys’ Focus Reader](https://github.com/tvventykeys/focusreader.koplugin), based on **v1.2.0**, with touch-friendly timed advance for KOReader. Original Focus Reader author: **tvventykeys**. The upstream MIT license is retained.

## What this fork adds

- **Automatic advance:** move the focus without pressing a button or tapping each line; turn the page at its end.
- **Text-aware timing:** longer lines receive more time, punctuation adds a small pause, and a new page receives an extra rendering pause. Word mode times individual words.
- **Adaptive pace:** estimate your speed from manual forward page turns and manual focus taps, using the amount of text and the time spent reading. Changes are gradual and bounded.
- **Touch takes control:** tapping a normal forward/back page-turn area pauses the timer and performs that manual move. Menus, text selection, rotation, sleep and closing a book pause it too.
- **Explicit start:** reopening a book or waking the reader never starts automatic reading. No reading settings or tap zones are overwritten.

The upstream Highlight Focus, Spotlight Reading Window, Reading Guide, colors, underlining and custom backgrounds remain available.

## Install

1. Download the installable ZIP from [this fork’s releases](https://github.com/seshakiran/focusreader.koplugin/releases).
2. Fully close KOReader. Back up an existing `focusreader.koplugin` folder if present.
3. Extract **`focusreader.koplugin`** into `<KOReader data directory>/plugins/`. On the originating Viwoods this is `/koreader/plugins/focusreader.koplugin` in USB File Transfer storage.
4. Restart KOReader and open a text-based EPUB or PDF.

Install the folder directly, not a ZIP or another folder containing it. Existing preferences are kept separately in `settings/focusreader.lua`.

## Start timed reading

Open **Tools → Focus Reader → Automatic advance → Start automatic advance**.

The initial target is **200 words/minute**. Choose **Pace** to select 120, 160, 200, 240, 280, 320 or 400 words/minute. Choosing a speed also resets the learned estimate. Start with a comfortable speed and increase it if it suits you.

To pause, tap your normal forward/back reading area or open the menu. Resume through **Start automatic advance**. To remove the focus overlay as well, use **Stop Focus Reader**.

Ordinary touch reading also works without the timer: **Start Focus Reader**, then use the same screen areas that normally turn pages. No physical button, Bluetooth clicker or special gesture is required. Tap navigation must be enabled in KOReader.

## How adaptive timing works

**Learn pace from manual reading** is on by default. It learns from:

- Normal manual forward page turns: page word count divided by dwell time. Samples shorter than 8 seconds, longer than 5 minutes, backward turns and jumps are excluded.
- Manual forward focus taps: newly revealed text divided by dwell time. Samples shorter than 0.7 seconds or longer than 45 seconds are excluded.

Menus and explicit pauses invalidate the current sample. The timer’s own advances never train the estimate. Each accepted sample changes the learned speed by at most 10%, within 80–450 words/minute. The estimate stays on the device and can be reset from the menu. Disable learning to keep a fixed target.

This estimates pace from interaction; it cannot track your eyes, detect comprehension, or guarantee faster reading. While the timer runs, line length changes the delay automatically; changes in your personal pace require manual reading samples. Dense unspaced text and missing text extraction use approximations. Word mode has a minimum dwell time; rendering overhead can also make the effective rate slower than the target.

## Compatibility and verification

Intended for touch-enabled KOReader on Viwoods and Boox, including Tab X C. The timed extension uses KOReader’s scheduler and existing page-turn controller, not device-specific button APIs.

Checks include the upstream logic/reader harness and dedicated timer tests for line/page progression, text-length timing, learning, cancellation, menus, sleep/wake, rotation, selections, document close, end of book, delayed callbacks and rendering errors. A real-plugin integration test verifies that normal page-turn input pauses timed mode and restores the original controller on close.

The files were installed and read back on the originating Viwoods. **Actual timed reading/rendering on Viwoods and Tab X C still needs an on-device check.** Automated mocks do not emulate an e-ink controller. Text-based PDFs require extractable text and geometry; scanned PDFs are unsupported. EPUBs are the best first check. Scroll-mode page timing is excluded from learning.

## Privacy and reading data

No network calls, telemetry, audio or book-text upload. The timer writes only local pacing preferences. It never edits the book or creates saved highlights. Your own KOReader annotations and reading position remain managed by KOReader. The focus highlight is temporary and separate from saved annotations.

## Attribution

Original plugin and reading modes: [tvventykeys/focusreader.koplugin](https://github.com/tvventykeys/focusreader.koplugin), MIT. Timed/adaptive extension maintained in [seshakiran/focusreader.koplugin](https://github.com/seshakiran/focusreader.koplugin). This is a personal fork, not an upstream v1.2.0 release or an official KOReader feature. See [LICENSE](LICENSE).
