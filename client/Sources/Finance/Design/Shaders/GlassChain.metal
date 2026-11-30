// Construct Design · catena's glass chain, as a SwiftUI colour effect. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=catena
#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// A link: half its straight run, its bend, its tube (half the frame's height = 1).
constant float gcLE = 0.29;
constant float gcR1 = 0.24;
constant float gcR2 = 0.09;

/// GLSL's smoothstep, which the design also runs backwards (edge0 > edge1).
static float gcStep(float e0, float e1, float x) {
    float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

/// Along the chain, in the app's tints: orange where it enters, pink, blue, teal where it leaves.
static float3 gcPal(float u) {
    u = clamp(u, 0.0, 1.0);
    float3 a = float3(1.0, 0.42, 0.14), b = float3(1.0, 0.2, 0.2), c = float3(0.92, 0.1, 0.38),
           d = float3(0.25, 0.28, 1.0), e = float3(0.12, 0.66, 0.68);
    return u < 0.3 ? mix(a, b, u / 0.3)
         : u < 0.5 ? mix(b, c, (u - 0.3) / 0.2)
         : u < 0.7 ? mix(c, d, (u - 0.5) / 0.2)
         : mix(d, e, clamp((u - 0.7) / 0.24, 0.0, 1.0));
}

static float gcLink(float3 p, float s) {
    float3 q = float3(p.x, max(abs(p.y) - gcLE * s, 0.0), p.z);
    return length(float2(length(q.xy) - gcR1 * s, q.z)) - gcR2 * s;
}

struct GCChain {
    float3x3 m[7];
    float3 c[7];
    bool on[7];
    float s;
};

static float gcMap(float3 p, thread const GCChain &k) {
    float d = 1e3;
    for (int i = 0; i < 7; i++) {
        if (k.on[i]) { d = min(d, gcLink(k.m[i] * (p - k.c[i]), k.s)); }
    }
    return d;
}

static float3 gcNormal(float3 p, thread const GCChain &k) {
    float2 e = float2(1.0, -1.0) * 0.0011;
    return normalize(e.xyy * gcMap(p + e.xyy, k) + e.yyx * gcMap(p + e.yyx, k) + e.yxy * gcMap(p + e.yxy, k) + e.xxx * gcMap(p + e.xxx, k));
}

static float gcAlong(float2 p, float4 arc, float2 span) {
    return clamp((atan2(p.x - arc.x, p.y - arc.y) - span.x) / (span.y - span.x), 0.0, 1.0);
}

/// A dark studio in broad, soft shapes: a long box overhead, a strip to the left, a glow from the floor.
static float3 gcEnv(float3 r, float u) {
    float box = gcStep(0.38, 0.86, r.y) * gcStep(1.05, 0.15, abs(r.x - 0.05));
    float side = gcStep(0.5, 0.96, -r.x * 0.92 + r.y * 0.12) * gcStep(-0.5, 0.3, r.z);
    float low = gcStep(-0.45, -0.95, r.y);
    return mix(gcPal(u + 0.05), float3(1.0), 0.62) * box * 1.55 + mix(gcPal(u - 0.12), float3(1.0), 0.35) * side * 0.62 + gcPal(u - 0.16) * low * 0.3;
}

/// The chain: seven glass links on an arc, raymarched through (up to six surfaces), and a glare that travels along
/// it. `cs` holds each link's centre (x, y, z), `ms` its turn (nine floats, column after column). `arc` is the
/// circle the links sit on (centre x, y, radius) and their scale; `span` where it enters and leaves the frame;
/// `glare` the glare's place; `gl` its strength and where it is along the chain. Clear where there is no glass,
/// so what is behind shows through.
[[ stitchable ]] half4 glassChain(float2 position, half4 color, float2 size,
                                  device const float *cs, int cCount, device const float *ms, int mCount,
                                  float4 arc, float2 span, float3 glare, float2 gl) {
    float uS = arc.w, uGI = gl.x, uGU = gl.y;
    float2 frag = float2(position.x, size.y - position.y);
    float2 uv = (frag - 0.5 * size) / (0.5 * size.y);

    GCChain k;
    k.s = uS;
    float seen = 0.0;
    for (int i = 0; i < 7; i++) {
        bool have = i * 3 + 2 < cCount && i * 9 + 8 < mCount;
        k.c[i] = have ? float3(cs[i * 3], cs[i * 3 + 1], cs[i * 3 + 2]) : float3(1e3);
        int o = i * 9;
        k.m[i] = have ? float3x3(float3(ms[o], ms[o + 1], ms[o + 2]), float3(ms[o + 3], ms[o + 4], ms[o + 5]), float3(ms[o + 6], ms[o + 7], ms[o + 8]))
                      : float3x3(1.0);
        float2 d = uv - k.c[i].xy;
        float b = (gcLE + gcR1 + gcR2) * uS * 1.03;
        k.on[i] = have && dot(d, d) < b * b;
        seen += k.on[i] ? 1.0 : 0.0;
    }

    float3 col = float3(0.0);
    float2 g = uv - glare.xy;
    float r2 = dot(g, g), s2 = uS * uS;
    float3 gc = gcPal(uGU);
    float core = exp(-r2 / (0.0012 * s2)), bloom = exp(-r2 / (0.04 * s2)) * 0.5 + exp(-r2 / (0.5 * s2)) * 0.17;
    float streak = exp(-g.y * g.y / (0.00022 * s2)) * exp(-g.x * g.x / (0.4 * s2)) * 0.8;
    float rad = length(uv - arc.xy) - arc.z;
    float u0 = gcAlong(uv, arc, span);
    col += gcPal(u0) * exp(-rad * rad / (0.11 * s2)) * 0.06 * gcStep(0.0, 0.06, u0) * gcStep(1.0, 0.94, u0);
    float3 back = (float3(1.0) * core * 1.1 + mix(gc, float3(1.0), 0.35) * bloom + mix(gc, float3(1.0), 0.6) * streak) * uGI;

    if (seen > 0.5) {
        float z0 = (gcLE + gcR1 + gcR2) * uS * 1.25 + 0.35;
        float3 ro = float3(uv, z0), rd = float3(0.0, 0.0, -1.0);
        float t = 0.0, tmax = 2.0 * z0, sg = 1.0, tr = 1.0;
        float3 acc = float3(0.0);
        int hits = 0;
        float tin = 0.0;
        for (int i = 0; i < 112; i++) {
            float3 p = ro + rd * t;
            float d = gcMap(p, k) * sg;
            if (d < 0.001) {
                // land on the surface itself (three short steps): a hit taken a hair early or late draws rings at the bends
                t += d; d = gcMap(ro + rd * t, k) * sg; t += d; d = gcMap(ro + rd * t, k) * sg; t += d; p = ro + rd * t;
                float3 n = gcNormal(p, k);
                float ndv = abs(dot(n, rd)), x = 1.0 - ndv;
                // the very edge of a tube turns away from the eye and goes dark, as glass does
                float e = gcStep(0.02, 0.3, ndv);
                float fr = pow(x, 3.0), ed = pow(x, 6.0), wd = pow(x, 1.6);
                float u = gcAlong(p.xy, arc, span);
                float3 nn = n * sg;
                float3 rf = reflect(rd, nn);
                float film = u + 0.13 * nn.y - 0.08 * nn.x + 0.2 * (wd - 0.35);
                float3 c;
                if (sg > 0.0) {
                    float key = pow(max(dot(rf, normalize(float3(0.25, 0.8, 0.55))), 0.0), 22.0);
                    c = (gcPal(film) * (wd * 0.42 + fr * 1.25 + ed * 3.4) + gcEnv(rf, u) * (0.2 + 0.8 * fr) + mix(gcPal(u), float3(1.0), 0.7) * key * 0.8) * e;
                } else {
                    // the far wall, seen through the near one: a second, softer rim inside the first
                    c = (gcPal(film + 0.12) * (pow(x, 2.2) * 0.8 + ed * 1.5) + gcEnv(rf, u) * 0.14) * e;
                }
                float3 lp = glare + float3(0.0, 0.0, 0.42 * uS) - p;
                float ld = length(lp);
                lp /= ld;
                float near = exp(-ld * ld / (0.34 * s2));
                float sp = pow(max(dot(rf, lp), 0.0), 60.0) * 3.2 + pow(max(dot(nn, lp), 0.0), 3.0) * 0.22;
                c += (mix(gcPal(u), float3(1.0), 0.78) * (sp + fr * 1.7 + ed * 3.0) + float3(1.0) * ed * 2.2) * e * near * uGI * (sg > 0.0 ? 1.0 : 0.5);
                if (sg < 0.0) {
                    // the body: a faint colour that deepens with the thickness of glass the ray crossed
                    float len = (t - tin) / uS;
                    acc += tr * gcPal(u + 0.04) * (1.0 - exp(-len * 5.5)) * (0.085 + 0.3 * near * uGI);
                    tr *= exp(-len * 2.2);
                } else {
                    tin = t;
                }
                acc += tr * c;
                tr *= 1.0 - 0.5 * fr * e;
                sg = -sg;
                t += 0.004;
                hits++;
                if (hits >= 6 || tr < 0.04) break;
            } else {
                t += max(d * 0.94, 0.0011);
            }
            if (t > tmax) break;
        }
        col += acc;
        back *= mix(1.0, 0.5, clamp(float(hits) * 0.5, 0.0, 1.0));
    }
    col += back;
    col = 1.0 - exp(-col * 1.15);
    // light on nothing: where there is no glass, what is behind shows through (premultiplied)
    float a = clamp(max(col.r, max(col.g, col.b)) * 1.25, 0.0, 1.0);
    return half4(half3(col), half(a));
}
