# Tempo

Practice metronome with smooth tempo ramps for Omarchy.

![Tempo](docs/screenshot.png)

Choose **Constant** to hold the start tempo, **Gradual** to move smoothly toward the end tempo, or **Stepwise** to change by increments. Gradual and Stepwise modes can use bars or time (for example, every 5 seconds). Press **G** for a glassy translucent window.

## The window

The big number is the tempo now. Under it, one line shows what shapes the clicks: beats per bar, clicks per beat, the sound and the volume (click it to mute). A second line shows the gap bars when they are on. Click or scroll any of them to change it. In a gap bar there are no clicks and the beats on screen dim, so you keep the pulse yourself.

In Gradual and Stepwise, a strip shows the ramp: the start tempo, a dot for where the tempo is now, and the end tempo, with how the ramp runs and how much of it is left. Scroll the numbers to change them, scroll the line under them for the ramp's length, and click it to switch between bars and time. At the foot are Play and the three modes.

While playing, everything but the tempo, the beats, the ramp and Play fades away after a moment, and comes back when you move the mouse or change something. The window can be any size, and everything grows with it; F makes it full screen.

The beats can be drawn four ways: **Balls** bounce as their beat sounds; a **Pendulum** reaches the end of its swing on each click, so you see the next beat coming; a **Ring** shows the bar as a circle with a dot going round once a bar; and a **Pulse** swells on each click, for reading from across the room. Click a beat to cycle it through accented, silent and normal. A silent beat has no click, but its subdivisions still sound, so silencing every beat with two clicks per beat leaves just the offbeats.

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
| S | Switch click sound (Beep, Wood) |
| - = | Change volume |
| M | Mute the clicks; the beats on screen keep going |
| Shift+M | Gap bars: some bars with clicks, then some without (1 and 1, 2 and 2, 4 and 4, off) |
| V | Cycle beat visualization (Balls, Pendulum, Ring, Pulse) |
| P | Show or hide presets (1–9 loads a slot, Ctrl+1–9 saves to it, while they are open) |
| G | Toggle glass background |
| F | Toggle full screen |
| Ctrl+← → | Move the beats on screen 5 ms earlier or later, if they look off from the clicks |
| H | Show or hide the shortcuts |
| Q | Quit |

Your settings are kept between runs, and presets also keep the accents, clicks per beat and ramp end. The beats on screen wait for the audio output's buffer, so they land with the click you hear; if they still look early or late on your system, Ctrl+← → moves them. The clicks follow the default output, so plugging in headphones or choosing another output moves them there. Without a working audio output, the beats still show and the window says *No audio output*.

## Build

```bash
bin/build
bin/test
cmake --install build --prefix ~/.local
```
