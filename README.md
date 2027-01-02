# Tempo

Practice metronome with smooth tempo ramps for Linux, made to fit Omarchy.

<img src="docs/screenshot.png" alt="Tempo playing a stepwise ramp, in the Bounce view" width="380">

Choose **Constant** to hold the start tempo, **Gradual** to move smoothly toward the end tempo, or **Stepwise** to change by increments. Gradual and Stepwise modes can use bars or time (for example, every 5 seconds). Press **G** for a glassy translucent window.

It follows the Omarchy theme: the accent marks what is live or chosen, and a second colour of the theme's the headings. It stays legible in every one, dark or light: where a theme's text stands close to its background, the dimmer text and the beat dots are drawn stronger, and a colour that would not read is blended towards the text colour. As glass, the window is only as clear as the theme can afford with a white page (or, for a light theme, a black one) behind it.

## The window

The big number is the tempo now. Either side of Play are the settings that shape the clicks: clicks per beat on the left, with the gap bars under it when they are on, and the volume on the right, a speaker whose waves fill in as it gets louder (click it to mute; the number shows as you change it). If you pick an audio output that isn't the system's default, it sets that output's own volume, which the keyboard's volume keys don't reach. Click or scroll any of them to change it. To change the beats per bar, scroll the row of beats or press ← →. A new number of beats per bar starts a new bar on the next click, from beat 1. In a gap bar there are no clicks and the beats on screen dim, so you keep the pulse yourself.

In Gradual and Stepwise, a strip shows the ramp: the start tempo, a dot for where the tempo is now, and the end tempo. Scroll the numbers to change them. Under the line, columns say how the ramp runs: the size of a step and how often one comes (or, in Gradual, how long the ramp is), whether it holds, loops or stops at its end, and how much is left. Scroll over any of them to change it, a number and its unit (bars or minutes) each on its own; the unit and the ending also change at a click. At the foot are Play and the three modes.

The stopwatch beside the presets is a practice timer: click it for 5, 10, 15, 20, 30, 45 or 60 minutes (or off again), or scroll over it to change it by a minute. What is left shows at the top. It counts only while playing, so a pause keeps it where it is. When the time is up, the clicks stop, a bell rings, and the timer is ready for the next practice. The bell rings even with the clicks muted.

While playing, everything but the tempo, the beats, the ramp and Play fades away after a moment, and comes back when you move the mouse or change something. The window can be any size, and everything grows with it; F makes it full screen.

The beats are drawn as a faded scene in the band between the tempo and the row of beats, in five ways, or not at all (**Zen** leaves just the tempo, the beats and the controls): a **Tunnel**, filling the whole window, sends every click's frame, shaped like the window, rushing toward you, a bar's worth in sight ahead with the beats numbered, each untwisting to lock into the window's border as it sounds; **Drops** are small balls falling like rain from the top of the window into still water, each beat's ball landing on its place across the water as it sounds and sinking; the water line is one surface, so the waves from each landing run on and add up with the next ones'; a **Heartbeat** sweeps across the window once a bar like a heart monitor, every click a heartbeat spike on a glowing line, with the last bar dimly ahead of the cursor; it flatlines when you stop, and started again it keeps whatever heartbeats are left until the cursor draws over them; and two play games on a tape of the bar's numbers running from right to left under the tempo, each number reaching the beat as its click sounds (accented beats in the accent colour, silent ones only an outline), with a small dot after it for each extra click, and the beat off to the left so there is room above to play in: a **Bounce** has a ball bouncing on the tape as in a sing-along, landing on each number and dot as its click sounds and knocking it down a little, to spring back (higher onto an accented beat, over a silent one), and in **Popcorn** each pops up out of the pan on its click and tumbles away. In a small window the numbers are drawn smaller, so about nine fit across. Under the tempo, a row of dots shows the bar, one per beat, the beat now lit. Click a dot to cycle its beat through accented, silent and normal. A silent beat has no click, but its subdivisions still sound, so silencing every beat with two clicks per beat leaves just the offbeats.

## Presets

P opens the presets, a list that starts out empty and holds up to nine. Its last row (or Ctrl+S) adds the settings as they are now, and each preset shows what it holds: the tempo and the ramp. Click one, or press its number, to load it. Ctrl and its number replaces it with the settings now. Hovering a preset shows a cross to delete it; those after it move up. Ctrl+Z (or a click on the note at the foot) brings back a preset you deleted or replaced, and again the one before it. The preset that matches the settings now is highlighted.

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
| V | Cycle beat visualization (Bounce, Drops, Heartbeat, Popcorn, Tunnel, Zen) |
| P | Show or hide presets (while they are open, 1–9 loads one, Ctrl+S adds the settings now, Ctrl+1–9 replaces one, and Ctrl+Z brings back one deleted or replaced) |
| G | Toggle glass background |
| F | Toggle full screen |
| Ctrl+← → | Move the beats on screen 5 ms earlier or later, if they look off from the clicks; kept for each audio output |
| S | Show or hide settings: pick the beat view and the audio output, set the visual sync for the audio output playing, turn the glass on or off |
| H | Show or hide the shortcuts |
| Q | Quit |

Your settings, the practice timer's length among them, are kept between runs, and presets also keep the accents, clicks per beat and ramp end. The beats on screen wait for as long as PipeWire says the output delays its sound, a Bluetooth speaker far longer than a screen's, so they land with the click you hear; if they still look early or late on your system, Ctrl+← → moves them. The clicks follow the system's default output, or go to the one picked in the settings whenever it is connected. With the default, plugging in headphones or choosing another output moves them there. Without a working audio output, the beats still show and the window says *No audio output*.

## Install

On Arch and Omarchy, build the package from its recipe here (it is not on the AUR yet):

```bash
sudo pacman -S --needed base-devel git
git clone https://github.com/jhaavard/metronome.git
cd metronome/packaging/aur
makepkg -si
```

The app is called Tempo in the launcher; its command is `tempo-metronome`, as Arch's `tempo` is another program.

## Build

It needs CMake and Qt 6 with Qt Declarative, Qt Multimedia and Qt Shader Tools, and the libraries of PipeWire and PulseAudio (on Arch, `cmake qt6-base qt6-declarative qt6-multimedia qt6-shadertools qt6-svg libpipewire libpulse`; the tests also need `pipewire pipewire-pulse`); the shaders are compiled as it builds.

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

The `Scene` carries the beat (`playing`, `beat`, `beatsPerBar`, `subdivision`, `accents`, `silentBeats`, `beatMs` and the `beatStarted(count)` signal), where to draw (`bandTop`, `bandBottom`, `zoom`, `clearTop`, which a view filling the window keeps clear, top and bottom, for the corner buttons, and `cornerRadius`, how round the window's corners are), an `overlay` layer above the scene that is not faded back, for anything that must stand out, and the theme's colours (`foreground`, `accent`, `background`, `light`, `tint(alpha)`). A view reads nothing else of the app's. For moving on the beat, `BeatTimeline` steers a position onto the clicks and `Clock` calls back on each frame while it is needed; the views in `src/views` show both in use. Add the title to `src/i18n/en.json`, then `bin/test` checks the QML with `qmllint`, loads every view and plays a few beats in it, and fails on any warning from either. To look at it without a display, put `view=Rain` under `[current]` in a scratch `Tempo/tempo.conf` and run the app with `XDG_CONFIG_HOME` pointing there and `OMARCHY_LOOK_SCREENSHOT=shot.png OMARCHY_LOOK_KEYS=Space`.
