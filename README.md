# Tempo

Practice metronome with smooth tempo ramps for Omarchy.

![Tempo](docs/screenshot.png)

Choose **Constant** to hold the start tempo, **Gradual** to move smoothly toward the end tempo, or **Stepwise** to change by increments. Gradual and Stepwise modes can use bars or time (for example, every 5 seconds). Press **G** for a glassy translucent window.

It follows the Omarchy theme, and stays legible in every one, dark or light: where a theme's text stands close to its background, the dimmer text and the beat dots are drawn stronger, and a colour that would not read is blended towards the text colour. As glass, the window is only as clear as the theme can afford with a white page (or, for a light theme, a black one) behind it.

## The window

The big number is the tempo now. Either side of Play are the settings that shape the clicks: clicks per beat on the left, with the gap bars under it when they are on, and the volume on the right (click it to mute). Click or scroll any of them to change it. To change the beats per bar, scroll the row of beats or press ← →. A new number of beats per bar starts a new bar on the next click, from beat 1. In a gap bar there are no clicks and the beats on screen dim, so you keep the pulse yourself.

In Gradual and Stepwise, a strip shows the ramp: the start tempo, a dot for where the tempo is now, and the end tempo, with how the ramp runs and how much of it is left. Scroll the numbers to change them, scroll the line under them for the ramp's length, and click it to switch between bars and time. At the foot are Play and the three modes.

The stopwatch beside the presets is a practice timer: click it for 5, 10, 15, 20, 30, 45 or 60 minutes (or off again), or scroll over it to change it by a minute. What is left shows at the top. It counts only while playing, so a pause keeps it where it is. When the time is up, the clicks stop, a bell rings, and the timer is ready for the next practice. The bell rings even with the clicks muted.

While playing, everything but the tempo, the beats, the ramp and Play fades away after a moment, and comes back when you move the mouse or change something. The window can be any size, and everything grows with it; F makes it full screen.

The beats are drawn as a faded scene in the band between the tempo and the row of beats, in nine ways, or not at all (**Zen** leaves just the tempo, the beats and the controls): a **Tunnel**, filling the whole window, sends every click's frame, shaped like the window, rushing toward you, a bar's worth in sight ahead with the beats numbered, each untwisting to lock into the window's border as it sounds; **Drops** are small balls falling like rain from the top of the window into still water, each beat's ball landing on its place across the water as it sounds and sinking; the water line is one surface, so the waves from each landing run on and add up with the next ones'; a **Heartbeat** sweeps across the window once a bar like a heart monitor, every click a heartbeat spike on a glowing line, with the last bar dimly ahead of the cursor; it starts flat, the heartbeats drawn as the first bar plays, and flatlines when you stop; a **Polygon** with a side per beat hops in place, turning a side's worth and landing on the next side as that beat sounds (two beats are a bar flipping end over end, one a bouncing ball), and flows into its new shape when the beats per bar change; a **Jelly**, a glossy ball of gel with a few air bubbles caught in it that show it turning, hops along the bar under gravity, stretching as it springs off and bulging as it squashes on each beat's place with the click, and leaps back to beat 1 at the end of the bar; it is softest at 30 BPM, slumping flat as it lands, and firms up as the tempo rises, until from 100 BPM it is a tight rubber ball; a **Count** runs the bar's numbers on a tape from right to left through the middle, each number reaching it as its click sounds, growing a little and flashing white (accented beats in the accent colour, silent ones only an outline), with a small dot after it for each extra click, so the next beats are always in sight however many there are; and a **Jumble** is the same tape gone messy: the numbers come in from the right tilted, sized and nudged every which way, straighten up into line in the last beats before the middle, each in its own manner (some smoothly, some too soon, some shaking, some sleepily at the last moment, some fussing back and forth), and once played float off to the left, each on a smooth curve of its own, fading away. Two more play games on the same tape, with the beat off to the left of the tempo so there is room above to play in: a **Bounce** has a ball bouncing on the tape as in a sing-along, landing on each number and dot as its click sounds and knocking it down a little, to spring back (higher onto an accented beat, over a silent one), and in **Popcorn** each pops up out of the pan on its click and tumbles away. The window widens for all these tapes, as they need room to run, and narrows again for the others. Under the tempo, a row of dots shows the bar, one per beat, the beat now lit. Click a dot to cycle its beat through accented, silent and normal. A silent beat has no click, but its subdivisions still sound, so silencing every beat with two clicks per beat leaves just the offbeats.

## Presets

