const layout = @import("layout.zig");
// Joinery and service props in the counter's local frame. +Z faces the stools.
const d = @import("draw.zig");
const m = @import("models.zig");
const T = d.T;
const cyl = d.cyl;
const tube = d.tube;
const rect = d.rect;
const box = d.box;
const bevel = m.bevel;
const brass = 0xd99b51;
const copper = 0xb8572d;
const toast = 0x67351f;
const dark = 0x371d1a;
const pi = d.pi;

pub fn molding(face: T, width: f32) void {
    rect(face, 0, -2.308, -0.054, width, 0.25, 0.26, dark, .wood);
    rect(face, 0, -2.14, 0.025, width, 0.083, 0.134, 0x965130, .wood);
    rect(face, 0, -0.262, 0, width, 0.187, 0.155, toast, .wood);
    box(face.move(0, -0.135, 0.045).pitch(pi / 4), width, 0.125, 0.125, 0x99552a, .wood);
    rect(face, 0, -0.018, 0.07, width, 0.105, 0.141, dark, .wood);
    rect(face, 0, 0.061, 0.108, width, 0.028, 0.086, brass, .brass);
    box(face.move(0, 0.159, 0.09).pitch(pi / 4), width, 0.156, 0.156, 0xb86936, .oak);
    rect(face, 0, 0.232, 0.07, width, 0.056, 0.107, 0xc38449, .wood);
}
pub fn rail(face: T, width: f32) void {
    cyl(face.move(0, -1.86, 0.306).roll(pi / 2), 0.055, width, 10, brass, .brass);
}

pub fn post(t: T) void {
    bevel(t.move(0, -1.2, 0.043), 0.213, 2.12, 0.23, 0.037, toast, .beam);
    for ([_]f32{ -2, -0.42 }) |y| {
        bevel(t.move(0, y, 0.075), 0.283, 0.238, 0.26, 0.036, dark, .wood);
        rect(t, 0, y, 0.085, 0.29, 0.063, 0.27, brass, .brass);
        cyl(t.move(0, y, 0.22).pitch(pi / 2), 0.041, 0.038, 8, 0xffd986, .brass);
    }
    tube(t.move(0, -1.93, 0.237).pitch(1.06), 0.063, 0.038, 0.25, 8, 0x554038, .metal);
    cyl(t.move(0, -1.86, 0.306).roll(pi / 2), 0.078, 0.126, 10, 0x6e4631, .brass);
}

fn tumbler(t: T, color: u32) void {
    tube(t.move(0, 0.162, 0), 0.113, 0.14, 0.324, 10, color, .metal);
    cyl(t.move(0, 0.042, 0), 0.126, 0.032, 10, brass, .brass);
    cyl(t.move(0, 0.304, 0), 0.148, 0.046, 10, brass, .brass);
    cyl(t.move(0, 0.328, 0), 0.119, 0.006, 10, 0x322022, .metal);
    for ([_]f32{ 0.091, 0.246 }) |h| rect(t, 0.172, h, 0, 0.115, 0.042, 0.042, brass, .brass);
    rect(t, 0.223, 0.17, 0, 0.041, 0.17, 0.046, brass, .brass);
}

