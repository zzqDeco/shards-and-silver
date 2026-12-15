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

fn ewer(t: T) void {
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
    cyl(t.move(-0.516, 0.86, 0).roll(0.5), 0.056, 0.012, 8, dark, .metal);
    // Bent handle, the lower end riveted beneath the shoulder.
    for (0..8) |i| {
        const a = pi * (d.fl(i) - 3.5) / 8;
        cyl(t.move(0.219 + 0.198 * @cos(a), 0.54 + 0.196 * @sin(a), 0).roll(a), 0.042, 0.097, 8, brass, .brass);
    }
    cyl(t.move(0.175, 0.736, 0).roll(pi / 2), 0.057, 0.187, 8, brass, .brass);
}

pub fn service(counter: T) void {
    cupRack(counter.move(-2.52, 0.281, -0.265).yaw(-0.14));
    const t = counter.move(1.95, 0.281, -0.338).yaw(0.116).scale(0.925);
    d.shadow(t.move(0, 0.003, 0), 0.764, 0.508, 155);
    bevel(t.move(0, 0.045, 0), 1.274, 0.089, 0.925, 0.037, dark, .wood);
    rect(t, 0, 0.068, 0.454, 1.205, 0.023, 0.022, brass, .brass);
    ewer(t.move(0.12, 0.089, -0.081).yaw(-0.32).scale(1.22));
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