P opens nine preset slots. Saving to one (its disk icon, or Ctrl+1–9) asks for a name at once: type it and press Enter, or Escape to leave it. Hovering a saved slot shows a pencil to rename it and a cross to delete it. The slot that matches the settings now is highlighted.

## Shortcuts

| Key | Action |
| --- | --- |
| Space | Start or stop |
| Enter | Tap the tempo (sets the start tempo) |
| R | Cycle tempo mode (Constant → Gradual → Stepwise) |
| T | Toggle ramp intervals between bars and time |
| ↑ ↓ | Change start tempo (±1; Shift for ±5) |
| Page Up / Page Down | Change end tempo (±1; Shift for ±5) |
| , . | Gradual: ramp length (±1 bar or ±30 s; Shift for ±4 bars or ±60 s). Stepwise: step interval (±1 bar or ±1 s; Shift for ±4 bars or ±5 s) |
| [ ] | Stepwise: change how many BPM each step moves |
| E | What happens at the ramp's end: hold the end tempo, loop the ramp, or stop |
| ← → | Change beats per bar |
| D | Cycle clicks per beat: quarters, eighths, eighth-note triplets, sixteenths, sixteenth-note quintuplets and sextuplets |
| - = | Change volume |
| M | Mute the clicks; the beats on screen keep going |
| C | Practice timer: off, 5, 10, 15, 20, 30, 45, 60 minutes |
| Shift+C | Start the practice timer over |
| Shift+M | Gap bars: some bars with clicks, then some without (1 and 1, 2 and 2, 4 and 4, off) |
| V | Cycle beat visualization (Bounce, Count, Drops, Heartbeat, Jelly, Jumble, Polygon, Popcorn, Tunnel, Zen) |
| P | Show or hide presets (1–9 loads a slot, Ctrl+1–9 saves to it, while they are open) |
| G | Toggle glass background |
| F | Toggle full screen |
| Ctrl+← → | Move the beats on screen 5 ms earlier or later, if they look off from the clicks; kept for each audio output, as a Bluetooth speaker lags far more than a screen's |
| S | Show or hide settings: pick the beat view, set the visual sync for the audio output playing, turn the glass on or off |
| H | Show or hide the shortcuts |
| Q | Quit |

Your settings, the practice timer's length among them, are kept between runs, and presets also keep the accents, clicks per beat and ramp end. The beats on screen wait for the audio output's buffer, so they land with the click you hear; if they still look early or late on your system, Ctrl+← → moves them. The clicks follow the default output, so plugging in headphones or choosing another output moves them there. Without a working audio output, the beats still show and the window says *No audio output*.

## Build

It needs CMake and Qt 6 with Qt Declarative, Qt Multimedia and Qt Shader Tools (on Arch, `qt6-base qt6-declarative qt6-multimedia qt6-shadertools`); the shaders are compiled as it builds.

```bash
bin/build
bin/test
cmake --install build --prefix ~/.local
```

## Adding a view

Each way of drawing the beats is one QML file in `src/views`, and adding one is adding a file: the app finds it as it starts, names it by its file (`src/views/Rain.qml` is *Rain*) and puts it in V's turn alphabetically. A view is an `Item` that fills the window:

```qml
import QtQuick
import Tempo

Item {
    // What V shows, and what translators see.
    readonly property string title: qsTr("Rain")
    // Everything the view knows of the app: see src/scene/Scene.qml.
    required property Scene scene
}
```

The `Scene` carries the beat (`playing`, `beat`, `beatsPerBar`, `subdivision`, `accents`, `silentBeats`, `beatMs` and the `beatStarted(count)` signal), where to draw (`bandTop`, `bandBottom`, `zoom`, `clearTop`, which a view filling the window keeps clear, top and bottom, for the corner buttons, and `cornerRadius`, how round the window's corners are), an `overlay` layer above the scene that is not faded back, for anything that must stand out, and the theme's colours (`foreground`, `accent`, `background`, `light`, `tint(alpha)`). A view reads nothing else of the app's. A view that needs room across can say `readonly property bool wide: true`: the window, when it floats, widens to about three times its width while that view is shown, keeping its middle, and goes back after. For moving on the beat, `BeatTimeline` steers a position onto the clicks and `Clock` calls back on each frame while it is needed; the views in `src/views` show both in use. Add the title to `src/i18n/en.json`, then `bin/test` checks the QML with `qmllint`, loads every view and plays a few beats in it, and fails on any warning from either. To look at it without a display, put `view=Rain` under `[current]` in a scratch `Tempo/tempo.conf` and run the app with `XDG_CONFIG_HOME` pointing there and `OMARCHY_LOOK_SCREENSHOT=shot.png OMARCHY_LOOK_KEYS=Space`.
