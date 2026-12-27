#language slang 2026
// Snowfall shader for kitty custom shaders.
//
// Procedural six-armed white snowflakes rendered only on the terminal
// background. Text, the cursor and other foreground content are left
// untouched, so the flakes always appear behind characters.
// Every flake lives in a vertical column and falls continuously from the top
// of the viewport to the bottom, where it wraps back to the top. Flakes never
// wrap in the middle of a column, so they do not pop in or out mid-air.
//
// Each column contains a vertically periodic lattice of particles. Flakes can
// have different sizes/positions/orientations within the column, while sharing
// the same fall speed so the lattice remains stable. Layers use different
// column widths and vertical spacings to create depth.
//
// Tunables (static const values; can also be overridden from the pipeline):
//   TIME_SCALE     - overall speed multiplier for the falling snow
//   SNOW_COLOR     - linear RGB colour of the snowflakes
//   SNOW_INTENSITY - overall snow opacity multiplier
//   BG_TOLERANCE_START - background-colour distance where snow starts fading
//   BG_TOLERANCE_END   - background-colour distance where snow is fully hidden

import kitty_custom_shader_types;

static const float TIME_SCALE = 1.0f;
static const float3 SNOW_COLOR = float3(1.0f, 1.0f, 1.0f);
static const float SNOW_INTENSITY = 1.0f;
static const float BG_TOLERANCE_START = 0.001f;
static const float BG_TOLERANCE_END = 0.010f;

float2
hash22(float2 p) {
    float3 p3 = frac(float3(p.xyx) * float3(0.1031f, 0.1030f, 0.0973f));
    p3 += dot(p3, p3.yzx + 33.33f);
    return frac((p3.xx + p3.yz) * p3.zy);
}

// Fold a point into the 30-degree fundamental wedge of a six-armed snowflake.
// The shape is built in that wedge and mirrored/rotated by this fold, which is
// what gives the flake its six-fold symmetry.
float2
fold6(float2 p) {
    const float sector = 1.0471975512f; // 60 degrees, in radians
    float r = length(p);
    float a = atan2(p.y, p.x);
    a -= round(a / sector) * sector;
    return float2(r * cos(a), abs(r * sin(a)));
}

float
sd_tapered_segment(float2 p, float2 a, float2 b, float ra, float rb) {
    float2 pa = p - a;
    float2 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0f, 1.0f);
    float r = lerp(ra, rb, h);
    return length(pa - h * ba) - r;
}

float
sd_hexagon(float2 p, float r) {
    const float3 k = float3(-0.866025404f, 0.5f, 0.577350269f);
    p = abs(p);
    p -= 2.0f * min(dot(k.xy, p), 0.0f) * k.xy;
    p -= float2(clamp(p.x, -k.z * r, k.z * r), r);
    return length(p) * sign(p.y);
}

// Signed distance to one snowflake, in pixels. p is in the flake's local
// (rotated) coordinate system and radius is its outer radius in pixels.
float
snowflake_sdf(float2 p, float radius) {
    float inv_r = 1.0f / radius;
    float2 q = fold6(p) * inv_r;

    // Minimum pixel widths keep the thin details visible on small flakes.
    float w_main0 = max(0.060f, 0.50f * inv_r);
    float w_main1 = max(0.026f, 0.35f * inv_r);
    float w_branch0 = max(0.032f, 0.35f * inv_r);
    float w_branch1 = max(0.014f, 0.25f * inv_r);

    float d = sd_tapered_segment(
        q, float2(0.02f, 0.0f), float2(0.98f, 0.0f), w_main0, w_main1);

    // Side branches, all leaving the main arm at 60 degrees. The fold
    // mirrors them to both sides of every arm.
    if (radius > 2.4f) {
        float2 dir = float2(0.5f, 0.866025404f);
        d = min(d, sd_tapered_segment(
            q, float2(0.30f, 0.0f), float2(0.30f, 0.0f) + 0.22f * dir, w_branch0, w_branch1));
        d = min(d, sd_tapered_segment(
            q, float2(0.50f, 0.0f), float2(0.50f, 0.0f) + 0.25f * dir, w_branch0, w_branch1));
        d = min(d, sd_tapered_segment(
            q, float2(0.70f, 0.0f), float2(0.70f, 0.0f) + 0.21f * dir, w_branch0, w_branch1));
        d = min(d, sd_tapered_segment(
            q, float2(0.86f, 0.0f), float2(0.86f, 0.0f) + 0.13f * dir, w_branch0, w_branch1));
    }

    if (radius > 3.5f) {
        float ring = abs(sd_hexagon(q, 0.165f)) - max(0.022f, 0.30f * inv_r);
        d = min(d, ring);
    }

    return d * radius;
}

