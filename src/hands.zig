// Open palm faces down. Local +Z follows the fingers, local +Y the knuckles.
// A grip moves the palm over the handle, leaving the handle axis at the origin.
const d = @import("draw.zig");
const V = d.V;
const T = d.T;
const s = d.s;
const rect = d.rect;
const skin = 0xc5845f;
const knuckle = 0xd5966c;
const cuff = 0x6f3523;
const welt = 0x391e20;
const gilt = 0xd4a356;

pub const Pose = struct {
    curl: f32 = 0,
    point: f32 = 0,
    flat: bool = false,
};

fn blend(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}

// Bevelled, tapered sections for both the arm and the jointed digits.
fn section(t: T, w: f32, h: f32) [8]V {
    const x = t.x * s(w * 0.5);
    const y = t.y * s(h * 0.5);
    const a = x * s(0.64);
    const b = y * s(0.54);
    const p = t.p;
    return .{ p + a + y, p - a + y, p - x + b, p - x - b, p - a - y, p + a - y, p + x - b, p + x + b };
}
fn segment(t: T, w: f32, h: f32, len: f32, taper: f32, color: u32, m: d.Mat) void {
    const a = section(t, w, h);
    const b = section(t.move(0, 0, len), w * taper, h * taper);
    // The first-person wrist frame may be reflected. Keep both palms lit on
    // the outside by choosing the winding in world space.
    const forward = d.dot(d.cross(t.x, t.y), t.z) > 0;
    for (0..8) |i| {
        const j = (i + 1) % 8;
        if (forward) d.quad(a[i], a[j], b[j], b[i], color, m) else d.quad(a[j], a[i], b[i], b[j], color, m);
    }
    const near = if (forward) a else b;
    const far = if (forward) b else a;
    for ([_]usize{ 1, 3, 5 }) |i| {
        d.quad(near[0], near[i + 2], near[i + 1], near[i], color, m);
        d.quad(far[0], far[i], far[i + 1], far[i + 2], color, m);
    }
}

fn sleeve(root: V, palm: T, side: f32, flat: bool) void {
    const joint = palm.move(0, if (flat) 0.056 else -0.005, -0.148).p;
    const reach = joint - root;
    const size = @sqrt(d.dot(palm.x, palm.x));
    const len = @sqrt(d.dot(reach, reach)) / size;
    const z = reach * s(1 / (len * size));
    // When leaning against the door the forearm can align with the palm
    // normal. Roll the bracer with the thumb instead.
    const x = d.norm(if (flat) d.cross(d.cross(palm.x, z), z) else d.cross(palm.y, z));
    const arm = (T{ .p = root, .x = x, .y = d.cross(z, x), .z = z }).scale(size);
    segment(arm, 0.412, 0.378, len, 0.63, 0x10373e, .cloth);
    const leather = arm.move(0, 0, len * 0.48);
    segment(leather, 0.357, 0.325, len * 0.46, 0.81, cuff, .leather);
    // Folded edging, a double row of saddle stitches and a small verdigris
    // seal distinguish the player's bracer from the plate of the opponents.
    for ([_]f32{ 0.49, 0.80 }) |k| {
        const width = 0.45 - 0.19 * k;
        const band = arm.move(0, 0, len * k);
        segment(band, width + 0.025, width, 0.076, 0.98, welt, .leather);
        segment(band.move(0, 0, 0.014), width + 0.028, width + 0.005, 0.042, 1, 0x95512a, .leather);
        rect(band, 0, width * 0.5 + 0.005, 0.037, 0.05, 0.012, 0.045, gilt, .brass);
    }
    for (0..5) |i| {
        const k = 0.58 + d.fl(i) * 0.041;
        for ([_]f32{ -1, 1 }) |sign| rect(arm, 0.078 * sign, 0.196 - 0.076 * k, len * k, 0.012, 0.012, 0.019, 0xd6a16d, .flat);
    }
    const clasp = arm.move(0, 0.158, len * 0.683).yaw(side * d.pi * 0.25);
    d.box(clasp, 0.106, 0.022, 0.106, welt, .leather);
    rect(clasp, 0, 0.014, 0, 0.088, 0.018, 0.088, gilt, .brass);
    rect(clasp, 0, 0.025, 0, 0.062, 0.016, 0.062, 0x177671, .metal);
    rect(clasp, -0.014, 0.034, 0.01, 0.02, 0.005, 0.018, 0x72e0c4, .inlay);
    segment(arm.move(0, 0, len * 0.92), 0.284, 0.202, len * 0.08 + 0.046, 0.82, skin, .flat);
}

