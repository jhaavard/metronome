# Tempo: where it stands (2026-12-26)

A snapshot for picking the work up in a new session. Read this first, then
the section of `README.md` you're changing (every feature and key, as the
user reads them). There is no `CLAUDE.md`; the rules are below.

## What it is

A practice metronome with tempo ramps, for one user so far, made to fit
Omarchy. C++17, Qt 6 Quick (Material), CMake, one binary, installed to
`~/.local`. English only. GitHub: `jhaavard/metronome`, branch `main`, tag
`v0.1.0` (2026-12-14); `main` is well ahead of the tag.

On 2026-12-15 the user said: no more features for the time being. Since then
they have only asked for changes to the views, and to cut them down to six.

## Latest changes

2026-12-26, the controls, all asked for by the user:

- **Ramp settings** are columns under the ramp's line (Step, Every or Over,
  Then, Left), each value set by scrolling over it (`src/ui/RampSettings.qml`).
  A first try as one underlined sentence was "ugly".
- **The pointer hides** while scrolling a value (`WheelArea`), until the mouse
  moves more than 4 px.
- **Two theme colours:** the accent for what is live or chosen, and
  `theme.heading` for headings, picked for each theme and never red.
- **Roomier window:** designed at 380 × 500; the gaps close up in a smaller one
  (`Style.air`). The user's Hyprland rule opens it at that size.
- **Volume** is a speaker icon whose waves fill in.

2026-12-18: Heartbeat keeps its line on restart, the Tunnel's frames fade in,
the number tape fits the small window, and Count, Jelly, Jumble and Polygon
were removed (they are in git at `cc746a6`).

## What it does today

- **Tempo:** Constant, Gradual or Stepwise, by bars or time; at the ramp's end
  hold, loop or stop. Tap tempo, 1–6 clicks a beat, accented and silent beats,
  gap bars.
- **Practice timer** (C): counts only while playing, then stops and rings a bell.
- **Six views** (V, or the settings): Bounce, Drops, Heartbeat, Popcorn,
  Tunnel, Zen (nothing but the tempo, beats and controls).
- **Panels:** presets (P, nine slots), settings (S), help (H), laid out as in
  the small window at every size.
- **Look:** follows the Omarchy theme live, kept legible in every one; glass (G).
- **Sound:** follows the default output; visual sync is kept for each output.

## How it's built

- `src/backend.{h,cpp}`: state, settings, presets, timer, and the audio.
  `ClickAudioGenerator` places clicks by counting samples in `QAudioSink`'s callback;
  `BeatClock` is the tempo and ramp logic, tested on its own.
- `src/Main.qml` is the window; `src/ui/` its parts and panels; `src/views/` one
  file a view, found by file name (README, "Adding a view").
- `src/scene/`: `Scene` is all a view knows of the app. `BeatTimeline` steers a
  position onto the clicks, `Clock` ticks once a frame. `CountTape` and
  `TapePiece` are the number tape that Bounce and Popcorn share.
- `src/waterline` is Drops' water, `src/glyphs` finds where the Bounce's ball
  meets a digit's ink, `src/theme` the palette and contrast.
- `tests/tempo_tests.cpp`: 46 tests, about 15 s. One drives the real window and
  fails on any QML warning. CI runs them on every push.

## Worth knowing

- **Even motion.** Clicks reach QML 5–40 ms late, because the output plays in
  chunks. So the tape runs `steady`: at the tempo's own pace, pulled a tenth
  of the way back to the clicks each beat. `Clock` moves by the smoothed frame
  time. Undoing either brings the stutter back. Views that land on a beat
  don't use `steady`.
- **Shaders don't run in the offscreen tests.** A broken `heartbeat.frag`
  passes them, so look at it on the real display.
- **CPU** (2026-12-15, the desktop): 0.7% of a core for Zen, about 4–6% for
  most views, 10% for Drops at 300 BPM. Nothing needs moving to C++.
- **Old names still load:** a saved Blank opens Zen, Trace opens Heartbeat, and
  a removed view opens the Tunnel.

## Open threads

- **Visual sync is at its limit.** The user's saved values are −200 ms for the
  screen's speakers, which is as far as it goes, and −100 ms for the JBL. The
  same direction on both suggests the app overestimates the delay: it takes the
  whole of `QAudioSink`'s buffer as latency (`openAudio()`). Not investigated.
  Sightread had a similar problem and got from 43 ms chunks to 5 ms with a
  direct PipeWire stream (`~/Work/sightread/src/pipewireoutput.{h,cpp}`).
  Changing the latency makes the saved sync values wrong.
- **Not confirmed by the user:** the changes of 2026-12-18. The Tunnel's
  fade-in, and Bounce and Popcorn moving in the small window, were never
  watched on a real screen either.
- **Screenshot:** `docs/screenshot.png` is from before v0.1.0 and shows a window
  that no longer exists. Retake it before publishing.
- **README:** the views are one very long paragraph; an entry each would read better.
- **Shortcuts:** the user has since asked for standard combinations in their apps
  (Ctrl+S, F1, F11, Ctrl+Q). Tempo still uses single letters. Not asked for here.
- **Glass** is made safe for a white page behind it, so low-contrast themes are
  nearly opaque. The user's choice to make.

## Publishing: on hold

The user is trying it out first. Don't publish, tag or rename until they say so.

- **The name isn't settled.** `tempo` clashes with Arch's Grafana Tempo.
  Candidates: package it as `tempo-metronome`, or rename the app (`omatempo`).
  A rename moves the command, icon, app id and `~/.config/Tempo`, so do it
  before anyone else installs it, and carry the presets over.
- **The recipe** is drafted in `~/Work/tempo-pkg/pkgbuilds/tempo/`, for v0.1.0.
  A new release needs its version and checksum updated.

## Working on it

- `bin/test` after every change (qmllint, then the tests), then
  `cmake --install build --prefix ~/.local`.
- Never close the user's running Tempo; they restart it. `pgrep -a tempo` shows
  whether one is running.
- Commit and push only when asked.
- Nothing may move when switching between Constant, Gradual and Stepwise: the
  ramp strip keeps its space in all three.
- To see it without a display, see the end of "Adding a view" in the README.
  Use a scratch `XDG_CONFIG_HOME`, never the user's settings.
