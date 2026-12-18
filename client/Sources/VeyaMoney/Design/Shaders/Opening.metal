// The app's opening, the website's exactly: web/src/components/Intro.tsx, its GLSL written as Metal. The icon, made of
// light, opens out onto the glass chain. Its motion is tuned by hand: leave the timings, and change both together.
#include <metal_stdlib>
using namespace metal;

constant float opPi = 3.14159265;
// A link: half its straight run, its bend, its tube (as GlassChain.metal).
constant float opLE = 0.29;
constant float opR1 = 0.24;
constant float opR2 = 0.09;
// The clock, in seconds: the icon gathers, its edge lets go, its middle this long after, each dot's way to the chain.
constant float opArrive = 1.0;
constant float opLeave = 1.05;
constant float opSpread = 0.42;
constant float opFlight = 1.15;

/// Every field is a float4, so Swift lays it out the same way (`OpeningUniforms`).
struct OpeningUniforms {
    float4 view;   // the window's width and height in points, pixels a point, how much larger the dots are drawn
    float4 arc;    // the circle the links sit on: centre x, y, radius; the links' scale
    float4 clock;  // where the chain enters and leaves the frame, the time, the icon's side in points
    float4 light;  // how much of the dots is left, where the glare is, how bright
};

struct OpeningDot {
    float4 position [[position]];
    float size [[point_size]];
    float3 light;
};

static float3 opPal(float u) {
    u = clamp(u, 0.0f, 1.0f);
    float3 a = float3(1.0, 0.42, 0.14), b = float3(1.0, 0.2, 0.2), c = float3(0.92, 0.1, 0.38),
           d = float3(0.25, 0.28, 1.0), e = float3(0.12, 0.66, 0.68);
    return u < 0.3 ? mix(a, b, u / 0.3f)
         : u < 0.5 ? mix(b, c, (u - 0.3f) / 0.2f)
         : u < 0.7 ? mix(c, d, (u - 0.5f) / 0.2f)
         : mix(d, e, clamp((u - 0.7f) / 0.24f, 0.0f, 1.0f));
}

static float opRnd(float x) { return fract(sin(x * 12.9898f) * 43758.5453f); }

/// GLSL's mod: never negative for a positive `y`.
static float opMod(float x, float y) { return x - y * floor(x / y); }

static float2 opSwirl(float2 p, float t) {
    return float2(sin(p.y * 1.7f + t) + cos(p.x * 2.1f - t * 0.7f), sin(p.x * 1.3f - t * 0.8f) + cos(p.y * 1.9f + t * 0.6f)) * 0.5f;
}

/// A place on a link: `s` of the way along its centre line (up one straight, over the top bend, down, round the
/// bottom), `round` of the way round its tube. `turn` is the link's three columns, as the glass reads them.
static float3 opOnLink(float3 centre, float3 m0, float3 m1, float3 m2, float s, float round, float scale) {
    float straight = 2.0f * opLE, bend = opPi * opR1, d = s * (2.0f * straight + 2.0f * bend);
    float2 c, n;
    if (d < straight) {
        c = float2(opR1, -opLE + d);
        n = float2(1.0, 0.0);
    } else if (d < straight + bend) {
        float a = (d - straight) / opR1;
        n = float2(cos(a), sin(a));
        c = float2(0.0, opLE) + n * opR1;
    } else if (d < 2.0f * straight + bend) {
        c = float2(-opR1, opLE - (d - straight - bend));
        n = float2(-1.0, 0.0);
    } else {
        float a = opPi + (d - 2.0f * straight - bend) / opR1;
        n = float2(cos(a), sin(a));
        c = float2(0.0, -opLE) + n * opR1;
    }
    float a2 = round * 2.0f * opPi;
    float3 local = float3(c + n * cos(a2) * opR2, sin(a2) * opR2) * scale;
    return centre + float3(dot(m0, local), dot(m1, local), dot(m2, local));
}