// One column layer of falling snowflakes.
//
// Particles are laid out on a vertical lattice of spacing S = H / N inside
// each horizontal column. A particle's y coordinate wraps only at the top and
// bottom of the viewport, so it always falls the whole way through the window.
// The lattice lets each pixel find its candidate flake with a single lookup
// even at high density.
float
snow_layer(
    float2 px,
    float time,
    float2 viewport,
    float col_width,
    float spacing,
    float fall_speed,
    float radius_min,
    float radius_max,
    float density,
    float opacity,
    float sway_px,
    float spin_speed,
    float x_offset,
    float seed) {
    float H = viewport.y;
    float N = max(1.0f, floor(H / spacing + 0.5f));
    float S = H / N;

    float col = floor((px.x + x_offset) / col_width);

    // Hash per column: phase of the vertical lattice and fall speed.
    float2 cr = hash22(float2(col + seed, seed * 1.31f + 17.0f));
    float speed_factor = 0.65f + 0.7f * cr.y;
    float v = fall_speed * speed_factor;
    float base = H * frac((cr.x * S - time * v) / H);

    // Find the particle of the lattice nearest to this pixel. jf is the
    // unwrapped lattice index; j identifies the particle (modulo N).
    float jf = round((px.y - base) / S);
    float j = jf - N * floor(jf / N);
    float yl = base + jf * S;
    float cy = H * frac(yl / H);

    // Cheap vertical rejection before doing the per-particle hashes.
    float max_bound = radius_max * 1.25f + 1.5f;
    if (abs(px.y - cy) > max_bound) {
        return 0.0f;
    }

    // Per-particle randomness.
    float2 hp = hash22(float2(col * 1.37f + seed + 3.7f, j * 1.73f + seed * 0.71f + 9.1f));
    if (hp.x >= density) {
        return 0.0f;
    }
    float2 hq = hash22(float2(col * 0.91f + j * 2.17f + 13.3f, seed + 41.7f));
    float2 hr = hash22(float2(j * 0.53f + col * 1.11f + 7.1f, seed * 0.37f + 29.3f));
    float2 hs = hash22(float2(col * 2.71f + j * 1.19f + 23.9f, seed * 0.53f + 61.3f));

    float radius = lerp(radius_min, radius_max, hp.y) * (0.75f + 0.5f * hq.x);

    // Keep the whole flake inside its column, with room for sway.
    float margin = min(radius + sway_px + 1.0f, col_width * 0.48f);
    float cx_local = margin + (col_width - 2.0f * margin) * hr.x
        + sway_px * sin(time * (0.7f + 0.6f * hq.y) + hr.y * 6.2831853f);
    float cx = col * col_width - x_offset + cx_local;

    float2 delta = float2(px.x - cx, px.y - cy);
    float bound = radius + 1.5f;
    if (dot(delta, delta) > bound * bound) {
        return 0.0f;
    }

    // Each flake rotates at its own speed and direction, and a gentle
    // time-varying squash makes it look like it is tumbling as it falls.
    float direction = lerp(-1.0f, 1.0f, step(0.5f, hp.y));
    float angle = hs.x * 6.2831853f
        + time * spin_speed * direction * (0.35f + 0.65f * hs.y);
    float ca = cos(angle);
    float sa = sin(angle);
    float2 local = float2(
        ca * delta.x + sa * delta.y,
        -sa * delta.x + ca * delta.y);
    float tilt = 0.82f + 0.18f
        * sin(time * (0.35f + 0.45f * hq.y) + hs.x * 6.2831853f);
    local.y *= tilt;

    float d = snowflake_sdf(local, radius);
    float flake = 1.0f - smoothstep(-0.60f, 0.60f, d);
    return opacity * flake;
}

public float4
fragment_main(float4 color, KittyTextures t, KittyCustomShaderData d) {
    float2 view = float2(d.viewport_size_pixels);
    float2 px = t.pos * view;
    float time = d.wrapped_time(86400u) * TIME_SCALE;

    float snow = 0.0f;
    // Far layer: many small flakes.
    snow += snow_layer(px, time, view, 26.0f, 88.0f, 12.0f,
        1.50f, 2.60f, 0.90f, 0.55f, 1.4f, 0.20f, 0.0f, 3.1f);
    // Middle layer: medium flakes.
    snow += snow_layer(px, time, view, 52.0f, 152.0f, 21.0f,
        2.60f, 4.60f, 0.88f, 0.78f, 2.7f, 0.35f, 13.7f, 11.7f);
    // Near layer: larger, detailed flakes.
    snow += snow_layer(px, time, view, 108.0f, 300.0f, 34.0f,
        4.60f, 9.50f, 0.85f, 0.95f, 5.2f, 0.50f, 47.3f, 23.3f);

    // Only draw snow where the pixel still equals the terminal background
    // colour. Bright and dim glyphs, antialiased glyph edges, cursor blocks and
    // any application-drawn foreground/background colours are left untouched.
    float3 bg_diff = abs(color.rgb - d.background.rgb);
    float diff = max(bg_diff.r, max(bg_diff.g, bg_diff.b));
    float background = 1.0f - smoothstep(
        BG_TOLERANCE_START, BG_TOLERANCE_END, diff);
    snow = saturate(snow * background * SNOW_INTENSITY);

    float3 result = lerp(color.rgb, SNOW_COLOR, snow);
    return float4(result, color.a);
}