fn cupRack(t: T) void {
    d.shadow(t.move(0, 0.003, 0), 1.18, 0.45, 160);
    bevel(t.move(0, 0.071, 0), 1.69, 0.138, 0.68, 0.039, toast, .wood);
    for ([_]f32{ -1, 1 }) |s| {
        const postFrame = t.move(s * 0.73, 0, 0);
        bevel(postFrame.move(0, 0.54, 0), 0.102, 0.98, 0.205, 0.018, dark, .beam);
        box(postFrame.move(0, 0.259, 0.14).pitch(-0.65), 0.101, 0.354, 0.086, 0x9d582e, .wood);
        tube(postFrame.move(0, 1.092, 0), 0.084, 0.034, 0.114, 8, brass, .brass);
    }
    bevel(t.move(0, 1, 0), 1.804, 0.146, 0.32, 0.037, 0x743621, .wood);
    rect(t, 0, 1.021, 0.164, 1.74, 0.021, 0.014, brass, .brass);
    for ([_]u32{ 0x6d848d, 0xbc6944, 0x678089 }, 0..) |color, i| {
        const hook = t.move((d.fl(i) - 1) * 0.459, 0.879, 0.126);
        cyl(hook.pitch(pi / 2), 0.036, 0.302, 8, brass, .brass);
        cyl(hook.move(0, 0, 0.143).pitch(pi / 2), 0.053, 0.034, 8, brass, .brass);
        tumbler(hook.roll(0.76 + 0.21 * d.fl(i)).move(-0.154, -0.175, 0), color);
    }
    tumbler(t.move(0.397, 0.14, 0.082).yaw(1.87).scale(0.83), 0x51635d);
    tumbler(t.move(-0.117, 0.14, 0.052).yaw(-0.45).scale(0.81), 0x7d9494);
    for (0..3) |i| cyl(t.move(-0.456, 0.164 + 0.051 * d.fl(i), 0.041), 0.157, 0.052, 12, 0x9b5b31, .wood);
}

pub const pourStart = 0.78;
pub const pourEnd = 1.39;
pub const slideStart = 1.59;
pub const slideEnd = 2.19;
pub const pitcher = layout.tray.move(0.12, 0.089, -0.081).yaw(-0.32).scale(1.22);
const spout = d.v(-0.516, 0.86, 0);

fn span(t: f32, begin: f32, end: f32) f32 {
    return d.ease((t - begin) / (end - begin));
}

pub fn drink(t: f32) T {
    const lift = span(t, 0.24, 0.68);
    const lower = span(t, pourEnd, slideStart);
    const slide = span(t, slideStart, slideEnd);
    return layout.bar.move(-0.87 + 0.93 * lift + 0.63 * slide, 0.765 + 0.095 * (lift - lower), 0.17 - 0.23 * lift + 0.49 * slide)
        .yaw(-0.28 + 0.15 * slide);
}

// Rotate about the lip of the spout. The right hand follows the same
// rigid handle on the way up, during the pour and back onto the tray.
pub fn jug(t: f32) T {
    const lift = span(t, 0.27, pourStart) - span(t, pourEnd, 1.99);
    if (lift == 0) return pitcher;
    const tilt = span(t, 0.54, pourStart) - span(t, pourEnd, 1.64);
    var result = layout.bar.yaw((0.116 - 0.32) * (1 - lift)).roll(0.82 * tilt).scale(pitcher.y[1]);
    const end = drink(pourStart).move(0.10, 0.74, -0.04).p;
    const arc = d.Y * d.s(0.27 * @sin(lift * pi));
    result.p = d.mix(pitcher.at(spout), end, lift) + arc - result.dir(spout);
    return result;
}

pub fn serve(t: f32) void {
    const pot = jug(t);
    const cup = drink(t);
    const fill = span(t, pourStart + 0.06, pourEnd + 0.06);
    ewer(pot);
    m.tankard(cup, fill);
    const mark = layout.bar.move(0, 0.284, 0);
    d.shadow(.{ .p = d.v(cup.p[0], mark.p[1], cup.p[2]) }, 0.393, 0.393, 84);
    // The stream leaves the spout before reaching the surface. At the
    // end let the tail fall away while the brim straightens.
    const lead = d.clamp((t - pourStart) / 0.08);
    const tail = d.clamp((t - pourEnd) / 0.08);
    if (lead <= tail) return;
    const lip = pot.at(spout);
    const surface = cup.move(-0.06, 0.40 - 0.771 * (1 - fill), 0).p;
    const delta = surface - lip;
    const radius = 0.043 + 0.006 * @sin(45 * t);
    var last = lip + delta * d.v(tail, tail * tail, tail);
    for (1..9) |i| {
        const u = tail + (lead - tail) * d.fl(i) / 8;
        const p = lip + delta * d.v(u, u * u, u);
        const axis = d.norm(p - last);
        const z = d.norm(d.cross(d.Z, axis));
        const stream = T{ .p = (last + p) * d.s(0.5), .x = d.cross(axis, z), .y = axis, .z = z };
        const h = @sqrt(d.dot(p - last, p - last));
        tube(stream, radius, radius * 0.95, h + 0.006, 7, 0xf69f30, .wax);
        cyl(stream.move(0, 0, radius * 0.89), 0.009, h + 0.007, 5, 0xffdc87, .lit);
        last = p;
    }
}

