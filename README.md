# Tempo

Practice metronome with smooth tempo ramps for Omarchy.

![Tempo](docs/screenshot.png)

Set a start and end tempo, then ramp **continuously** across a number of bars or in **steps** every N bars. Hold at the end tempo when the ramp finishes.

## Shortcuts

| Key | Action |
| --- | --- |
| Space | Start or stop |
| R | Cycle ramp mode (Off → Continuous → Step) |
| ↑ ↓ | Change start tempo (±1; Shift for ±5) |
| [ ] | Change end tempo (±1; Shift for ±5) |
| , . | Change ramp length (continuous) or step size |
| Shift+, . | Change bars per step |
| ← → | Change beats per bar |
| ? | Show shortcuts |
| Q | Quit |

## Build

```bash
bin/build
bin/test
cmake --install build --prefix ~/.local
```