// Looking down from the stool: the hip, tabard and belt share the same
// leather, stitching, bronze fittings and green inlay as the wrist guards.
pub fn belt(hook: T, twin: bool) void {
    const waist = hook.move(-0.78, 0, -0.28);
    const coat = (T{ .p = waist.move(0, -0.16, -0.359).p, .x = waist.x, .y = waist.z, .z = d.Y }).pitch(0.56);
    segment(coat, 1.54, 0.77, 2.53, 1, 0x123137, .cloth);
    rect(coat, 0, 0.393, 1.36, 0.192, 0.037, 2.18, 0x104044, .cloth);
    for ([_]f32{ -1, 1 }) |sign| {
        rect(coat, sign * 0.094, 0.412, 1.36, 0.018, 0.016, 2.15, 0x956342, .leather);
        rect(coat.move(sign * 0.38, 0.39, 1.35).yaw(0.11 * sign), 0, 0, 0, 0.113, 0.038, 2.14, 0x113c40, .cloth);
    }
    rect(waist, 0, 0.016, 0.017, 1.76, 0.298, 0.149, welt, .leather);
    rect(waist, 0, 0.018, 0.046, 1.74, 0.234, 0.154, cuff, .leather);
    for ([_]f32{ -1, 1 }) |side| {
        const leg = waist.move(side * 0.36, -0.385, 0.16).yaw(0.12 * side);
        segment(leg.move(0, 0, -0.52), 0.70, 0.58, 1.40, 0.81, 0x332631, .cloth);
        segment(leg.move(0, 0.17, -0.29), 0.655, 0.32, 0.99, 0.74, 0x145252, .cloth);
        rect(leg, 0, 0.28, 0.47, 0.553, 0.048, 0.074, 0x916040, .leather);
        for (0..7) |j| {
            const x = side * (0.25 + 0.091 * d.fl(j));
            rect(waist, x, 0.124, 0.126, 0.047, 0.011, 0.009, 0xd79e5d, .flat);
        }
        rect(waist, side * 0.55, 0, 0.132, 0.089, 0.35, 0.059, welt, .leather);
        rect(waist, side * 0.55, 0.11, 0.169, 0.045, 0.042, 0.019, gilt, .brass);
    }
    const clasp = waist.move(0, 0.02, 0.16).pitch(-0.36);
    d.box(clasp, 0.39, 0.293, 0.082, gilt, .brass);
    rect(clasp, 0, 0, 0.045, 0.334, 0.246, 0.034, welt, .leather);
    d.box(clasp.move(0, 0, 0.071).roll(d.pi * 0.25), 0.155, 0.155, 0.061, 0x177671, .metal);
    if (twin) d.box(hook.move(0.174, 0, 0.069).yaw(-0.73), 0.611, 0.19, 0.11, cuff, .leather);
    const loops: usize = if (twin) 2 else 1;
    for (0..loops) |j| {
        const at = hook.move(0.35 * d.fl(j), 0, 0.30 * d.fl(j));
        rect(at, 0, 0, -0.073, 0.226, 0.166, 0.20, welt, .leather);
        rect(at, 0, 0.03, -0.044, 0.221, 0.15, 0.116, 0x88502c, .leather);
        rect(at, 0, 0.085, 0.03, 0.24, 0.037, 0.095, gilt, .brass);
    }
}