pub fn ewer(t: T) void {
    const rim = 0xffbb65;
    cyl(t.move(0, 0.046, 0), 0.235, 0.084, 14, brass, .brass);
    tube(t.move(0, 0.173, 0), 0.221, 0.305, 0.192, 14, copper, .brass);
    tube(t.move(0, 0.371, 0), 0.305, 0.283, 0.205, 14, 0xdc7a41, .brass);
    tube(t.move(0, 0.559, 0), 0.283, 0.167, 0.171, 14, copper, .brass);
    tube(t.move(0, 0.731, 0), 0.167, 0.193, 0.18, 14, 0xf7954b, .brass);
    for ([_]f32{ 0.265, 0.314, 0.473, 0.65, 0.827 }, [_]f32{ 0.319, 0.312, 0.295, 0.18, 0.214 }) |y, r| cyl(t.move(0, y, 0), r, 0.028, 14, rim, .brass);
    cyl(t.move(0, 0.845, 0), 0.174, 0.012, 14, 0x391e1b, .metal);
    tube(t.move(-0.284, 0.523, 0).roll(0.7), 0.115, 0.065, 0.42, 8, copper, .brass);
    tube(t.move(-0.462, 0.765, 0).roll(0.5), 0.065, 0.084, 0.22, 8, rim, .brass);
    cyl(t.move(spout[0], spout[1], spout[2]).roll(0.5), 0.056, 0.012, 8, dark, .metal);
    // Bent handle, the lower end riveted beneath the shoulder.
    for (0..8) |i| {
        const a = pi * (d.fl(i) - 3.5) / 8;
        cyl(t.move(0.219 + 0.198 * @cos(a), 0.54 + 0.196 * @sin(a), 0).roll(a), 0.042, 0.097, 8, brass, .brass);
    }
    cyl(t.move(0.175, 0.736, 0).roll(pi / 2), 0.057, 0.187, 8, brass, .brass);
}

pub fn service() void {
    cupRack(layout.rack);
    const t = layout.tray;
    d.shadow(t.move(0, 0.003, 0), 0.764, 0.508, 155);
    bevel(t.move(0, 0.045, 0), 1.274, 0.089, 0.925, 0.037, dark, .wood);
    rect(t, 0, 0.068, 0.454, 1.205, 0.023, 0.022, brass, .brass);
    const measure = t.move(-0.385, 0.089, 0.21);
    tube(measure.move(0, 0.092, 0), 0.097, 0.044, 0.184, 10, brass, .brass);
    tube(measure.move(0, 0.279, 0), 0.044, 0.121, 0.19, 10, 0x90a2a9, .silver);
    cyl(measure.move(0, 0.373, 0), 0.126, 0.027, 10, brass, .brass);
    cyl(measure.move(0, 0.39, 0), 0.101, 0.009, 10, 0x3f241e, .metal);
    const spoon = measure.move(0, 0.21, 0).roll(0.29);
    cyl(spoon.move(0, 0.29, 0), 0.016, 0.589, 8, brass, .brass);
    tube(spoon.move(0, 0.599, 0), 0.029, 0.041, 0.111, 8, 0xf3cc7d, .brass);
    const towel = t.move(0.214, 0.115, 0.323).yaw(0.18);
    for (0..4) |i| {
        const end = towel.move(0.104 * d.fl(i) - 0.164, 0.01 * d.fl(i % 2), 0);
        bevel(end, 0.121, 0.053, 0.319, 0.02, 0xb9b499, .cloth);
        rect(end, 0, 0.028, 0.091, 0.12, 0.006, 0.032, 0x42595d, .cloth);
    }
}
