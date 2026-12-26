#version 440

// The Heartbeat view's screen: its line, drawn once for the bar, lit by the
// sweep. Bright just behind the cursor, fading back round like a screen's
// afterglow to a gap just ahead of it; flat where the cursor has not yet
// drawn since Start, but for the heartbeats still showing then; after Stop, flat where the cursor has swept since, then
// settling to an even dim line.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float start;       // where the sweep begins and how wide it is, as shares of the width
    float span;
    float cursor;      // the cursor, a share of the way across
    float gap;         // the dark gap ahead of it, the same
    float playing;     // 1 while playing
    float settle;      // after Stop: 0 to 1, from the glow to an even dim line
    float stopCursor;  // after Stop: where the cursor was, and how far it has swept flat
    float swept;
    float drawnFrom;   // since Start: where the line began to be drawn, and how much of it
    float drawn;
};

layout(binding = 1) uniform sampler2D line;
layout(binding = 2) uniform sampler2D flatLine;
layout(binding = 3) uniform sampler2D kept;   // a strip across the sweep, lit where kept at Start

float wrap(float a) { return a - floor(a); }

void main()
{
    float at = (qt_TexCoord0.x - start) / span;
    float age = wrap(cursor - at);
    float lit = age > 1.0 - gap ? 0.0 : 0.1 + 0.9 * exp(-age * 3.2);
    bool isFlat = drawn < 1.0 && wrap(at - drawnFrom) >= drawn
                  && texture(kept, vec2(wrap(at), 0.5)).a < 0.5;
    if (playing < 0.5) {
        lit = mix(lit, 0.35, settle);
        isFlat = isFlat || swept >= 1.0 || wrap(at - stopCursor) < swept;
    }
    vec4 ink = isFlat ? texture(flatLine, qt_TexCoord0) : texture(line, qt_TexCoord0);
    fragColor = ink * lit * qt_Opacity;
}
