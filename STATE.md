# Tempo: where it stands (2027-01-02)

A snapshot for picking the work up in a new session. Read this first, then
the section of `README.md` you're changing (every feature and key, as the
user reads them). There is no `CLAUDE.md`; the rules are below.

## What it is

A practice metronome with tempo ramps, for one user so far, made to fit
Omarchy. C++17, Qt 6 Quick (Material), CMake, one binary, installed to
`~/.local`. English only. GitHub: `jhaavard/metronome`, branch `main`, tag
`v0.1.0` (2026-12-14). `v0.2.1` (2027-01-02) is the latest version.

On 2026-12-15 the user said: no more features for the time being. Since then
they have only asked for changes to the views, and to cut them down to six.

## Latest changes

2027-01-02, v0.2.1, asked for by the user: the presets are a list, empty at first,
that grows and shrinks (at most nine). Ctrl+S or its last row adds one, Ctrl+1–9
replaces one, a cross deletes one, and Ctrl+Z goes back several steps. Gaps in
old settings close up.

2027-01-02, for the AUR package (v0.2.0):

- **Renamed** to `tempo-metronome`: the command, icon, app id, desktop file and
  package. The app is still called Tempo, and its settings are still in
  `~/.config/Tempo/tempo.conf`.
- **Presets:** the last one deleted or saved over comes back with Ctrl+Z, or a
  click on the note at the foot.
- **A picked output's balance** survives its volume going to 0.
- `--version` and `--help`.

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
- **Panels:** presets (P, a list of up to nine), settings (S), help (H), laid out as in
  the small window at every size.
- **Look:** follows the Omarchy theme live, kept legible in every one; glass (G).
- **Sound:** goes to the output picked in the settings (`chooseOutput`), or the
  default, also while the picked one is away. On a picked output that is not the
  default, the volume is that output's own (`src/speakervolume.*`), as the
  volume keys only reach the default; the user chose this over moving the
  system's default. The beats wait for its own delay, and
  a visual sync set by hand is kept for each output.

## How it's built

- `src/backend.{h,cpp}`: state, settings, presets, timer, and the audio.
  `ClickAudioGenerator` places clicks by counting samples in the output's callback (PipeWire, or `QAudioSink` without it);
  `BeatClock` is the tempo and ramp logic, tested on its own.
- `src/Main.qml` is the window; `src/ui/` its parts and panels; `src/views/` one
  file a view, found by file name (README, "Adding a view").
- `src/scene/`: `Scene` is all a view knows of the app. `BeatTimeline` steers a
  position onto the clicks, `Clock` ticks once a frame. `CountTape` and
  `TapePiece` are the number tape that Bounce and Popcorn share.
- `src/waterline` is Drops' water, `src/glyphs` finds where the Bounce's ball
  meets a digit's ink, `src/theme` the palette and contrast.
- `tests/audio_tests.cpp`: the PipeWire output, against a silent server of its own.
- `tests/tempo_tests.cpp`: 49 tests, about 15 s. One drives the real window and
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

- **Visual sync, to confirm by ear.** The app used to take the whole of
  `QAudioSink`'s 250 ms buffer as delay, so the user had to set −200 ms (the
  limit) on the screen's speakers and −100 on the JBL. Sound now goes straight
  to PipeWire (`src/pipewireoutput.*`, shared with Sight Read), which reports
  the delay: the beats wait 10 ms on the screen's speakers and 145 on the JBL,
  where the user's own setting came to 150. Syncs start again from 0
  (`syncTrim`, `outputSync`); the old values stay in the settings file unread.
  Not yet judged by the user.
- **Not confirmed by the user:** the changes of 2026-12-18. The Tunnel's
  fade-in, and Bounce and Popcorn moving in the small window, were never
  watched on a real screen either.
- **README:** the views are one very long paragraph; an entry each would read better.
- **Shortcuts:** the user has since asked for standard combinations in their apps
  (Ctrl+S, F1, F11, Ctrl+Q). Tempo still uses single letters. Not asked for here.
- **Glass** is made safe for a white page behind it, so low-contrast themes are
  nearly opaque. The user's choice to make.

## Publishing: v0.2.1, not on the AUR yet

v0.2.0 was tagged on GitHub on 2027-01-02, and v0.2.1 is to follow (the user
pushes and tags). The AUR had closed registration, so
the user is waiting for an account. Until then the README installs from
`packaging/aur` here; don't name the AUR there before the package is on it.

1. The files for the AUR, with the checksum and `.SRCINFO`, are in
   `~/Work/tempo-pkg/tempo-metronome`, updated after each tag. The user pushes them, to `master` at
   `ssh://aur@aur.archlinux.org/tempo-metronome.git`.
2. Then put `yay -S tempo-metronome` in the README.
3. Once the package is installed, remove the copy in `~/.local`, which hides it.

## Working on it

- `bin/test` after every change (qmllint, then the tests), then
  `cmake --install build --prefix ~/.local`.
- Never close the user's running Tempo; they restart it. `pgrep -af tempo-metronome` shows
  whether one is running.
- Commit and push only when asked.
- Nothing may move when switching between Constant, Gradual and Stepwise: the
  ramp strip keeps its space in all three.
- To see it without a display, see the end of "Adding a view" in the README.
  Use a scratch `XDG_CONFIG_HOME`, never the user's settings.
