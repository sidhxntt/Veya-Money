// Construct Design · wet-paint, as a SwiftUI colour effect. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=wet-paint
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float wpHash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

/// A mesh gradient that hasn't dried: four colours drifting and folding into each other. `ptr` is the finger
/// (x, y in 0…1 with y up, and how present it is); the paint twists around it and smears along `vel`.
[[ stitchable ]] half4 wetPaint(float2 position, half4 color, float2 size, float t, float3 ptr, float2 vel,
                                half4 c0, half4 c1, half4 c2, half4 c3, float scale) {
    float asp = size.x / size.y;
    float2 uv = float2(position.x / size.x, 1.0 - position.y / size.y);
    float2 p = (uv - 0.5) * float2(asp, 1.0);

    // The finger: twist the paint around it, smear it along the stroke.
    float2 m = (ptr.xy - 0.5) * float2(asp, 1.0);
    float2 d = p - m;
    float f = exp(-dot(d, d) / 0.045) * ptr.z;
    float a = f * 2.4;
    p = m + float2x2(cos(a), -sin(a), sin(a), cos(a)) * d;
    p -= vel * float2(asp, 1.0) * f * 0.35;

    p *= scale;
    float tt = t * 0.16;

    // Fold the plane on itself, twice, so the fields have edges that curl.
    p += 0.26 * float2(sin(p.y * 1.9 + tt * 1.3) + 0.5 * sin(p.y * 3.3 - tt), cos(p.x * 1.6 - tt * 1.1) + 0.5 * cos(p.x * 2.9 + tt * 0.7));
    p += 0.11 * float2(sin(p.y * 4.7 + tt * 2.1), cos(p.x * 4.1 - tt * 1.7));
    p += 0.05 * float2(sin(p.y * 9.1 - tt * 2.6), cos(p.x * 8.3 + tt * 2.2));

    // Four wells of colour, each on its own slow orbit.
    float2 q0 = float2(-0.62, 0.30) + 0.30 * float2(sin(tt * 1.10), cos(tt * 0.90));
    float2 q1 = float2(0.10, -0.05) + 0.34 * float2(cos(tt * 0.80 + 1.0), sin(tt * 1.20 + 2.0));
    float2 q2 = float2(0.58, 0.34) + 0.26 * float2(sin(tt * 0.95 + 4.0), cos(tt * 0.70 + 1.0));
    float2 q3 = float2(0.30, -0.50) + 0.30 * float2(cos(tt * 1.05 + 3.0), sin(tt * 0.85 + 5.0));
    float w0 = 1.0 / pow(dot(p - q0, p - q0) + 0.012, 1.7) * 1.5;
    float w1 = 1.0 / pow(dot(p - q1, p - q1) + 0.012, 1.7);
    float w2 = 1.0 / pow(dot(p - q2, p - q2) + 0.012, 1.7) * 0.55;
    float w3 = 1.0 / pow(dot(p - q3, p - q3) + 0.012, 1.7) * 0.7;
    float3 col = (float3(c0.rgb) * w0 + float3(c1.rgb) * w1 + float3(c2.rgb) * w2 + float3(c3.rgb) * w3) / (w0 + w1 + w2 + w3);

    // A whisper of grain, so the long gradients never band.
    col += (wpHash(position) - 0.5) * 0.022;
    return half4(half3(col), 1.0h);
}