fn tip(t: T, width: f32, len: f32) void {
    segment(t, width, width * 0.85, len * 0.81, 0.9, knuckle, .flat);
    segment(t.move(0, 0, len * 0.8), width * 0.906, width * 0.77, len * 0.20, 0.67, 0xce8c68, .flat);
    rect(t, width * 0.01, width * 0.395, len * 0.578, width * 0.56, 0.009, len * 0.48, 0xe5aa83, .flat);
    rect(t, 0, width * 0.405, len * 0.798, width * 0.48, 0.009, 0.008, 0xffd6a5, .flat);
}

fn finger(t: T, i: usize, side: f32, grip: f32, pose: Pose) void {
    const x = ([_]f32{ -0.127, -0.041, 0.044, 0.122 })[i] * side;
    const z = ([_]f32{ 0.153, 0.168, 0.158, 0.132 })[i];
    const width = ([_]f32{ 0.08, 0.084, 0.078, 0.068 })[i];
    const scale = ([_]f32{ 1, 1.067, 0.973, 0.82 })[i];
    const spread = ([_]f32{ -0.09, -0.02, 0.055, 0.15 })[i];
    // Bring the little finger under the lower lug rather than through it.
    const tuck = if (i == 3) 0.021 * grip else 0;
    const fan = if (pose.flat) @as(f32, 1.65) else (1 - grip) * (1 - pose.point);
    const base = t.move(x, -tuck, z + tuck).yaw(side * spread * fan);
    // Curve the other three fingers clear of the crest while pressing.
    const pointing = if (i == 0) d.v(0.09, 0.11, 0.17) else d.v(-0.55, 0.85, 0.59);
    const relaxed = if (pose.flat) d.v(-0.04, 0.22, 0.17) else d.mix(d.v(0, 0.075, 0.065), pointing, pose.point);
    const bend = d.mix(relaxed, d.v(1.20, 1.23, 0.64), grip);
    const first = base.pitch(bend[0]);
    const middle = first.move(0, 0, 0.157 * scale).pitch(bend[1]);
    const last = middle.move(0, 0, 0.1 * scale).pitch(bend[2]);
    segment(first.move(0, 0, -0.026), width, width * 1.11, 0.197 * scale, 0.90, skin, .flat);
    segment(middle.move(0, 0, -0.015), width * 0.94, width * 0.97, 0.126 * scale, 0.93, knuckle, .flat);
    rect(middle, 0, width * 0.477, 0.015, width * 0.56, 0.004, 0.008, 0xa36045, .flat);
    tip(last.move(0, 0, -0.008), width * 0.89, 0.124 * scale);
}

pub fn hand(wrist: T, forearm: V, side: f32, pose: Pose) void {
    const grip = pose.curl * (1 - pose.point);
    const palm = wrist.move(0, 0.117 * grip, -0.079 * grip);
    sleeve(forearm, palm, side, pose.flat);
    segment(palm.move(0, 0, -0.184), 0.235, 0.111, 0.21, 1.35, skin, .flat);
    segment(palm.move(0, 0, 0.022), 0.318, 0.143, 0.114, 1.075, skin, .flat);
    segment(palm.move(0, 0, 0.125), 0.345, 0.126, 0.061, 0.82, knuckle, .flat);
    for (0..4) |i| finger(palm, i, side, grip, pose);
    const thumb = if (pose.flat)
        palm.move(-side * 0.116, 0, -0.121).yaw(-side * 0.82).pitch(-0.02)
    else
        palm.move(-side * 0.116, -0.018, -0.121).yaw(-side * blend(0.65, 0.18, grip)).pitch(blend(0.19, 1.04, grip) - 0.31 * pose.point);
    segment(thumb, 0.122, 0.134, 0.192, 0.86, skin, .flat);
    const fold = thumb.move(0, 0, 0.158).yaw(side * blend(0.20, 1.65, grip)).roll(-side * 1.12 * (1 - grip));
    segment(fold, 0.102, 0.108, 0.124, 0.93, knuckle, .flat);
    tip(fold.move(0, 0, 0.088).pitch(0.20 + grip * 0.20), 0.09, 0.112);
}
