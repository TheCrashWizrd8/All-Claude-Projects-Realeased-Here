#version 300 es
precision highp float;
#define float2 vec2
#define float3 vec3
#define float4 vec4
#define saturate(x) clamp((x), 0.0, 1.0)
#define atan2(y, x) atan((y), (x))
uniform float u_p[24];
uniform float u_time;
uniform float u_seed;
uniform float u_aspect;
uniform float u_engine;
uniform vec2 u_res;
out vec4 fragColor;

// Vista scene engines.
// Written in a small dialect that compiles as both Metal (the app) and WebGL2 GLSL (local previews):
// float2/3/4 types, float literals everywhere (2.0 not 2), no matrices, no global constants (use #define),
// scalar smoothstep/step edges, saturate() for 0…1 clamps. tools/gen-shaders.py wraps it for each language.
// uv: 0…1 with y up. p: uv with x scaled by aspect (so circles stay round).

#define PI 3.14159265
#define TAU 6.2831853

struct SceneIn {
    float time; float seed; float aspect; float engine;
    float season; float timeOfDay; float wind; float sway; float glow; float fog; float clouds; float precipitation;
    float particles; float rays; float hue; float saturation; float brightness; float speed; float density; float drift;
    float colorA; float colorB; float pulse; float aurora; float water; float vignette;
};

// ---------- noise ----------
float hash11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash21(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, float3(p3.y, p3.z, p3.x) + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float2 hash22(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, float3(p3.y, p3.z, p3.x) + 33.33);
    return fract(float2((p3.x + p3.y) * p3.z, (p3.x + p3.z) * p3.y));
}
float vnoise(float2 p) {
    float2 i = floor(p); float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i); float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0)); float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float vnoise1(float x) { float i = floor(x); float f = fract(x); return mix(hash11(i), hash11(i + 1.0), f * f * (3.0 - 2.0 * f)); }
float fbm(float2 p, int octaves) {
    float v = 0.0; float a = 0.5;
    for (int i = 0; i < 8; i++) {
        if (i >= octaves) { break; }
        v += a * vnoise(p);
        p = p * 2.03 + float2(17.1, 9.2);
        a *= 0.5;
    }
    return v;
}
float ridged(float2 p, int octaves) {
    float v = 0.0; float a = 0.5; float w = 1.0;
    for (int i = 0; i < 8; i++) {
        if (i >= octaves) { break; }
        float n = 1.0 - abs(vnoise(p) * 2.0 - 1.0);
        n = n * n * w;
        w = saturate(n * 1.6);
        v += a * n;
        p = p * 2.1 + float2(5.3, 1.7);
        a *= 0.5;
    }
    return v;
}
float fmodp(float x, float y) { return x - y * floor(x / y); }