/// `icons`: where a dot sits in the icon (half the square = 1, y up), how far in from the edge (0 rim … 1 middle), its
/// light. `goals`: its link (-1: dust), how far along the link, how far round the tube, a seed. `centres` one a link,
/// `turns` three a link.
vertex OpeningDot openingDotVertex(uint id [[vertex_id]],
                                   device const float4 *icons [[buffer(0)]],
                                   device const float4 *goals [[buffer(1)]],
                                   constant OpeningUniforms &k [[buffer(2)]],
                                   constant float4 *centres [[buffer(3)]],
                                   constant float4 *turns [[buffer(4)]]) {
    float4 aIcon = icons[id], aGoal = goals[id];
    float2 view = k.view.xy;
    float T = k.clock.z, side = k.clock.w;
    float fade = k.light.x, glareU = k.light.y, glareI = k.light.z;
    float seed = aGoal.w;
    float s2 = opRnd(seed * 7.31f + 1.7f), s3 = opRnd(seed * 3.17f + 2.9f);
    float2 mid = view * 0.5f;
    bool dust = aGoal.x < -0.5f;

    // the icon: the whole of it easing down to size as it comes in, its dots drawing together on one long ease-out
    float arrive = clamp((T - s2 * 0.18f) / opArrive, 0.0f, 1.0f);
    float settled = 1.0f - pow(1.0f - arrive, 4.0f);
    float2 drift = float2(cos(s3 * 6.283f), sin(s3 * 6.283f)) * (1.0f - settled) * side * 0.22f;
    float2 icon = mid + float2(aIcon.x, -aIcon.y) * side * 0.5f * (1.0f + (1.0f - settled) * 0.16f) + drift;

    // the way out: from the rim inward, each at its own pace; slow away, fastest past half way, easing home
    float sway = sin(atan2(aIcon.y, aIcon.x) * 2.0f + aIcon.z * 3.0f);
    float leave = opLeave + pow(aIcon.z, 0.8f) * opSpread + s2 * 0.06f;
    float t = clamp((T - leave) / (opFlight * (0.92f + 0.1f * sway + 0.14f * s3)), 0.0f, 1.0f);
    float away = pow(t, 2.6f), home = pow(1.0f - t, 1.7f);
    float e = away / (away + home + 1e-6f);

    float2 goal;
    float u, front = 1.0;
    if (!dust) {
        int i = int(aGoal.x + 0.5f);
        float3 w = opOnLink(centres[i].xyz, turns[i * 3].xyz, turns[i * 3 + 1].xyz, turns[i * 3 + 2].xyz, aGoal.y, aGoal.z, k.arc.w);
        // half the window's height = 1, y up
        goal = float2(mid.x + w.x * mid.y, mid.y - w.y * mid.y);
        u = clamp((atan2(w.x - k.arc.x, w.y - k.arc.y) - k.clock.x) / (k.clock.y - k.clock.x), 0.0f, 1.0f);
        front = smoothstep(-0.32f, 0.32f, w.z);
    } else {
        float2 dir = normalize(float2(aIcon.x, -aIcon.y) + float2(s2 - 0.5f, s3 - 0.5f) * 0.7f + 1e-4f);
        goal = mid + dir * (0.3f + 0.7f * s3) * length(view) * 0.55f + float2(0.0, -80.0f * s2);
        u = s2;
    }

    // round the middle, the way the chain turns: it draws back a touch, swings round, out past its place and in
    float2 p0 = icon - mid, p1 = goal - mid;
    float a0 = atan2(p0.y, p0.x), a1 = atan2(p1.y, p1.x);
    float most = 1.05f + 0.75f * aIcon.z;
    float turn = opMod(a1 - a0 - most + opPi, 2.0f * opPi) + most - opPi;
    float back = sin(opPi * clamp(t * 2.5f, 0.0f, 1.0f));
    float crest = sin(opPi * e);
    float a = a0 + turn * e - 0.1f * back;
    float r = mix(length(p0), length(p1), pow(e, 1.35f)) * (1.0f - 0.07f * back) + crest * side * (0.28f + 0.4f * s3);
    float2 pos = mid + float2(cos(a), sin(a)) * r;
    // the air it crosses moves too, and carries neighbours the same way
    pos += opSwirl(pos / 170.0f + 7.0f, T * 0.7f) * 22.0f * crest;

    // its light: the icon's white, warming in flight, the chain's colour once home, lit from the front
    float3 tone = dust ? mix(float3(1.0, 0.38, 0.12), float3(1.0, 0.72, 0.45), s3) : mix(opPal(u), float3(1.0), 0.22f);
    float land = dust ? 0.4f * (1.0f - smoothstep(0.55f, 1.0f, e)) : 0.38f + 0.8f * front;
    float3 col = mix(float3(1.0, 0.97, 0.93) * aIcon.w, tone * land, smoothstep(0.05f, 0.5f, e));
    col += tone * crest * 0.55f;
    if (!dust) {
        float off = (u - glareU) / 0.07f;
        col += mix(tone, float3(1.0), 0.55f) * exp(-off * off) * glareI * smoothstep(0.85f, 1.0f, e) * 2.4f;
    }
    // only some of the ₹'s points draw the icon, so its dots stay crisp; the rest join on the way out
    float draws = aIcon.w > 0.5f ? step(s3, 0.15f) : 1.0f;
    col *= mix(draws, 1.0f, smoothstep(0.08f, 0.45f, e));
    col *= smoothstep(0.0f, 0.6f, arrive) * fade;
    // a breath on the hold
    col *= 1.0f + 0.18f * sin(T * 5.0f + s2 * 6.283f) * (1.0f - e) * smoothstep(0.7f, 1.0f, arrive);

    float size = mix(1.5f, dust ? 1.3f : mix(1.25f, 2.3f, front), smoothstep(0.0f, 1.0f, e)) * (1.0f + 1.3f * crest);

    OpeningDot out;
    out.position = float4(pos / view * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
    out.size = max(size * k.view.w * k.view.z, 1.0f);
    out.light = col;
    return out;
}

fragment float4 openingDotFragment(OpeningDot in [[stage_in]], float2 at [[point_coord]]) {
    float d = length(at - 0.5f) * 2.0f;
    float3 c = in.light * (1.0f - smoothstep(0.35f, 1.0f, d));
    return float4(c, max(c.r, max(c.g, c.b)));
}

struct OpeningScreen {
    float4 position [[position]];
    float2 uv;
};

/// One triangle over the whole window.
vertex OpeningScreen openingScreenVertex(uint id [[vertex_id]]) {
    float2 p = float2(float((id << 1) & 2), float(id & 2));
    OpeningScreen out;
    out.position = float4(p * 2.0f - 1.0f, 0.0, 1.0);
    // Metal's textures start at the top
    out.uv = float2(p.x, 1.0f - p.y);
    return out;
}

fragment float4 openingBlurFragment(OpeningScreen in [[stage_in]], texture2d<float> tex [[texture(0)]],
                                    constant float4 &k [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 c = tex.sample(s, in.uv) * 0.227027f;
    c += (tex.sample(s, in.uv + k.xy * 1.3846f) + tex.sample(s, in.uv - k.xy * 1.3846f)) * 0.3162162f;
    c += (tex.sample(s, in.uv + k.xy * 3.2308f) + tex.sample(s, in.uv - k.xy * 3.2308f)) * 0.0702703f;
    return c;
}

/// The black under the glow; where the black has lifted, only the glow's own light covers what is beneath.
/// `k`: how much of the black is left, the glow's gain.
fragment float4 openingComposeFragment(OpeningScreen in [[stage_in]], texture2d<float> tex [[texture(0)]],
                                       constant float4 &k [[buffer(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float3 g = tex.sample(s, in.uv).rgb * k.y;
    float3 c = float3(0.039, 0.039, 0.047) * k.x + g;
    return float4(c, max(k.x, max(g.r, max(g.g, g.b))));
}
