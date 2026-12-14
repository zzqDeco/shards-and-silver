const d = @import("draw.zig");
const r = @import("rules.zig");
const T = d.T;
const V = d.V;
const fl = d.fl;
const v = d.v;
const s = d.s;
const box = d.box;
const rect = d.rect;
const cyl = d.cyl;
const tube = d.tube;
const arc = d.arc;
const iron = 0x344057;
const dark = 0x182133;
const brass = 0xbc7538;
const gold = 0xf4bc5e;
const wood = 0x824029;
pub const emblems = [3][11]u16{
    .{ 0b10000000001, 0b10100000101, 0b01100100110, 0b00110101100, 0b00011111000, 0b11011111011, 0b01111111110, 0b00010101000, 0b00001110000, 0b00001110000, 0b00000100000 },
    .{ 0b10000000001, 0b11100000111, 0b11110101111, 0b01111111110, 0b00111111100, 0b11011111011, 0b01101110110, 0b00001110000, 0b00011011000, 0b00110001100, 0b00000100000 },
    .{ 0b00001110000, 0b00011111000, 0b00110111111, 0b00111110000, 0b01111110000, 0b01111111000, 0b11101111000, 0b11011110000, 0b10111100000, 0b00110110000, 0b01100011000 },
};
pub fn badge(t: T, id: usize, unit: f32, c: u32) void {
    for (emblems[id], 0..) |bits, row| {
        var i: usize = 0;
        while (i < 11) {
            if (bits & (@as(u16, 1) << @intCast(10 - i)) == 0) {
                i += 1;
                continue;
            }
            const start = i;
            while (i < 11 and bits & (@as(u16, 1) << @intCast(10 - i)) != 0) i += 1;
            rect(t, (fl(i + start) - 11) * 0.5 * unit, 0, (fl(row) - 5) * unit, fl(i - start) * unit, 0.009, unit, c, .lit);
        }
    }
}
pub fn crest(t: T, id: usize) void {
    const main = r.colors[id];
    const inner = [_]u32{ 0x0e514f, 0x8a2726, 0x38367b };
    cyl(t, r.radius, 0.17, 24, iron, .metal);
    cyl(t.move(0, 0.043, 0), 0.41, 0.087, 24, brass, .metal);
    cyl(t.move(0, 0.083, 0), 0.37, 0.03, 24, main, .lit);
    cyl(t.move(0, 0.098, 0), 0.327, 0.017, 24, inner[id], .flat);
    arc(t.move(0, 0.11, 0), 0.307, 0.013, 24, 0xffe598, .lit, 255, 0);
    badge(t.move(0, 0.115, 0), id, 0.044, 0xfff6d4);
    for (0..8) |i| box(t.yaw(fl(i) * d.tau / 8).move(0.383, 0.091, 0), 0.042, 0.018, 0.04, 0xffe69f, .lit);
}
pub fn coin(t: T) void {
    cyl(t, 0.285, 0.114, 20, 0x64778d, .metal);
    cyl(t.move(0, 0.052, 0), 0.264, 0.022, 20, 0x819dbb, .flat);
    arc(t.move(0, 0.067, 0), 0.245, 0.022, 20, 0xfff4c9, .lit, 255, 0);
    for (0..12) |i| box(t.yaw(fl(i) * d.tau / 12).move(0.279, 0, 0), 0.018, 0.083, 0.024, 0xfbe6b2, .metal);
}
pub fn mug(t: T) void {
    cyl(t, 0.38, 0.91, 12, 0x4a2019, .wood);
    for (0..12) |i| {
        const a = t.yaw(fl(i) * d.tau / 12);
        rect(a, 0.37, 0, 0, 0.043, 0.9, 0.182, if (i % 3 == 0) 0xaf5627 else 0x8b3920, .beam);
    }
    for ([_]f32{ -0.408, -0.266, 0.27, 0.43 }) |y| cyl(t.move(0, y, 0), 0.407, 0.075, 12, 0x81716a, .metal);
    cyl(t.move(0, 0.465, 0), 0.347, 0.012, 12, 0x632308, .flat);
    cyl(t.move(0, 0.475, 0), 0.321, 0.012, 12, 0xe99a3c, .flat);
    for (0..8) |i| {
        const k = t.yaw(fl(i) * d.tau / 8);
        rect(k, 0.228, 0.489, 0, 0.122, 0.038, 0.113, 0xffdda6, .flat);
    }
    rect(t, 0.528, 0.04, 0, 0.11, 0.52, 0.13, brass, .metal);
    for (r.sides) |side| rect(t, 0.44, 0.04 + side * 0.25, 0, 0.24, 0.093, 0.13, brass, .metal);
}
pub fn shard(t: T, len: f32) void {
    box(t, len, 0.22, 0.27, 0x495772, .metal);
    rect(t, 0, 0.111, 0.089, len, 0.038, 0.092, 0xacc7ce, .metal);
    rect(t, 0, 0.111, -0.089, len, 0.038, 0.092, 0x9aaabe, .metal);
    rect(t, 0, 0.119, 0, len * 0.83, 0.02, 0.027, 0x242634, .flat);
    for (0..3) |i| box(t.move(-len * 0.49 + 0.047 * fl(i), 0.126, 0.09 - 0.083 * fl(i)).yaw(0.42), 0.104, 0.032, 0.092, 0x304155, .metal);
    rect(t, len * 0.28, 0.125, 0, 0.112, 0.08, 0.38, brass, .metal);
    box(t.move(len * 0.28, 0.174, 0).yaw(0.78), 0.117, 0.048, 0.117, 0x52dad2, .lit);
}
pub fn log(t: T) void {
    box(t, 0.88, 0.32, 0.335, 0xba6531, .wood);
    for (r.sides) |side| {
        rect(t, 0.441 * side, 0, 0, 0.008, 0.268, 0.269, 0xe29a50, .flat);
        rect(t, 0.447 * side, 0.004, 0, 0.008, 0.166, 0.166, 0xaa592d, .flat);
        rect(t, 0.45 * side, 0, 0, 0.008, 0.104, 0.101, 0xd58236, .flat);
        rect(t, 0.288 * side, 0.16, 0.017, 0.024, 0.01, 0.21, 0x6c3420, .flat);
    }
}
pub fn candle(t: T, time: f32, k: f32) void {
    cyl(t, 0.234, 0.065, 10, brass, .metal);
    cyl(t.move(0, 0.272, 0), 0.113, 0.49, 10, 0xf8cf89, .flat);
    rect(t, 0.064, 0.4, 0.087, 0.062, 0.241, 0.062, 0xffecb4, .flat);
    const flame = t.move(0.023 * @sin(9 * time + k), 0.625, 0).roll(0.07 * @sin(time * 5 + k));
    box(flame, 0.117, 0.214, 0.126, 0xff9324, .lit);
    rect(flame, 0, 0.126, 0, 0.06, 0.09, 0.065, 0xffbc39, .lit);
    rect(flame, 0, -0.04, 0.044, 0.075, 0.134, 0.079, 0xfff6ab, .lit);
    if (@sin(3 * time + k) > 0) rect(flame, 0.05, 0.29 + 0.12 * @sin(3 * time + k), 0, 0.032, 0.04, 0.03, 0xffc245, .lit);
}
pub fn lamp(t: T, time: f32) void {
    for (0..8) |i| box(t.move(0, 1.05 + fl(i) * 0.24, 0).yaw(if (i % 2 == 0) 0 else d.pi / 2), 0.11, 0.278, 0.058, iron, .metal);
    const swing = t.roll(0.025 * @sin(time * 1.6));
    tube(swing.move(0, 0.626, 0), 0.49, 0.177, 0.425, 6, iron, .metal);
    cyl(swing.move(0, 0.42, 0), 0.487, 0.06, 6, gold, .metal);
    cyl(swing, 0.336, 0.83, 6, 0xffaa3e, .lit);
    cyl(swing.move(0, 0.026, 0), 0.348, 0.55, 6, 0xffdf78, .lit);
    for (0..6) |i| rect(swing.yaw(fl(i) * d.tau / 6), 0.348, 0, 0, 0.076, 0.91, 0.079, brass, .metal);
    cyl(swing.move(0, -0.449, 0), 0.435, 0.117, 6, iron, .metal);
    tube(swing.move(0, -0.6, 0), 0.09, 0.34, 0.21, 6, brass, .metal);
}
pub fn barrel(t: T) void {
    tube(t.move(0, 0.43, 0), 0.587, 0.69, 0.86, 12, 0x8b4325, .beam);
    tube(t.move(0, 1.29, 0), 0.69, 0.587, 0.86, 12, 0x8b4325, .beam);
    for ([_]f32{ 0.11, 0.463, 1.26, 1.63 }) |h| cyl(t.move(0, h, 0), if (h < 0.2 or h > 1.4) 0.624 else 0.667, 0.086, 12, iron, .metal);
    for (0..12) |i| rect(t.yaw(d.tau * fl(i) / 12), 0.651, 0.86, 0, 0.031, 1.4, 0.025, 0x421f1e, .flat);
}
fn plume(t: T, variant: usize, time: f32) void {
    const cols = [_]u32{ 0xcf4430, 0xf0512c, 0x6574c4 };
    for (0..12) |i| {
        const k = fl(i);
        const a = t.move(k * 0.067 + 0.026 * k * @sin(time * 1.6), 0.16 + 0.5 * @sin(k * 0.29), -0.068 * k);
        box(a, 0.227 - 0.007 * k, 0.293, 0.21, cols[variant], .flat);
        rect(a, 0.049, 0.112, 0.06, 0.115, 0.107, 0.144, if (variant == 2) 0xadb6ff else 0xff9556, .flat);
        if (i % 3 != 0) rect(a, 0.074, -0.139, 0.056, 0.106, 0.133, 0.127, if (variant == 2) 0x353677 else 0x8c1f26, .flat);
    }
}
// Articulated helmet, gorget, segmented pauldrons, articulated legs and gauntlets.
// The origin is the floor. The seated transition bends the knees independently.
pub fn knight(base: T, id: usize, time: f32, gait: f32, sit: f32, barkeep: bool) void {
    const metals = [_]u32{ 0x72859d, 0x8295a8, 0x506887 };
    const cloths = [_]u32{ 0x16484c, 0xaa2e24, 0x403485 };
    const steel = metals[id];
    const scarf = cloths[id];
    const bob = 0.043 * @sin(time * 2.05 + fl(id)) + 0.057 * @abs(gait);
    const root = base.move(0, -0.82 * sit, 0);
    const body = root.move(0, bob, 0).yaw(0.038 * @sin(time * 1.53));
    for (r.sides) |side| {
        const leg = root.move(side * 0.368, 1.76, 0).pitch(gait * 0.52 * side - 1.36 * sit);
        box(leg.move(0, -0.415, 0), 0.57, 0.884, 0.59, 0x3c2c32, .flat);
        const shin = leg.move(0, -0.852, 0).pitch(-gait * 0.32 * side + sit * 1.3);
        box(shin.move(0, -0.343, 0), 0.585, 0.79, 0.592, iron, .metal);
        rect(shin, 0, 0, 0.247, 0.618, 0.394, 0.287, steel, .metal);
        rect(shin, 0, -0.738, 0.103, 0.643, 0.284, 0.858, dark, .metal);
    }
    tube(body.move(0, 1.938, 0), 1.047, 0.856, 0.648, 10, scarf, .flat);
    tube(body.move(0, 2.68, 0), 0.826, 1.126, 1.18, 10, iron, .metal);
    rect(body, 0, 2.52, 0.857, 1.32, 1.45, 0.173, scarf, .flat);
    for (r.sides) |side| rect(body, 0.582 * side, 2.485, 0.963, 0.065, 1.36, 0.039, brass, .metal);
    cyl(body.move(0, 2.111, 0), 0.973, 0.206, 10, 0x44232a, .flat);
    rect(body, 0, 2.102, 1.007, 0.49, 0.293, 0.119, brass, .metal);
    rect(body, 0, 2.102, 1.076, 0.336, 0.157, 0.056, dark, .flat);
    badge(body.move(0, 2.724, 0.972).pitch(d.pi / 2), id, 0.069, 0xffdfa1);
    cyl(body.move(0, 3.26, 0), 0.86, 0.4, 12, dark, .metal);
    tube(body.move(0, 3.425, 0), 0.98, 0.736, 0.27, 12, steel, .metal);
    for (r.sides) |side| {
        const shoulder = body.move(side * 1.12, 3.056, 0).roll(side * 0.155);
        const arm = shoulder.pitch(-gait * 0.57 * side - (if (barkeep) @as(f32, 0.44) else 0.36 * sit));
        box(arm.move(0, -0.55, 0), 0.592, 1.13, 0.613, dark, .flat);
        const elbow = arm.move(0, -0.92, 0).pitch(if (barkeep) -1.59 else -0.39 - sit * 0.89);
        cyl(elbow.move(0, -0.424, 0), 0.346, 0.873, 8, steel, .metal);
        for (0..3) |j| cyl(elbow.move(0, -0.264 * fl(j), 0), 0.375, 0.082, 8, iron, .metal);
        const hand = elbow.move(0, -0.995, 0);
        box(hand, 0.64, 0.516, 0.573, iron, .metal);
        for (0..4) |j| rect(hand, (fl(j) - 1.5) * 0.157, -0.106, 0.246, 0.136, 0.436, 0.181, steel, .metal);
        for (0..3) |j| {
            const ring = shoulder.move(0, -0.155 + fl(j) * 0.223, 0);
            const radius = 0.664 - 0.061 * fl(j);
            tube(ring, radius, radius - 0.097, 0.279, 8, steel, .metal);
            cyl(ring.move(0, -0.105, 0), radius + 0.01, 0.067, 8, if (j == 0) brass else iron, .metal);
        }
        for (0..3) |j| rect(shoulder, (fl(j) - 1) * 0.271, -0.064, 0.592, 0.075, 0.074, 0.076, gold, .metal);
    }
    const helm = body.move(0, 4.107, 0.073).yaw(-0.154 + @sin(time * 1.058) * 0.084).pitch(0.072 + 0.04 * @sin(time * 1.49));
    tube(helm.move(0, 0.28, 0), 0.777, 0.689, 0.717, 12, steel, .metal);
    tube(helm.move(0, 0.688, 0), 0.704, 0.457, 0.265, 12, steel, .metal);
    cyl(helm.move(0, 0.814, 0), 0.43, 0.136, 10, iron, .metal);
    cyl(helm.move(0, 0.931, 0), 0.235, 0.15, 8, brass, .metal);
    plume(helm.move(0, 0.965, 0), id, time);
    tube(helm.move(0, -0.356, 0), 0.562, 0.789, 0.655, 12, iron, .metal);
    cyl(helm.move(0, 0.048, 0), 0.843, 0.272, 12, 0x0c1019, .flat);
    cyl(helm.move(0, 0.237, 0), 0.884, 0.117, 12, brass, .metal);
    cyl(helm.move(0, 0.317, 0), 0.817, 0.055, 12, steel, .metal);
    for (r.sides) |side| {
        const panel = helm.move(0.307 * side, -0.323, 0.633).yaw(side * 0.349);
        box(panel, 0.691, 0.528, 0.171, steel, .metal);
        for (0..3) |i| {
            rect(panel, side * (fl(i) - 1) * 0.143, -0.017, 0.094, 0.065, 0.297 - 0.044 * fl(i), 0.027, 0x121a26, .flat);
            rect(panel, side * (fl(i) - 1) * 0.143, -0.166 + 0.024 * fl(i), 0.1, 0.068, 0.023, 0.034, 0xa2bace, .lit);
        }
        const hinge = helm.move(0.806 * side, 0.088, 0).roll(d.pi / 2);
        cyl(hinge, 0.195, 0.117, 8, brass, .metal);
        cyl(hinge, 0.103, 0.142, 8, iron, .metal);
        const slit = helm.move(0.342 * side, 0.046, 0.77).yaw(side * 0.325);
        rect(slit, 0, 0, 0, 0.628, 0.176, 0.127, 0x100f1b, .lit);
        const blink = if (@mod(time + fl(id), 5.2) < 0.11) @as(f32, 0.014) else 0.049;
        rect(slit, 0, 0, 0.067, 0.331, blink, 0.021, if (id == 2) 0x82f4ff else 0xffb53d, .lit);
        rect(slit, -0.043 * side, 0.006, 0.08, 0.109, blink + 0.012, 0.023, 0xfff3bf, .lit);
    }
    rect(helm, 0, 0.475, 0.739, 0.137, 0.549, 0.086, brass, .metal);
    rect(helm, 0, 0.067, 0.87, 0.136, 0.425, 0.166, 0xd5a251, .metal);
    rect(helm, 0, -0.306, 0.849, 0.094, 0.391, 0.135, iron, .metal);
    box(helm.move(0, 0.312, 0.842).roll(d.pi / 4), 0.182, 0.182, 0.139, gold, .metal);
}
