// Construct Design · poured-chrome, as a SwiftUI colour effect. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=poured-chrome
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static float pcHash(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float pcNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(mix(pcHash(i), pcHash(i + float2(1.0, 0.0)), f.x), mix(pcHash(i + float2(0.0, 1.0)), pcHash(i + float2(1.0, 1.0)), f.x), f.y);
}

static float pcFbm(float2 p) {
    return 0.6 * pcNoise(p) + 0.3 * pcNoise(p * 2.03 + float2(13.1, 7.7)) + 0.1 * pcNoise(p * 4.1 + float2(3.3, 9.1));
}

/// GLSL's smoothstep, which the design also runs backwards (edge0 > edge1).
static float pcStep(float e0, float e1, float x) {
    float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

/// The surface: noise poured through itself, so it folds like something thick; the finger dents it.
static float pcHeight(float2 p, float2 m, float tt, float t, float3 ptr, float scale, float rings) {
    float2 q = p + 1.1 * float2(pcFbm(p * 0.8 + float2(0.0, tt)), pcFbm(p * 0.8 + float2(5.2, -tt * 0.8)));
    float h = pcFbm(q * 1.15 + float2(tt * 0.35, 0.0));
    float d = length(p - m) / scale;
    h -= ptr.z * 0.30 * exp(-d * d / 0.05);
    h += ptr.z * rings * 0.03 * sin(d * 26.0 - t * 6.0) * exp(-d * 2.6);
    return h;
}

/// The room it mirrors: a softbox overhead, a strip light near the floor, a dark horizon.
static float pcStudio(float3 r) {
    float y = r.y;
    float v = 0.10 + 0.40 * pcStep(-0.9, 0.9, y);
    v += 1.25 * pcStep(0.22, 0.40, y) * pcStep(0.88, 0.62, y);
    v *= 1.0 - 0.22 * pcStep(0.12, 0.0, abs(y + 0.03));
    v += 0.6 * pcStep(0.10, 0.0, abs(y + 0.46));
    v += 0.22 * pcStep(0.45, 0.95, abs(r.x));
    return v;
}

[[ stitchable ]] half4 pouredChrome(float2 position, half4 color, float2 size, float t, float3 ptr,
                                    half4 tint, float scale, float rings) {
    float asp = size.x / size.y;
    float2 uv = float2(position.x / size.x, 1.0 - position.y / size.y) - 0.5;
    float2 p = uv * float2(asp, 1.0) * 1.15 * scale;
    float2 m = (ptr.xy - 0.5) * float2(asp, 1.0) * 1.15 * scale;
    float tt = t * 0.09;

    float e = 0.012 * scale;
    float h = pcHeight(p, m, tt, t, ptr, scale, rings);
    float3 n = normalize(float3(h - pcHeight(p + float2(e, 0.0), m, tt, t, ptr, scale, rings),
                                h - pcHeight(p + float2(0.0, e), m, tt, t, ptr, scale, rings), e * 0.85));
    float3 r = reflect(float3(0.0, 0.0, -1.0), n);

    float v = pcStudio(r);
    float3 col = float3(tint.rgb) * v;
    col *= mix(float3(0.80, 0.88, 1.0), float3(1.0), pcStep(0.1, 0.8, v)); // shadows run a little cold
    col = 1.0 - exp(-col * 1.35);                                           // roll the highlights off
    col *= 1.0 - 0.35 * dot(uv, uv);                                        // the frame falls away at the corners
    col += (pcHash(position) - 0.5) * 0.015;
    return half4(half3(col), 1.0h);
}