// ---------- colour ----------
float3 hsv(float h, float s, float v) {
    float3 k = fract(float3(h, h, h) + float3(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0;
    return v * mix(float3(1.0, 1.0, 1.0), saturate(abs(k) - 1.0), s);
}
float luma(float3 c) { return dot(c, float3(0.299, 0.587, 0.114)); }
float3 hueShift(float3 c, float h) {
    float a = h * TAU; float3 k = float3(0.57735, 0.57735, 0.57735); float ca = cos(a);
    return c * ca + cross(k, c) * sin(a) + k * dot(k, c) * (1.0 - ca);
}
float3 screenBlend(float3 a, float3 b) { return 1.0 - (1.0 - a) * (1.0 - b); }

// Weights for spring, summer, autumn, winter from the continuous season (0…4, circular).
float4 seasonWeights(float season) {
    float s = fmodp(season, 4.0);
    float4 d = abs(float4(s, s, s, s) - float4(0.0, 1.0, 2.0, 3.0));
    d = min(d, 4.0 - d);
    return saturate(1.0 - d);
}
float3 bySeason(float4 w, float3 spring, float3 summer, float3 autumn, float3 winter) {
    return spring * w.x + summer * w.y + autumn * w.z + winter * w.w;
}

// ---------- sky (shared by every landscape) ----------
struct SkyInfo {
    float3 zenith; float3 horizon; float3 sunCol; float2 sunPos; float2 moonPos;
    float elev; float day; float golden; float overcast; float light; float3 lightCol;
};

SkyInfo skyInfo(SceneIn s, float horizonY) {
    SkyInfo k;
    float tod = fmodp(s.timeOfDay, 1.0);
    k.elev = sin((tod - 0.25) * TAU);                         // -1 midnight, 0 sunrise/sunset, 1 noon
    k.day = smoothstep(-0.18, 0.22, k.elev);
    k.golden = exp(-abs(k.elev - 0.04) * 7.0) * smoothstep(-0.25, -0.02, k.elev);
    k.overcast = saturate((s.clouds - 0.55) * 2.2) + s.precipitation * 0.5;
    k.overcast = saturate(k.overcast);
    float3 zDay = float3(0.16, 0.38, 0.80); float3 hDay = float3(0.62, 0.78, 0.93);
    float3 zNight = float3(0.018, 0.030, 0.085); float3 hNight = float3(0.055, 0.085, 0.170);
    float3 zGold = float3(0.28, 0.27, 0.52); float3 hGold = float3(1.00, 0.52, 0.24);
    k.zenith = mix(zNight, zDay, k.day); k.horizon = mix(hNight, hDay, k.day);
    k.zenith = mix(k.zenith, zGold, k.golden * 0.75); k.horizon = mix(k.horizon, hGold, k.golden * 0.85);
    float3 grey = float3(0.55, 0.58, 0.62) * (0.15 + 0.85 * k.day);
    k.zenith = mix(k.zenith, grey * 0.8, k.overcast * 0.85); k.horizon = mix(k.horizon, grey, k.overcast * 0.8);
    k.sunCol = mix(float3(1.0, 0.42, 0.14), float3(1.0, 0.95, 0.86), smoothstep(0.0, 0.45, k.elev));
    float sx = 0.5 + (tod - 0.5) * 1.5;
    k.sunPos = float2(s.aspect * sx, horizonY + k.elev * 0.62);
    float mx = 0.5 + (fmodp(tod + 0.5, 1.0) - 0.5) * 1.5;
    k.moonPos = float2(s.aspect * mx, horizonY - k.elev * 0.5);
    k.light = (0.16 + 0.84 * k.day) * (0.55 + 0.6 * s.glow) * (1.0 - 0.45 * k.overcast);
    k.lightCol = mix(float3(0.42, 0.52, 0.85) * 0.55, float3(1.0, 1.0, 1.0), k.day) * k.light;
    k.lightCol = mix(k.lightCol, k.lightCol * k.sunCol * 1.25, k.golden * 0.6);
    return k;
}

float stars(float2 p, float t) {
    float2 g = p * 70.0; float2 c = floor(g); float2 f = fract(g) - 0.5;
    float r = hash21(c);
    if (r < 0.955) { return 0.0; }
    float2 o = (hash22(c) - 0.5) * 0.6;
    float d = length(f - o);
    float tw = 0.65 + 0.35 * sin(t * (1.5 + r * 3.0) + r * 60.0);
    return smoothstep(0.1, 0.0, d) * tw * (0.25 + 0.75 * pow((r - 0.955) / 0.045, 2.0));
}

float cloudField(float2 q, float cover) {
    float n = fbm(q, 5);
    n = fbm(q + float2(n * 1.6, n * 0.8), 6);
    float th = 0.70 - cover * 0.45;
    return smoothstep(th, th + 0.22, n);
}

float3 auroraLight(float2 uv, float2 p, float t, float amt) {
    float3 acc = float3(0.0, 0.0, 0.0);
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float y0 = 0.60 + fi * 0.075 + 0.055 * sin(p.x * 1.2 + t * 0.12 + fi * 2.1) + 0.06 * (vnoise(float2(p.x * 1.8 + t * 0.07, fi * 7.0)) - 0.5);
        float d = uv.y - y0;
        float band = smoothstep(-0.015, 0.01, d) * exp(-max(d, 0.0) * 7.0);
        float streak = 0.35 + 0.65 * vnoise(float2(p.x * 22.0 + t * 0.25 + fi * 3.0, fi));
        float3 col = mix(float3(0.15, 1.0, 0.55), float3(0.55, 0.25, 0.95), saturate(d * 5.0 + fi * 0.15));
        acc += col * band * streak * (0.55 - fi * 0.12);
    }
    return acc * amt;
}

float3 skyColor(float2 uv, float2 p, SceneIn s, SkyInfo k, float horizonY, float t) {
    float hy = max(uv.y - horizonY, 0.0);
    float3 c = mix(k.horizon, k.zenith, pow(saturate(hy / (1.0 - horizonY)), 0.55));
    // sun glow and disc
    float ds = length(p - k.sunPos);
    float sunUp = smoothstep(-0.12, 0.02, k.elev);
    c += k.sunCol * exp(-ds * 3.2) * 0.55 * sunUp * (0.6 + s.glow) * (1.0 - 0.7 * k.overcast);
    c += k.sunCol * smoothstep(0.03, 0.024, ds) * 2.0 * sunUp * (1.0 - 0.9 * k.overcast);
    c += k.sunCol * exp(-ds * 14.0) * 0.5 * sunUp * (1.0 - 0.8 * k.overcast);
    // night: stars and moon
    float night = 1.0 - k.day;
    c += float3(0.9, 0.92, 1.0) * stars(p + float2(t * 0.002, 0.0), t) * night * (1.0 - k.overcast) * (0.4 + 0.6 * saturate(hy * 3.0)) * (0.5 + s.particles);
    float2 mw = p - float2(s.aspect * 0.3, 0.9);
    float band = exp(-abs(mw.x * 0.45 + mw.y * 0.9) * 7.0) * fbm(p * 5.0 + 3.0, 5);
    c += float3(0.55, 0.6, 0.8) * band * 0.22 * night * (1.0 - k.overcast) * saturate(hy * 4.0) * (0.4 + s.particles);
    float dm = length(p - k.moonPos);
    c += float3(0.85, 0.88, 1.0) * (smoothstep(0.032, 0.026, dm) * 0.9 + exp(-dm * 9.0) * 0.12) * night * (1.0 - k.overcast);
    // aurora
    c += auroraLight(uv, p, t, s.aurora * night);
    // clouds, in perspective towards the horizon
    float persp = 1.0 / (hy + 0.12);
    float2 q = float2(p.x * persp * 0.35 + t * (0.01 + s.wind * 0.05), persp * 0.9);
    float cl = cloudField(q, s.clouds) * smoothstep(0.0, 0.06, hy);
    float shade = cloudField(q + float2(0.06, -0.04), s.clouds);
    float3 lit = mix(float3(1.0, 1.0, 1.0) * (0.25 + 0.75 * k.day), k.sunCol * 1.1, k.golden * 0.8);
    float3 dark = mix(k.zenith * 0.7, float3(0.18, 0.19, 0.23) * (0.2 + 0.8 * k.day), k.overcast);
    float3 cloudCol = mix(lit, dark, saturate(shade * 0.85 + k.overcast * 0.5));
    cloudCol += k.sunCol * exp(-ds * 4.0) * 0.6 * sunUp;
    c = mix(c, cloudCol, cl * 0.92);
    return c;
}

// ---------- shared effects ----------
// Light shafts from the sun, faked with angular noise.
float lightShafts(float2 p, SkyInfo k, float t) {
    float2 d = p - k.sunPos;
    float ang = atan2(d.y, d.x);
    float n = vnoise(float2(ang * 7.0, t * 0.04)) * 0.65 + vnoise(float2(ang * 15.0 + 3.0, t * 0.06)) * 0.35;
    float len = length(d);
    float fall = exp(-len * 1.1) * smoothstep(0.03, 0.3, len);
    return smoothstep(0.32, 0.95, n) * fall * smoothstep(-0.1, 0.1, k.elev);
}

// Falling or floating particles. kind: 0 petals, 1 dust motes, 2 leaves, 3 snow, 4 fireflies, 5 bokeh.
float3 particleLayer(float2 p, float t, float amount, float windX, float4 w, float night, float3 sunCol, float3 base) {
    float3 c = base;
    if (amount < 0.01) { return c; }
    // Fireflies belong to warm nights: none in winter, fewer in autumn. Winter nights keep their (dimmer) snow.
    float nf = night * (1.0 - w.w) * (1.0 - 0.6 * w.z);
    for (int L = 0; L < 3; L++) {
        float fl = float(L);
        float scale = 5.0 + fl * 4.0;
        float fall = (0.12 + 0.05 * fl) * (1.0 - nf * 0.9) * (1.0 - w.y * 0.7) + w.w * 0.05;
        float2 q = p * scale + float2(t * windX * (0.6 + fl * 0.3), t * fall * scale * 0.5);
        q.x += sin(q.y * 0.7 + t * 0.8) * 0.3;
        float2 cell = floor(q); float2 f = fract(q) - 0.5;
        float r = hash21(cell + fl * 17.0);
        if (r > amount * 0.9) { continue; }
        float2 o = (hash22(cell + 3.0) - 0.5) * 0.6;
        float2 d = f - o;
        float spin = t * (1.0 + r * 2.0) + r * 20.0;
        float2 rd = float2(d.x * cos(spin) - d.y * sin(spin), d.x * sin(spin) + d.y * cos(spin));
        float size = 0.06 + 0.05 * hash11(r * 91.0);
        float leaf = smoothstep(size, size * 0.6, length(rd * float2(1.0, 2.2)));
        float dot_ = smoothstep(size * 0.9, size * 0.2, length(d));
        float3 petal = mix(float3(1.0, 0.82, 0.88), float3(1.0, 0.97, 0.95), r);
        float3 autumnLeaf = mix(float3(0.85, 0.30, 0.06), float3(0.95, 0.70, 0.12), hash11(r * 13.0));
        float3 dust = float3(1.0, 0.86, 0.55);
        float3 snow = float3(0.95, 0.97, 1.0);
        float shape = leaf * (w.x + w.z) + dot_ * (w.y + w.w);
        float3 col = (petal * w.x + dust * w.y + autumnLeaf * w.z + snow * w.w) / max(w.x + w.y + w.z + w.w, 0.001);
        float alpha = shape * (0.35 + 0.25 * fl) * (w.y * 0.3 + (1.0 - w.y)) * (1.0 - w.y * step(0.35, r / max(amount, 0.01)));
        // fireflies replace the rest at night
        float blink = smoothstep(0.55, 1.0, sin(t * (1.3 + r) + r * 40.0));
        float fly = smoothstep(0.07, 0.0, length(d)) * blink;
        col = mix(col * (1.0 - 0.35 * night), float3(0.85, 1.0, 0.35), nf);
        alpha = mix(alpha, fly * 0.9 + smoothstep(0.3, 0.0, length(d)) * blink * 0.25, nf);
        c = mix(c, col, saturate(alpha) * (1.0 - nf)) + col * saturate(alpha) * nf;
    }
    return c;
}

float3 rainLayer(float2 p, float t, float amount, float windX, float3 c) {
    if (amount < 0.01) { return c; }
    float acc = 0.0;
    for (int L = 0; L < 2; L++) {
        float fl = float(L);
        float2 q = float2(p.x * (60.0 + fl * 40.0) + p.y * windX * 8.0, p.y * (3.0 + fl) + t * (3.5 + fl));
        float2 cell = floor(q); float2 f = fract(q);
        float r = hash21(cell);
        float streak = smoothstep(0.06, 0.0, abs(f.x - 0.5 - (r - 0.5) * 0.6)) * smoothstep(0.0, 0.3, f.y) * smoothstep(1.0, 0.6, f.y);
        acc += streak * step(r, amount) * (0.25 + 0.15 * fl);
    }
    return mix(c, float3(0.75, 0.8, 0.88), saturate(acc));
}

float3 snowLayer(float2 p, float t, float amount, float windX, float3 c) {
    if (amount < 0.01) { return c; }
    for (int L = 0; L < 3; L++) {
        float fl = float(L);
        float scale = 9.0 + fl * 7.0;
        float2 q = p * scale + float2(t * windX * 1.5 + sin(t * 0.5 + fl) * 0.5, t * (0.6 + fl * 0.25));
        float2 cell = floor(q); float2 f = fract(q) - 0.5;
        float r = hash21(cell + fl * 7.0);
        if (r > amount) { continue; }
        float2 o = (hash22(cell) - 0.5) * 0.7 + float2(sin(t * 1.3 + r * 30.0) * 0.12, 0.0);
        float flake = smoothstep(0.09 - fl * 0.02, 0.0, length(f - o));
        c = mix(c, float3(0.96, 0.97, 1.0), flake * (0.5 + 0.2 * fl));
    }
    return c;
}

// Applies weather on top of any landscape.
float3 weather(float3 c, float2 p, SceneIn s, float4 w, float t) {
    float windX = (s.wind + s.sway * 0.5) * 0.6;
    float snowAmt = s.precipitation * saturate(w.w * 1.6);
    float rainAmt = s.precipitation * (1.0 - saturate(w.w * 1.6));
    c = rainLayer(p, t, rainAmt, windX, c);
    c = snowLayer(p, t, snowAmt, windX, c);
    return c;
}

// ---------- forest ----------
// One row of trees on its own hill. Returns colour (rgb) and coverage (a).
float4 treeRow(float2 p, SceneIn s, SkyInfo k, float4 w, float layer, float baseY, float t, float3 fogCol, float sizeScale) {
    float depth = layer / 3.0;                              // 0 far … 1 near
    float n = mix(24.0, 3.4, sqrt(depth)) * (0.55 + s.density * 0.9) / sizeScale;
    float H = mix(0.11, 0.5, depth) * sizeScale;
    float x = p.x + s.drift * (0.02 + depth * 0.06) * sin(t * 0.03) + layer * 3.7;
    float cell = floor(x * n);
    float4 outc = float4(0.0, 0.0, 0.0, 0.0);
    float sunSide = clamp((k.sunPos.x - p.x) * 2.0, -1.0, 1.0);
    float gust = 0.6 + 0.4 * vnoise1(t * 0.35 + layer);
    float swayAmt = (s.wind * 0.6 * gust + s.sway * 1.1) * (0.5 + depth * 0.7);
    float fogAmt = saturate((1.0 - depth) * (0.25 + s.fog * 0.85));
    float3 leafSpring = float3(0.42, 0.66, 0.22); float3 leafSummer = float3(0.13, 0.36, 0.10);
    float3 leafAutumnA = float3(0.86, 0.36, 0.06); float3 leafAutumnB = float3(0.93, 0.68, 0.10);
    float3 pine = mix(float3(0.06, 0.20, 0.12), float3(0.08, 0.17, 0.13), w.w);
    float snowAmt = w.w * (0.5 + 0.5 * saturate(s.precipitation + 0.4));
    for (int j = -1; j <= 1; j++) {
        float c = cell + float(j);
        float r = hash11(c * 1.37 + layer * 31.0 + s.seed);
        if (hash11(c * 2.91 + layer * 7.0) < (0.12 - s.density * 0.1) * depth) { continue; }   // gaps
        float cx = (c + 0.2 + 0.6 * r) / n;
        // near rows leave a clearing in the middle, so the scene reads as a view through the forest
        float clearing = depth > 0.9 ? 0.48 : (depth > 0.6 ? 0.16 : 0.0);
        if (abs(cx - (s.aspect * 0.5 + x - p.x)) < clearing * sizeScale * (0.75 + 0.25 * r)) { continue; }
        float h = H * (0.7 + 0.6 * hash11(c * 4.1 + layer));
        float dx = x - cx;
        float dy = p.y - baseY;
        float yr = dy / h;
        if (yr < -0.05 || yr > 1.15) { continue; }
        float bend = swayAmt * yr * yr * h * 0.12 * sin(t * (1.1 + r * 0.8) + c * 1.7) + swayAmt * yr * yr * h * 0.05;
        dx -= bend;
        bool conifer = hash11(c * 3.3 + layer * 13.0) < mix(0.85, 0.35, depth);
        float3 col; float a = 0.0;
        if (conifer) {
            float tiers = 5.0 + 2.0 * r;
            float maxW = h * 0.30 * (1.0 - yr);
            float droop = 0.35 * pow(saturate(abs(dx) / max(h * 0.30 * (1.0 - yr) + 0.0001, 0.0001)), 2.0) / tiers;
            float tier = fract((yr + droop) * tiers + r);                       // 0 at the branch tips, 1 just under the next tier
            float fuzz = 0.86 + 0.28 * vnoise(float2(dx * 420.0 / h, yr * 70.0 + r * 9.0));
            float wdt = maxW * (0.45 + 0.55 * (1.0 - tier)) * fuzz;
            float inside = smoothstep(wdt, wdt - 0.0022, abs(dx)) * step(0.06, yr) * step(yr, 1.0);
            float trunk = smoothstep(h * 0.028, h * 0.022, abs(dx)) * step(yr, 0.12);
            a = max(inside, trunk);
            float side = dx / max(wdt, 0.0005);
            float lit = 0.55 + 0.25 * (1.0 - tier) + 0.25 * side * sunSide;
            col = pine * lit * (0.85 + 0.3 * vnoise(float2(dx * 300.0 / h, yr * 40.0)));
            float snowTop = smoothstep(0.55, 0.85, tier) * snowAmt * (0.6 + 0.4 * vnoise(float2(dx * 200.0 / h, yr * 30.0)));
            col = mix(col, float3(0.90, 0.93, 0.98) * (0.8 + 0.25 * lit), snowTop * inside);
            col = mix(col, float3(0.17, 0.11, 0.07), trunk * (1.0 - inside));
        } else {
            // trunk and branches (always there, seen when leaves are thin)
            float trunkW = h * 0.03 * (1.3 - yr);
            float trunk = smoothstep(trunkW, trunkW * 0.75, abs(dx + sin(yr * 9.0 + r * 5.0) * h * 0.01)) * step(yr, 0.58);
            float2 bp = float2(dx, dy - 0.42 * h) / h;
            float rr = length(bp);
            float ang = atan2(bp.x, bp.y);
            float k1 = 1.5 + r * 0.6;
            float da = abs(fract(ang * k1 / PI + 0.5 * vnoise1(rr * 5.0 + r * 9.0) + r) - 0.5) * PI / k1;
            float branch = smoothstep(0.018 * (1.0 - rr * 1.6) + 0.004, 0.002, da * rr) * step(rr, 0.5) * step(-0.05, bp.y);
            float k2 = 6.0 + r * 3.0;
            float da2 = abs(fract(ang * k2 / PI + 2.0 * vnoise1(rr * 13.0 + r * 4.0)) - 0.5) * PI / k2;
            float twig = smoothstep(0.004, 0.001, da2 * rr) * smoothstep(0.12, 0.25, rr) * step(rr, 0.5) * step(0.0, bp.y);
            float bare = saturate(w.w * 1.3 + 0.1);
            float wood = max(trunk, max(branch, twig * 0.8) * bare);
            // canopy: three overlapping clumps with a leafy edge
            float canopyD = 10.0;
            for (int b = 0; b < 3; b++) {
                float fb = float(b);
                float2 off = float2(hash11(c * 5.3 + fb * 1.7), hash11(c * 7.9 + fb * 3.1)) - 0.5;
                float2 ctr = float2(off.x * h * 0.55, (0.64 + off.y * 0.35) * h);
                float rad = h * (0.24 + 0.1 * hash11(c * 2.2 + fb));
                canopyD = min(canopyD, length(float2(dx - ctr.x, (dy - ctr.y) * 1.15)) / rad);
            }
            float clump = fbm(float2(dx, dy) * 22.0 / h + float2(r * 10.0, 3.0), 4);
            float d = canopyD + (clump - 0.5) * 0.8;
            float fill = 1.0 - w.w * 0.97 - w.z * 0.1;
            float leafy = smoothstep(1.0, 0.9, d) * smoothstep(1.0 - fill - 0.05, 1.0 - fill + 0.1, clump * 0.9 + 0.12);
            a = max(leafy, wood);
            float2 cc = float2(dx / (h * 0.4), (dy - 0.64 * h) / (h * 0.36));
            float shade = saturate(0.35 + clump * 0.9 - 0.25 + cc.x * sunSide * 0.25 + cc.y * 0.25 - d * 0.15);
            float tint = fbm(float2(dx, dy) * 9.0 / h + 7.0, 2);
            float3 autumn = mix(leafAutumnA, leafAutumnB, saturate(hash11(c * 9.1 + layer) * 0.8 + tint * 0.5 - 0.2));
            float3 leaf = bySeason(w, leafSpring, leafSummer, autumn, float3(0.30, 0.24, 0.20)) * (0.75 + 0.5 * tint);
            // blossom: fine flecks on the sunlit side, only in full spring
            float bn = vnoise(float2(dx, dy) * 150.0 / h + 7.0) * 0.7 + vnoise(float2(dx, dy) * 40.0 / h + 3.0) * 0.3;
            float blossom = w.x * w.x * smoothstep(0.62, 0.74, bn) * smoothstep(0.2, 0.6, shade);
            leaf = mix(leaf, float3(1.0, 0.86, 0.92), blossom * 0.7);
            col = leaf * (0.4 + 0.8 * shade);
            float3 bark = float3(0.20, 0.15, 0.11) * (0.75 + 0.25 * shade);
            col = mix(col, bark, wood * (1.0 - leafy));
            col = mix(col, float3(0.92, 0.94, 0.98), snowAmt * 0.5 * max(leafy, branch * bare) * smoothstep(0.3, 0.7, shade));
        }
        if (a > outc.a) { outc = float4(col, a); }
    }
    float3 rgb = outc.rgb * k.lightCol;
    rgb = mix(rgb, fogCol, fogAmt);
    return float4(rgb, outc.a);
}

float hillHeight(float x, float layer, float baseY) {
    return baseY + 0.025 * (vnoise1(x * 2.5 + layer * 11.0) - 0.5) + 0.012 * (vnoise1(x * 9.0 + layer * 5.0) - 0.5);
}

float3 forest(float2 uv, SceneIn s) {
    float t = s.time + s.seed * 13.0;
    float horizonY = 0.40;
    float2 p = float2(uv.x * s.aspect, uv.y);
    float4 w = seasonWeights(s.season);
    SkyInfo k = skyInfo(s, horizonY);
    float3 c = skyColor(uv, p, s, k, horizonY, t);
    float3 fogCol = mix(k.horizon, float3(0.75, 0.78, 0.82) * (0.2 + 0.8 * k.day), 0.35);
    float3 groundSpring = float3(0.30, 0.50, 0.18); float3 groundSummer = float3(0.18, 0.38, 0.12);
    float3 groundAutumn = float3(0.48, 0.34, 0.14); float3 groundWinter = float3(0.86, 0.89, 0.95);
    float3 ground = bySeason(w, groundSpring, groundSummer, groundAutumn, groundWinter);
    float3 lightCol = k.lightCol;
    // distant hills
    float farH = horizonY + 0.06 * fbm(float2(p.x * 1.3 + 4.0, 0.0), 4);
    if (p.y < farH) { c = mix(mix(ground * 0.5, fogCol, 0.75), c, 0.15); }
    // ground for each row
    for (int i = 0; i < 4; i++) {
        float L = float(i);
        float baseY = horizonY - 0.02 - L * 0.075;
        float hy = hillHeight(p.x, L, baseY);
        if (p.y < hy) {
            float depth = L / 3.0;
            float pz = 1.0 / (horizonY - p.y + 0.06);
            float gn = vnoise(float2(p.x * 9.0 * pz, pz * 3.0)) * 0.5 + vnoise(float2(p.x * 40.0 * pz, pz * 11.0)) * 0.5;
            float3 g = ground * lightCol * (0.72 + 0.4 * gn) * (0.85 + 0.25 * saturate(1.0 - pz * 0.08));
            c = mix(g, fogCol, saturate((1.0 - depth) * (0.25 + s.fog * 0.85)));
        }
    }
    // a stream winding down to the viewer
    if (s.water > 0.05) {
        float yy = horizonY - 0.04 - p.y;
        if (yy > 0.0) {
            float center = s.aspect * 0.5 + 0.18 * sin(yy * 9.0 + 1.3) * (0.4 + yy * 2.0);
            float width = (0.006 + yy * 0.35) * s.water;
            float dxw = abs(p.x - center);
            float inRiver = smoothstep(width, width * 0.85, dxw);
            float ripple = vnoise(float2(p.x * 30.0, p.y * 140.0 / (yy + 0.05) - t * 2.0));
            float3 refl = mix(k.horizon, k.zenith, 0.3 + 0.3 * ripple) * (0.65 + 0.35 * k.day);
            refl += k.sunCol * smoothstep(0.75, 0.95, ripple) * 0.35 * k.day;
            float3 ice = float3(0.80, 0.86, 0.93) * lightCol;
            refl = mix(refl, ice, w.w * 0.7);
            float bank = smoothstep(width * 1.25, width, dxw) * (1.0 - inRiver);
            c = mix(c, c * 0.6, bank);
            c = mix(c, refl, inRiver);
        }
    }
    // rows of trees, far to near
    for (int i = 0; i < 4; i++) {
        float L = float(i);
        float baseY = horizonY - 0.02 - L * 0.075;
        float4 tr = treeRow(p, s, k, w, L, hillHeight(p.x, L, baseY) - 0.004, t, fogCol, 1.0);
        c = mix(c, tr.rgb, tr.a);
    }
    // foreground grass
    {
        float windB = (s.wind * 0.6 + s.sway) * (0.6 + 0.4 * vnoise1(t * 0.5));
        float gy = 0.075 + 0.025 * vnoise1(p.x * 3.0);
        float yb = p.y / gy;
        float xb = (p.x + windB * 0.015 * yb * yb * sin(t * 1.7 + p.x * 4.0)) * 220.0;
        float bh = gy * (0.55 + 0.45 * hash11(floor(xb)));
        float blade = step(p.y, bh * (1.0 - abs(fract(xb) - 0.5) * 1.6));
        float base_ = step(p.y, gy * 0.45);
        float g = max(blade, base_);
        float3 grass = bySeason(w, float3(0.32, 0.55, 0.16), float3(0.16, 0.36, 0.08), float3(0.55, 0.42, 0.16), float3(0.88, 0.91, 0.96));
        grass *= (0.55 + 0.45 * p.y / gy) * lightCol;
        c = mix(c, grass, g * (1.0 - 0.6 * w.w * (1.0 - step(p.y, gy * 0.6))));
    }
    // overhanging branches in the top corners frame the view
    {
        float2 tl = float2(p.x, 1.0 - p.y);
        float2 tr = float2(s.aspect - p.x, 1.0 - p.y);
        float corner = min(length(tl * float2(0.75, 1.25)), length(tr * float2(0.75, 1.25)));
        float swayO = (s.wind * 0.6 + s.sway) * 0.008 * sin(t * 1.2 + p.y * 3.0);
        float2 lp = float2(p.x + swayO, p.y);
        float clumps = fbm(lp * 16.0, 5);
        float region = smoothstep(0.42, 0.14, corner);
        float v = clumps * 0.75 + region * 0.8 - 0.62;
        float fill = 1.0 - w.w * 0.9;
        float2 rl = float2(lp.x * 0.8 - lp.y * 0.6, lp.x * 0.6 + lp.y * 0.8);
        float alpha = smoothstep(0.0, 0.025, v) * (fill + (1.0 - fill) * smoothstep(0.55, 0.6, fbm(rl * 60.0, 3)) * region);
        float dapple = smoothstep(0.5, 0.75, fbm(rl * 30.0 + 3.0, 3));
        float3 leaf = bySeason(w, float3(0.35, 0.58, 0.18), float3(0.10, 0.28, 0.07), mix(float3(0.75, 0.28, 0.05), float3(0.88, 0.62, 0.10), clumps), float3(0.16, 0.12, 0.10));
        float3 lit = leaf * (0.18 + 0.35 * saturate(v * 3.0) + 0.6 * dapple * (1.0 - saturate(v * 2.0))) * (0.35 + 0.65 * k.light);
        lit += k.sunCol * dapple * 0.12 * k.day * (1.0 - saturate(v * 4.0));
        c = mix(c, lit, alpha);
    }
    // light shafts through the trees
    float shafts = lightShafts(p, k, t) * s.rays * (0.5 + s.fog) * (1.0 - k.overcast);
    c += k.sunCol * shafts * 0.3;
    c = particleLayer(p, t, s.particles, s.wind * 0.3 + 0.05, w, saturate((0.25 - k.elev) * 3.0), k.sunCol, c);
    c = weather(c, p, s, w, t);
    return c;
}

// ---------- mountain faces (shared by lake and mountains) ----------
// Colour of a mountain face at (x, y), illustration style: broad faces lit by the ridge's large-scale slope
// (slopeB, positive = ridge rising to the right), with gullies, a jagged snowcap and snow streaks.
float3 mountainFace(float x, float y, float top, float base, float amp, float L, float snowLine, float slopeB, SceneIn s, SkyInfo k, float4 w, float vegetation) {
    float sunDir = clamp((k.sunPos.x - x) * 1.2, -1.0, 1.0);
    float depthBelow = top - y;
    // Spurs and gullies run down the face from the ridge. Their sideways slope decides which side the sun lights,
    // so the face reads as rock ribs instead of a flat cut-out.
    float2 q = float2(x * 9.0 + L * 5.3 + s.seed * 0.37, depthBelow * 5.0 + x * 1.3);
    float sp = ridged(q, 4);
    float spX = ridged(q + float2(0.06, 0.0), 4) - ridged(q - float2(0.06, 0.0), 4);
    float nearRidge = smoothstep(amp * 0.35, 0.0, depthBelow);
    float face = clamp(-slopeB * 3.5 * sunDir * nearRidge - spX * 2.2 * sunDir, -1.0, 1.0);
    float lit = 0.6 + 0.4 * face - (1.0 - sp) * 0.12;
    float ridgeGlow = smoothstep(0.025, 0.0, depthBelow) * 0.15 * max(sunDir, 0.0);
    float alt = (y - base) / amp;
    float jag = (vnoise(float2(x * 22.0, y * 6.0 + L)) - 0.5) * 0.25;
    // Snow: a cap that reaches down the gullies in fingers, with dark ribs of rock showing through lower down.
    float tall = saturate((top - base) / amp);
    float cap = amp * (0.06 + snowLine) * (0.35 + 0.9 * tall * tall) * (0.75 + 0.5 * vnoise(float2(x * 7.0, L * 3.0)));
    float reach = cap * (0.4 + 1.2 * (1.0 - sp));
    float rag = (vnoise(float2(x * 40.0, y * 24.0)) - 0.5) * cap * 0.35;
    float snow = smoothstep(reach + rag, reach * 0.82 + rag, depthBelow);
    snow *= 1.0 - smoothstep(0.5, 0.72, sp) * smoothstep(cap * 0.08, cap * 0.45, depthBelow) * 0.9;
    float3 rock = mix(float3(0.42, 0.40, 0.42), float3(0.30, 0.27, 0.26), fbm(float2(x * 5.0, y * 9.0) + L, 3));
    float3 veg = bySeason(w, float3(0.26, 0.42, 0.18), float3(0.14, 0.30, 0.12), float3(0.52, 0.34, 0.12), float3(0.55, 0.58, 0.62));
    float vegAmt = smoothstep(0.45, 0.1, alt + jag) * vegetation;
    float3 surf = mix(rock, veg, vegAmt) * lit;
    float3 snowCol = mix(float3(0.50, 0.58, 0.78), float3(0.98, 0.98, 1.0), saturate(0.4 + 0.8 * face));
    float3 m = mix(surf, snowCol, snow) + ridgeGlow;
    m *= k.lightCol;
    return mix(m, m * k.sunCol * 1.35, k.golden * 0.6 * saturate(0.5 + face));
}

// ---------- lake ----------
float3 lakeBackdrop(float2 uv, float2 p, SceneIn s, SkyInfo k, float4 w, float horizonY, float t, bool reflected) {
    float3 c = skyColor(uv, p, s, k, horizonY, t);
    float3 fogCol = mix(k.horizon, float3(0.78, 0.80, 0.84) * (0.2 + 0.8 * k.day), 0.4);
    float3 lightCol = k.lightCol;
    // two mountain ridges
    for (int i = 0; i < 2; i++) {
        float L = float(i);
        float rn = max((ridged(float2(p.x * (0.9 + L * 0.8) + L * 7.0 + s.seed, 0.5), 5) - 0.18) / 0.6, 0.0);
        float ridge = horizonY + (0.30 - L * 0.13) * rn * rn + 0.012;
        if (uv.y < ridge) {
            float snowLine = mix(0.06, 0.45, w.w) + (1.0 - L) * 0.04;
            float rl = max((ridged(float2((p.x - 0.05) * (0.9 + L * 0.8) + L * 7.0 + s.seed, 0.5), 5) - 0.18) / 0.6, 0.0);
            float rr2 = max((ridged(float2((p.x + 0.05) * (0.9 + L * 0.8) + L * 7.0 + s.seed, 0.5), 5) - 0.18) / 0.6, 0.0);
            float slopeB = (rr2 * rr2 - rl * rl) * (0.30 - L * 0.13) / 0.1;
            float3 m = mountainFace(p.x, uv.y, ridge, horizonY, 0.3, L, snowLine, slopeB, s, k, w, 0.6);
            c = mix(m, fogCol, (0.45 - L * 0.2) * (0.5 + s.fog));
        }
    }
    // treeline on the far shore
    float tx = p.x * 75.0;
    float spikeA = (1.0 - abs(fract(tx) - 0.5) * 2.0) * (0.5 + 0.5 * hash11(floor(tx) + 3.0)) * step(0.15, hash11(floor(tx) + 9.0));
    float spikeB = (1.0 - abs(fract(tx + 0.5) - 0.5) * 2.0) * (0.4 + 0.5 * hash11(floor(tx + 0.5) + 5.0));
    float treeTop = horizonY + 0.004 + 0.032 * (0.4 + s.density) * max(spikeA, spikeB * 0.8);
    if (uv.y < treeTop) {
        float3 trees = bySeason(w, float3(0.12, 0.25, 0.10), float3(0.06, 0.18, 0.07), float3(0.40, 0.20, 0.06), float3(0.10, 0.14, 0.12)) * lightCol;
        c = mix(trees, fogCol, 0.35 * (0.4 + s.fog));
    }
    return c;
}

float3 lake(float2 uv, SceneIn s) {
    float t = s.time + s.seed * 13.0;
    float horizonY = 0.42;
    float2 p = float2(uv.x * s.aspect + s.drift * 0.05 * sin(t * 0.02), uv.y);
    float4 w = seasonWeights(s.season);
    SkyInfo k = skyInfo(s, horizonY);
    float3 c;
    if (uv.y >= horizonY) {
        c = lakeBackdrop(uv, p, s, k, w, horizonY, t, false);
    } else {
        float depth = horizonY - uv.y;
        float z = 1.0 / (depth + 0.02);
        float waves = (s.water * 0.6 + s.wind * 0.6 + s.sway * 0.8);
        float n1 = vnoise(float2(p.x * 6.0 * z * 0.12, z * 1.2 + t * 0.35));
        float n2 = vnoise(float2(p.x * 13.0 * z * 0.12 + 3.0, z * 2.6 - t * 0.5));
        float2 off = float2((n1 - 0.5) * 0.04, (n2 - 0.5) * 0.03) * waves * (0.3 + depth * 2.0);
        float2 ruv = float2(uv.x + off.x / s.aspect, horizonY + depth + off.y);
        float2 rp = float2(ruv.x * s.aspect + s.drift * 0.05 * sin(t * 0.02), ruv.y);
        float3 refl = lakeBackdrop(ruv, rp, s, k, w, horizonY, t, true);
        float fres = 0.55 + 0.45 * smoothstep(0.0, 0.3, 1.0 - depth * 2.5);
        float3 deep = mix(float3(0.02, 0.06, 0.08), float3(0.05, 0.16, 0.20), k.day) * k.light;
        c = mix(deep, refl * 0.88, fres);
        // sun glitter path
        float gl = smoothstep(0.82, 0.98, n2 * n1 * 2.2) * exp(-abs(p.x - k.sunPos.x) * (6.0 - depth * 4.0));
        c += k.sunCol * gl * smoothstep(-0.05, 0.1, k.elev) * (0.5 + waves) * (1.0 - k.overcast);
        // ice in winter
        float ice = saturate(w.w * 1.3 - 0.2) * (1.0 - s.water * 0.6);
        float2 g = p * float2(3.0, 9.0) * z * 0.15;
        float crack = smoothstep(0.03, 0.0, abs(vnoise(g * 3.0) - 0.5)) * 0.5;
        float3 iceCol = mix(float3(0.72, 0.80, 0.88), float3(0.90, 0.94, 0.98), vnoise(g)) * (0.2 + 0.8 * k.light);
        iceCol = mix(iceCol, refl, 0.3) - crack * 0.15;
        c = mix(c, iceCol, ice);
        // mist on the water
        float mist = fbm(float2(p.x * 2.0 + t * 0.03, depth * 18.0), 4) * exp(-depth * 9.0) * s.fog;
        c = mix(c, mix(k.horizon, float3(0.85, 0.87, 0.9), 0.4) * (0.3 + 0.7 * k.day), saturate(mist * 1.4));
    }
    float shafts = lightShafts(p, k, t) * s.rays * (0.4 + s.fog) * (1.0 - k.overcast) * step(horizonY, uv.y);
    c += k.sunCol * shafts * 0.25;
    c = particleLayer(p, t, s.particles * 0.6, s.wind * 0.3 + 0.05, w, saturate((0.25 - k.elev) * 3.0), k.sunCol, c);
    c = weather(c, p, s, w, t);
    return c;
}

// ---------- mountains ----------
float ridgeAt(float x, float L, float seed) {
    return max((ridged(float2(x * (0.55 + L * 0.45) + L * 9.3 + seed, L * 3.1), 6) - 0.18) / 0.62, 0.0);
}

float3 mountains(float2 uv, SceneIn s) {
    float t = s.time + s.seed * 13.0;
    float horizonY = 0.30;
    float2 p = float2(uv.x * s.aspect, uv.y);
    float4 w = seasonWeights(s.season);
    SkyInfo k = skyInfo(s, horizonY + 0.15);
    float3 c = skyColor(uv, p, s, k, horizonY + 0.15, t);
    float3 fogCol = mix(k.horizon, float3(0.74, 0.78, 0.84) * (0.2 + 0.8 * k.day), 0.3);
    float3 lightCol = k.lightCol;
    float layers = 4.0 + floor(s.density * 1.99);
    float sunSide = sign(k.sunPos.x - p.x);
    for (int i = 0; i < 5; i++) {
        float L = float(i);
        if (L >= layers) { break; }
        float dpt = L / max(layers - 1.0, 1.0);          // 0 far … 1 near
        float x = p.x + s.drift * (0.01 + dpt * 0.05) * sin(t * 0.02);
        float base = horizonY + 0.18 - dpt * 0.30;
        float amp = mix(0.34, 0.2, dpt);
        float h = base + amp * ridgeAt(x, L, s.seed);
        if (uv.y < h) {
            float snowLine = mix(0.12, 0.55, w.w) + (1.0 - dpt) * 0.06;
            float slopeB = (ridgeAt(x + 0.05, L, s.seed) - ridgeAt(x - 0.05, L, s.seed)) / 0.1 * amp;
            float3 m = mountainFace(x, uv.y, h, base, amp, L, snowLine, slopeB, s, k, w, 0.3 + 0.7 * dpt);
            float haze = saturate((1.0 - dpt) * (0.35 + s.fog * 0.7));
            c = mix(m, fogCol, haze);
        }
        // low cloud drifting just above this ridge
        float band = exp(-abs(uv.y - (base + amp * 0.35)) * 18.0);
        float cl = fbm(float2(x * 1.5 + t * (0.02 + s.wind * 0.04) + L * 5.0, uv.y * 6.0), 5);
        c = mix(c, fogCol * 1.05, saturate(band * smoothstep(0.5, 0.85, cl) * s.fog * 0.8));
    }
    // a wooded valley in front gives the peaks scale
    float3 ground = bySeason(w, float3(0.22, 0.38, 0.15), float3(0.12, 0.26, 0.10), float3(0.42, 0.30, 0.12), float3(0.84, 0.87, 0.93)) * lightCol;
    for (int i = 0; i < 2; i++) {
        float L = float(i) * 0.5 + 0.4;
        float baseY = 0.15 - float(i) * 0.08;
        float hy = hillHeight(p.x, L + 2.0, baseY);
        if (uv.y < hy) { c = mix(ground * (0.75 + 0.25 * vnoise(p * float2(30.0, 90.0))), fogCol, 0.35 - float(i) * 0.25); }
        float4 tr = treeRow(p, s, k, w, L, hy - 0.004, t, fogCol, 0.42);
        c = mix(c, tr.rgb, tr.a);
    }
    // storms: lightning
    float storm = saturate(s.clouds * 1.5 - 0.9) * saturate(s.precipitation * 1.5);
    float flashT = floor(t * 1.7);
    float flash = step(0.94, hash11(flashT + s.seed)) * exp(-fract(t * 1.7) * 8.0) * storm;
    c += float3(0.7, 0.75, 0.9) * flash * 0.6 * smoothstep(horizonY, 1.0, uv.y + 0.3);
    float shafts = lightShafts(p, k, t) * s.rays * (0.4 + s.fog) * (1.0 - k.overcast);
    c += k.sunCol * shafts * 0.28;
    c = weather(c, p, s, w, t);
    return c;
}

// ---------- sky ----------
float3 skyScene(float2 uv, SceneIn s) {
    float t = s.time + s.seed * 13.0;
    float horizonY = 0.10;
    float2 p = float2(uv.x * s.aspect + s.drift * 0.05 * sin(t * 0.02), uv.y);
    float4 w = seasonWeights(s.season);
    SkyInfo k = skyInfo(s, horizonY);
    // bigger, more sculpted clouds than the landscape sky
    float3 c = skyColor(uv, p, s, k, horizonY, t);
    float hy = max(uv.y - horizonY, 0.0);
    float2 q = float2(p.x * 0.9 + t * (0.006 + s.wind * 0.03), uv.y * 1.6 - t * 0.002);
    float big = cloudField(q * (1.0 + s.density), s.clouds * 0.9);
    float shade = cloudField(q * (1.0 + s.density) + float2(0.05, -0.05), s.clouds * 0.9);
    float3 lit = mix(float3(1.0, 1.0, 1.0) * (0.2 + 0.8 * k.day), k.sunCol * 1.15, k.golden * 0.85);
    float3 dark = mix(k.zenith * 0.6, float3(0.25, 0.27, 0.32) * (0.15 + 0.85 * k.day), 0.5);
    float3 cc = mix(lit, dark, saturate(shade * 0.9));
    float ds = length(p - k.sunPos);
    cc += k.sunCol * exp(-ds * 2.5) * 0.7 * smoothstep(-0.1, 0.05, k.elev) * (1.0 - big * 0.5);
    c = mix(c, cc, big * smoothstep(0.02, 0.2, hy) * 0.95);
    // silhouette of hills along the bottom
    float hill = horizonY + 0.05 * fbm(float2(p.x * 1.5, 0.0), 4);
    if (uv.y < hill) { c = mix(k.horizon * 0.25, float3(0.01, 0.012, 0.02), 0.6) * (0.4 + 0.6 * k.day); }
    float shafts = lightShafts(p, k, t) * s.rays * (1.0 - k.overcast * 0.6);
    c += k.sunCol * shafts * 0.3;
    c = weather(c, p, s, w, t);
    return c;
}

// ---------- abstract light ----------
float3 abstractLight(float2 uv, SceneIn s) {
    float t = s.time + s.seed * 13.0;
    float2 p = float2(uv.x * s.aspect, uv.y);
    float3 ca = hsv(s.colorA, 0.75, 1.0);
    float3 cb = hsv(s.colorB, 0.65, 1.0);
    float3 c = mix(ca * 0.05, cb * 0.16, saturate(uv.y + 0.25 * sin(t * 0.07 + uv.x * 2.0)));
    // soft haze
    float haze = fbm(p * 1.5 + float2(t * 0.02, -t * 0.015), 5);
    c += mix(ca, cb, haze) * haze * 0.25 * (0.4 + s.fog) * (0.5 + s.glow);
    // flowing ribbons of light
    for (int i = 0; i < 4; i++) {
        float fi = float(i);
        float y0 = 0.5 + 0.16 * sin(p.x * (1.1 + fi * 0.3) + t * (0.12 + fi * 0.04) + fi * 1.9)
                 + 0.12 * (fbm(float2(p.x * 0.8 + t * 0.04, fi * 3.0), 4) - 0.5) + (fi - 1.5) * 0.06;
        float d = abs(uv.y - y0);
        float width = mix(55.0, 14.0, s.glow) * (1.0 + s.sway * 0.5);
        float3 rc = mix(ca, cb, fi / 3.0);
        c += rc * exp(-d * width) * (0.18 + 0.35 * s.rays) * (1.0 + s.pulse * 1.5);
        c += rc * exp(-d * width * 0.15) * 0.04 * s.glow;
    }
    // drifting bokeh
    for (int L = 0; L < 3; L++) {
        float fl = float(L);
        float scale = mix(3.0, 8.0, fl / 2.0) * (0.6 + s.density * 0.8);
        float2 q = p * scale + float2(sin(t * 0.05 + fl) * 0.5, -t * (0.04 + fl * 0.02));
        float2 cell = floor(q); float2 f = fract(q) - 0.5;
        float r = hash21(cell + fl * 11.0);
        if (r > s.particles) { continue; }
        float2 o = (hash22(cell) - 0.5) * 0.5;
        float rad = mix(0.32, 0.14, fl / 2.0) * (0.6 + 0.4 * hash11(r * 7.0));
        float d = length(f - o);
        float disc = smoothstep(rad, rad * 0.86, d);
        float ring = smoothstep(rad * 0.75, rad, d) * disc;
        float tw = 0.55 + 0.45 * sin(t * (0.4 + r) + r * 30.0);
        float3 bc = mix(ca, cb, hash11(r * 3.7)) * (0.6 + 0.4 * tw);
        c += bc * (disc * 0.12 + ring * 0.12) * (1.0 - fl * 0.25) * (1.0 + s.pulse * 2.0) * (0.5 + s.glow);
    }
    // light from above
    float2 src = float2(s.aspect * 0.5, 1.25);
    float2 d = p - src;
    float ang = atan2(d.x, -d.y);
    float beams = smoothstep(0.5, 0.9, vnoise(float2(ang * 9.0, t * 0.03))) * exp(-length(d) * 0.9);
    c += mix(ca, cb, 0.5) * beams * s.rays * 0.45;
    return c;
}

// ---------- the frame ----------
float3 finishColor(float3 c, float2 uv, SceneIn s) {
    c *= 1.0 + s.pulse * 0.3;
    c = hueShift(c, s.hue);
    float l = luma(c);
    c = mix(float3(l, l, l), c, s.saturation);
    c *= s.brightness;
    float2 v = uv - 0.5;
    c *= 1.0 - s.vignette * dot(v * float2(1.0, 1.2), v * float2(1.0, 1.2)) * 1.8;
    c = max(c, float3(0.0, 0.0, 0.0));
    c = c / (1.0 + c * 0.25) * 1.25;                          // gentle highlight roll-off
    c += (hash21(uv * 1931.0 + fract(s.time) * 17.0) - 0.5) / 255.0;   // dither against banding
    return saturate(c);
}

float3 renderScene(float2 uv, SceneIn s) {
    float3 c;
    if (s.engine < 0.5) { c = forest(uv, s); }
    else if (s.engine < 1.5) { c = lake(uv, s); }
    else if (s.engine < 2.5) { c = mountains(uv, s); }
    else if (s.engine < 3.5) { c = skyScene(uv, s); }
    else { c = abstractLight(uv, s); }
    return finishColor(c, uv, s);
}


void main() {
    vec2 uv = gl_FragCoord.xy / u_res;
    SceneIn s;
    s.time = u_time;
    s.seed = u_seed;
    s.aspect = u_aspect;
    s.engine = u_engine;
    s.season = u_p[0];
    s.timeOfDay = u_p[1];
    s.wind = u_p[2];
    s.sway = u_p[3];
    s.glow = u_p[4];
    s.fog = u_p[5];
    s.clouds = u_p[6];
    s.precipitation = u_p[7];
    s.particles = u_p[8];
    s.rays = u_p[9];
    s.hue = u_p[10];
    s.saturation = u_p[11];
    s.brightness = u_p[12];
    s.speed = u_p[13];
    s.density = u_p[14];
    s.drift = u_p[15];
    s.colorA = u_p[16];
    s.colorB = u_p[17];
    s.pulse = u_p[18];
    s.aurora = u_p[19];
    s.water = u_p[20];
    s.vignette = u_p[21];
    fragColor = vec4(renderScene(uv, s), 1.0);
}
