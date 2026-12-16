// Argent Hart inn. All four walls continue behind the player as the view orbits.
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const people = @import("knights.zig");
const T = d.T;
const tr = d.tr;
const box = d.box;
const rect = d.rect;
const cyl = d.cyl;
const tube = d.tube;
const fl = d.fl;
const pi = d.pi;
const sides = r.sides;

const floor = -2.46;
const eave = 6.72;
const west = -12.8;
const east = 18.5;
const north = -15;
const south = 18;
const hallWidth = east - west;
const hallDepth = south - north;
const midX = (west + east) * 0.5;
const midZ = (north + south) * 0.5;
const counter = T{ .p = r.counterShift };
const iron = 0x322936;
const brass = 0xca8142;
const dark = 0x311a1c;
const beam = 0x623223;
const grain = 0x915236;
const cream = 0xffda94;
const slate = [_]u32{ 0x725153, 0x735953, 0x856250, 0x694f4e, 0x6f5051, 0x856055 };

fn oakPost(t: T) void {
    rect(t, 0, 1.95, 0, 0.48, 8.89, 0.57, beam, .beam);
    for ([_]f32{ -2.04, -1.65, 3.69, 5.66 }) |y| {
        rect(t, 0, y, 0, 0.575, 0.156, 0.65, iron, .metal);
        rect(t, 0, y, 0.333, 0.079, 0.079, 0.035, brass, .brass);
    }
    for (sides) |s| {
        box(t.move(s * 1.05, 4.78, 0.075).roll(-s * 0.78), 0.28, 2.42, 0.36, beam, .beam);
        rect(t, s * 1.61, 5.44, 0.25, 0.084, 0.084, 0.071, brass, .brass);
    }
}

// Floorboards extend beyond the western sill for the overhead cutaway.
fn boards() void {
    box(tr(midX, floor - 0.194, midZ), 45, 0.14, hallDepth + 1, dark, .wood);
    const oak = [_]u32{ 0x734333, 0x784032, 0x854f38, 0x684035, 0x643a31, 0x774436 };
    for (0..49) |j| {
        const z = north + fl(j) * 0.694;
        const offset = 3.4 * d.rand(j * 35);
        for (0..6) |i| {
            const x = fl(i) * 8.86 - 19.817 + offset;
            const c = oak[(i * 11 + j * 19 + i * j) % oak.len];
            box(tr(x, floor - 0.077, z), 8.83, 0.154, 0.677, c, .wood);
            if (z > 4) rect(tr(x, floor, z), -4.285, 0, 0.17, 0.066, 0.008, 0.063, dark, .flat);
        }
    }
}

fn wall(t: T, width: f32, bays: usize) void {
    rect(t, 0, 2, -0.14, width, 9.68, 0.28, 0x926451, .plaster);
    const gap = width / fl(bays);
    for (0..bays + 1) |i| oakPost(t.move(gap * fl(i) - width * 0.5, 0, 0.239));
    for ([_]f32{ -2.21, -0.56, 3.86, 5.68 }) |y| rect(t, 0, y, 0.147, width, 0.265, 0.35, dark, .wood);
    for (0..3) |j| for (0..bays * 3) |i| {
        const w = gap / 3;
        const x = (fl(i) + 0.5) * w - width * 0.5;
        rect(t, x, -2.05 + fl(j) * 0.547, 0.104, w - 0.045, 0.525, 0.217, slate[(j + 7 * i) % slate.len], .stone);
    };
}

fn trusses() void {
    box(tr(midX, eave + 0.323, midZ), hallWidth + 0.5, 0.4, hallDepth + 0.65, 0x341e23, .wood);
    for (0..19) |i| box(tr(midX, eave, north + fl(i) * 1.8125), hallWidth + 0.5, 0.28, 0.221, 0x65382a, .wood);
    for (0..6) |i| {
        const x = west + fl(i) * hallWidth / 5;
        box(tr(x, eave - 0.248, midZ), 0.452, 0.58, hallDepth + 0.9, 0x512923, .beam);
        for ([_]f32{ -8, 0, 7.1, 13.35 }) |z| {
            box(tr(x, 5.968, z), 0.829, 0.667, 0.812, beam, .beam);
            box(tr(x, 5.946, z), 0.839, 0.133, 0.825, iron, .metal);
        }
    }
    for ([_]f32{ -11.15, -8, 0, 4.75, 7.1, 13.35 }) |z| box(tr(midX, 5.76, z), hallWidth + 0.5, 0.52, 0.521, 0x4b2620, .wood);
    box(tr(counter.p[0] + 10.8, 5.59, midZ), 0.358, 0.477, hallDepth + 0.86, dark, .beam);
    // Short spandrels support the return beam over the long counter.
    for ([_]f32{ -8, 0, 7.1, 13.35 }) |z| box(tr(east - 2.74, 4.54, z).roll(0.727), 3.16, 0.335, 0.304, grain, .wood);
}

// Arched leaded glass with a night-sky gradient, diamond lattice and golden boss.
fn lancet(t: T) void {
    rect(t, 0, 0.5, -0.46, 3.34, 3.88, 1.28, iron, .stone);
    const panes = [_]u32{ 0x273154, 0x354368, 0x435a84, 0x516d98, 0x6488af };
    for (panes, 0..) |c, i| rect(t, 0, -0.803 + fl(i) * 0.677, 0.212, 2.83, 0.677, 0.098, c, .lit);
    const arch = [_]f32{ 2.85, 2.74, 2.44, 2.03, 1.39 };
    for (arch, 0..) |w, i| rect(t, 0, 2.407 + fl(i) * 0.334, 0.212, w, 0.334, 0.098, if (i < 2) 0x6c99bb else 0x88b8d5, .lit);
    for (sides) |s| {
        rect(t, 1.58 * s, 0.545, 0.211, 0.286, 3.934, 0.38, beam, .beam);
        for (0..4) |i| {
            const a = (fl(i) + 0.5) * pi / 8;
            const stone = t.move(s * 1.564 * @cos(a), 2.404 + 1.564 * @sin(a), -0.312).roll(s * a);
            box(stone, 0.361, 0.591, 1.461, slate[i], .stone);
        }
        for (0..4) |i| {
            const x = (fl(i) - 1.5) * 0.696;
            for (0..3) |j| {
                const y = -0.403 + fl(j) * 1.338;
                box(t.move(x, y, 0.295).roll(s * 0.48), 0.039, 1.537, 0.04, 0x212539, .flat);
            }
        }
        rect(t, s * 1.375, 0.6, 0.32, 0.038, 3.51, 0.054, 0x99bbd3, .lit);
        box(t.move(s * 0.672, 2.978, 0.313).roll(-s * 0.884), 0.057, 1.301, 0.057, iron, .metal);
    }
    rect(t, 0, 3.348, 0.313, 0.064, 1.014, 0.064, iron, .metal);
    for (0..3) |i| rect(t, 0.697 * (fl(i) - 1), 0.69, 0.32, 0.101, 3.806, 0.117, dark, .beam);
    for ([_]f32{ 0.255, 1.594 }) |y| rect(t, 0, y, 0.329, 2.9, 0.081, 0.112, dark, .wood);
    const seal = t.move(0, 2.599, 0.364).pitch(pi / 2);
    cyl(seal, 0.558, 0.072, 8, iron, .metal);
    cyl(seal.move(0, 0.048, 0), 0.461, 0.059, 8, 0xdd994f, .lit);
    box(seal.move(0, 0.091, 0).yaw(pi / 4), 0.456, 0.034, 0.456, 0xffdf96, .lit);
    rect(t, 0, -1.268, 0.301, 3.71, 0.234, 0.744, grain, .wood);
}

fn pennant(t: T, id: usize) void {
    const tint = [_]u32{ 0x285353, 0x912d28, 0x3e3b62 };
    const c = tint[id];
    const cloth = t.move(0, 0, 0.081);
    rect(t, 0, 1.506, 0, 2.302, 0.11, 0.185, brass, .brass);
    rect(cloth, 0, 0.1, 0, 1.82, 2.72, 0.1, c, .cloth);
    box(cloth.move(0, -1.224, 0).roll(pi / 4), 1.282, 1.282, 0.087, c, .cloth);
    for (sides) |s| {
        rect(cloth, s * 0.754, 0.117, 0.063, 0.049, 2.625, 0.028, brass, .cloth);
        box(cloth.move(s * 0.37, -1.543, 0.062).roll(s * pi / 4), 1.08, 0.052, 0.027, brass, .cloth);
        box(t.move(s * 1.16, 1.51, 0).roll(pi / 4), 0.219, 0.219, 0.238, brass, .brass);
        rect(t, s * 1.064, 1.51, -0.506, 0.102, 0.158, 1.061, iron, .metal);
        rect(cloth, s * 0.567, 1.395, 0.038, 0.214, 0.361, 0.119, c, .cloth);
    }
    m.badge(cloth.move(0, 0.091, 0.076).pitch(pi / 2), id, 0.113, cream);
}

// Notices pinned by the side window. Chipped red seals and uneven edges
// pick out the three sheets even when they are only a handful of pixels.
fn ledger(t: T, time: f32) void {
    box(t, 2.821, 2.183, 0.126, dark, .wood);
    for (0..5) |i| rect(t, 0, 0.403 * (fl(i) - 2), 0.068, 2.612, 0.387, 0.064, beam, .wood);
    for (sides) |s| {
        rect(t, s * 1.359, 0, 0.107, 0.122, 2.237, 0.163, grain, .beam);
        rect(t, 0, 1.036 * s, 0.107, 2.632, 0.138, 0.156, grain, .wood);
    }
    for (0..3) |i| {
        const page = t.move((fl(i) - 1) * 0.812, 0.184 - 0.16 * fl(i % 2), 0.12).roll(if (i == 1) 0.087 else -0.092);
        box(page, 0.674, 1.07, 0.018, if (i == 1) 0xe3b36b else 0xc48b54, .flat);
        cyl(page.move(0, 0.453, 0.018).pitch(pi / 2), 0.045, 0.041, 6, iron, .metal);
        for (0..4) |j| rect(page, -0.046, 0.262 - 0.109 * fl(j), 0.017, 0.267 + 0.214 * d.rand(i * 4 + j), 0.037, 0.012, 0x8d542b, .flat);
        cyl(page.move(0.116, -0.296, 0.032).pitch(pi / 2), 0.126, 0.041, 7, 0x922423, .wax);
        box(page.move(0.116, -0.296, 0.056).roll(pi / 4), 0.079, 0.079, 0.013, 0xc24c26, .wax);
    }
    rect(t, 0, -1.178, 0.146, 2.946, 0.143, 0.845, grain, .wood);
    m.candle(t.move(0.834, -1.078, 0.226).scale(0.826), time, 0.3);
    bottle(t.move(-0.992, -1.107, 0.231), 3);
}

fn hearth(time: f32) void {
    const t = tr(5.32, floor, -14.32);
    rect(t, 0, 4.681, -0.13, 4.43, 9.362, 1.029, 0x493237, .stone);
    for (0..4) |row| for (0..3) |i| {
        const x = 1.47 * (fl(i) - 1);
        rect(t, x, 5.17 + 0.778 * fl(row), 0.4, 1.447, 0.746, 0.205, slate[(row * 5 + i) % slate.len], .stone);
    };
    rect(t, 0, 1.76, 0.28, 4.61, 3.09, 0.309, 0x29151b, .flat);
    rect(t, 0, 0.18, 0.89, 5.66, 0.36, 2.81, 0x65515a, .stone);
    rect(t, 0, 0.39, 0.88, 5.29, 0.209, 2.65, 0x846657, .stone);
    for (sides) |s| {
        for (0..4) |i| {
            const w: f32 = if (i % 2 == 0) 0.91 else 0.79;
            rect(t, s * 2.161, 0.749 + fl(i) * 0.557, 0.7, w, 0.531, 1.49, slate[i], .stone);
        }
        for (0..5) |i| {
            const a = (fl(i) + 0.502) * pi / 10;
            const keystone = t.move(s * 2.157 * @cos(a), 2.496 + 1.452 * @sin(a), 0.746).roll(s * a);
            box(keystone, 0.792, 0.482 + 0.157 * @sin(a), 1.492, slate[4 - i], .stone);
        }
    }
    rect(t, 0, 3.508, 0.261, 3.581, 1.902, 1.029, 0x483139, .stone);
    rect(t, 0, 4.529, 0.736, 5.75, 0.338, 2.02, beam, .wood);
    rect(t, 0, 4.699, 0.737, 5.95, 0.089, 2.18, grain, .wood);
    for (sides) |s| {
        for (0..3) |i| m.candle(t.move(s * (1.409 + fl(i) * 0.428), 4.752, 1.19).scale(0.81 + fl(i) * 0.166), time, s + fl(i));
        rect(t, 2.031 * s, 4.116, 1.552, 0.367, 0.777, 0.379, dark, .beam);
        for (0..3) |i| cyl(t.move(3.07 * s, 0.22 + 0.364 * fl(i), 1.102).pitch(pi / 2), 0.199, 1.369, 7, grain, .wood);
    }
    const seal = t.move(0, 4.88, 1.735).pitch(pi / 2);
    cyl(seal, 1.065, 0.232, 10, brass, .brass);
    cyl(seal.move(0, 0.12, 0), 0.995, 0.176, 10, 0x642026, .cloth);
    m.badge(seal.move(0, 0.221, 0), 0, 0.136, cream);
    // Each tongue has a red foot, a folding amber crown and a short hot core.
    for (0..7) |i| {
        const x = (fl(i) - 3) * 0.403;
        const p = t.move(x, 0.51, 1.14 + d.rand(53 * i) * 0.184);
        const y = (1.921 - x * x * 0.676) * (0.923 + 0.179 * @sin(fl(i) * 2.4 + time * 5.68));
        const bend = 0.179 * @sin(time * 5.4 + fl(i) * 2.718);
        const flame = p.roll(bend);
        tube(flame.move(0, y * 0.246, 0), 0.412, 0.31, y * 0.49, 6, 0xdf3d16, .ember);
        tube(flame.move(0, y * 0.692, 0).roll(-1.68 * bend), 0.306, 0.111, y * 0.462, 6, 0xff6120, .ember);
        tube(flame.move(bend, y * 0.963, 0), 0.118, 0.049, y * 0.234, 5, 0xff8734, .ember);
        tube(flame.move(0, y * 0.297, 0.261), 0.305, 0.083, y * 0.622, 5, 0xffbc32, .ember);
        box(p.move(0, y * 0.165, 0.421), 0.373, y * 0.288, 0.25, 0xfff0a1, .lit);
    }
    for (0..9) |i| {
        rect(t, 0.363 * (fl(i) - 4), 0.763, 1.967, 0.049, 0.65, 0.076, dark, .metal);
    }
    rect(t, 0, 1.03, 1.98, 3.063, 0.061, 0.067, iron, .metal);
    for (sides) |s| {
        cyl(t.move(0, 0.689, 1.785).roll(pi * 0.5 + s * 0.181), 0.125, 2.988, 9, 0x4b1e15, .wood);
        box(t.move(s * 1.351, 0.806, 1.864), 0.084, 0.67, 0.195, iron, .metal);
    }
    for (0..25) |i| {
        const y = @mod(d.rand(i * 43) * 2.816 + time * (0.81 + d.rand(i)), 2.816);
        const w = (2.82 - y) * 0.023;
        const x = 2.31 * (d.rand(i * 17) - 0.5) + 0.156 * @sin(fl(i) + y * 4);
        rect(t, x, y + 0.664, 1.506, w, w * 1.6, w, 0xffcd4b, .ember);
    }
}

fn bottle(t: T, k: usize) void {
    const glass = [_]u32{ 0x326654, 0x687346, 0x893435, 0x356a7a, 0x613345 };
    const c = glass[k % glass.len];
    cyl(t.move(0, 0.237, 0), 0.171, 0.474, 7, c, .flat);
    tube(t.move(0, 0.539, 0), 0.171, 0.072, 0.132, 7, c, .flat);
    cyl(t.move(0, 0.713, 0), 0.07, 0.226, 7, c, .flat);
    cyl(t.move(0, 0.806, 0), 0.094, 0.062, 7, brass, .brass);
    if (k % 4 != 0) rect(t, 0, 0.227, 0.159, 0.227, 0.217, 0.025, 0xf3c078, .flat);
    rect(t, -0.078, 0.417, 0.151, 0.037, 0.137, 0.026, 0xa6c5b5, .lit);
}

fn rack(t: T, seed: usize) void {
    rect(t, 0, 0.26, -0.32, 4.326, 5.704, 0.163, 0x25171c, .wood);
    for (sides) |s| rect(t, s * 2.193, 0.467, 0, 0.214, 5.917, 0.763, beam, .beam);
    for (0..5) |row| {
        const shelf = t.move(0, fl(row) * 1.026 - 0.886, 0);
        box(shelf, 4.27, 0.163, 0.765, grain, .wood);
        rect(shelf, 0, -0.027, 0.389, 4.26, 0.056, 0.039, brass, .brass);
        if (row == 4) break;
        for (0..8) |i| {
            const k = i + 19 * row + seed;
            if (d.rand(k * 11) < 0.216) continue;
            const p = shelf.move((fl(i) - 3.5) * 0.478, 0.082, d.rand(k) * 0.21);
            bottle(p.scale(0.654 + 0.44 * d.rand(k + 97)), k);
        }
    }
}

fn tallSeat(t: T) void {
    d.shadow(t.move(0, 0.006, 0), 0.887, 0.73, 124);
    for (0..4) |i| {
        const corner = t.yaw(pi * (0.25 + fl(i) * 0.5));
        box(corner.move(0.489, 0.709, 0).roll(0.134), 0.153, 1.406, 0.143, grain, .beam);
        rect(corner, 0.578, 0.114, 0, 0.182, 0.216, 0.171, iron, .metal);
    }
    d.arc(t.move(0, 0.511, 0), 0.618, 0.116, 12, brass, .brass, 255, 0);
    cyl(t.move(0, 1.33, 0), 0.711, 0.149, 12, beam, .wood);
    cyl(t.move(0, 1.393, 0), 0.716, 0.058, 12, brass, .brass);
    tube(t.move(0, 1.473, 0), 0.671, 0.584, 0.123, 12, 0x942e26, .leather);
}

fn cask(t: T, time: f32, lit: bool) void {
    d.shadow(t.move(0, 0.007, 0), 0.889, 0.824, 144);
    m.barrel(t);
    if (lit) m.candle(t.move(0.106, 1.727, 0.026), time, t.p[0]);
}

fn lantern(t: T, time: f32) void {
    m.lamp(t, time);
    // Dust is brightest as it drifts through a pool of lamplight.
    for (0..9) |i| {
        const a = fl(i) * 2.38 + t.p[0];
        const phase = time * 0.34 + a;
        const glint = 0.021 + 0.016 * @sin(phase * 2.6);
        const p = t.move(0.83 * @sin(a) + 0.23 * @sin(phase), -0.92 + 0.54 * @cos(phase), 0.84 * @cos(a));
        box(p, glint, glint, glint, 0xdb9654, .lit);
    }
}

const stains = [_]u32{ 0x9d542f, 0x854125, 0xa5572e, 0x854323 };

// A narrow bevel catches the light along each plank of the serving counter.
fn countertop(t: T, width: f32, depth: f32, sections: usize) void {
    rect(t, 0, -1.186, 0, width - 0.279, 2.535, depth - 0.343, beam, .wood);
    const gap = (width - 0.38) / fl(sections);
    for (0..sections) |i| {
        const panel = t.move((fl(i) + 0.5) * gap - (width - 0.38) * 0.5, -1.167, depth * 0.5 - 0.168);
        box(panel, gap - 0.096, 1.973, 0.076, 0x4b2220, .beam);
        rect(panel, 0, 0, 0.042, gap - 0.249, 1.813, 0.044, 0x804028, .beam);
        box(panel.move(0, 0, 0.081).roll(pi / 4), 0.295, 0.295, 0.036, brass, .brass);
        rect(panel, gap * 0.5, -0.034, 0.046, 0.11, 2.18, 0.157, dark, .beam);
    }
    const half = depth / 2;
    rect(t, 0, -1.827, half + 0.016, width - 0.36, 0.078, 0.101, brass, .brass);
    rect(t, 0, -0.035, 0, width - 0.156, 0.207, depth - 0.112, dark, .wood);
    const boardDepth = depth * 0.25;
    for (stains, 0..) |c, i| {
        const plank = t.move(0, 0.151, (fl(i) - 1.5) * boardDepth);
        box(plank, width, 0.258, boardDepth - 0.009, c, .oak);
        box(plank.move(0, 0.121, boardDepth * 0.5 - 0.007).pitch(pi / 4), width - 0.04, 0.016, 0.016, 0xdc8750, .wood);
    }
    for (sides) |s| {
        rect(t, 0, 0.014, s * half, width, 0.063, 0.064, brass, .brass);
        rect(t, s * (width / 2 - 0.134), 0.279, 0, 0.024, 0.003, depth, 0xdca568, .inlay);
        for (0..sections * 3) |i| {
            const x = ((fl(i) + 0.5) / fl(sections * 3) - 0.5) * width;
            box(t.move(x, 0.113, s * half).roll(pi / 4), 0.048, 0.048, 0.041, brass, .brass);
        }
    }
}

// The serving end turns around the keeper so his entire walk to the bottle
// racks is behind the bar. Both cut planks meet on the same mitre line.
fn counterBend() void {
    const outside = [_]d.V{ d.v(9.78, 0, 0.75), d.v(5.60, 0, 3.87), d.v(5.60, 0, 5.86) };
    // Narrow the short return beside the keeper's waving elbow.
    const inside = [_]d.V{ d.v(11.82, 0, 0.75), d.v(5.91, 0, 4.32), d.v(5.91, 0, 5.86) };
    const lid = r.counterShift + d.Y * d.s(0.28);
    for (0..2) |j| {
        for (stains, 0..) |color, i| {
            const a = fl(i) * 0.25;
            const b = fl(i + 1) * 0.25;
            const lo = d.mix(outside[j], inside[j], a) + lid;
            const hi = d.mix(outside[j + 1], inside[j + 1], a) + lid;
            d.quad(lo, hi, d.mix(outside[j + 1], inside[j + 1], b) + lid, d.mix(outside[j], inside[j], b) + lid, color, .oak);
        }
        for ([_][2]d.V{ .{ outside[j], outside[j + 1] }, .{ inside[j + 1], inside[j] } }, 0..) |edge, i| {
            const span = edge[1] - edge[0];
            const length = @sqrt(d.dot(span, span));
            const along = span / d.s(length);
            const face = T{ .p = r.counterShift + (edge[0] + edge[1]) * d.s(0.5), .x = along, .z = d.cross(along, d.Y) };
            rect(face, 0, -1.207, -0.116, length, 2.506, 0.143, beam, .beam);
            rect(face, 0, 0.151, -0.012, length, 0.258, 0.024, stains[i * 3], .wood);
            rect(face, 0, 0.014, -0.022, length, 0.063, 0.082, brass, .brass);
            if (i == 0) {
                const count: usize = if (j == 0) 4 else 1;
                const gap = length / fl(count);
                for (0..count) |p| {
                    const panel = face.move(gap * (fl(p) + 0.5) - length * 0.5, -1.159, -0.041);
                    box(panel, gap - 0.09, 2.008, 0.043, 0x4b2220, .beam);
                    rect(panel, 0, 0, 0.023, gap - 0.256, 1.82, 0.035, 0x804028, .beam);
                    box(panel.move(0, 0, 0.058).roll(pi / 4), 0.295, 0.295, 0.036, brass, .brass);
                }
                rect(face, 0, -1.827, 0.022, length, 0.078, 0.101, brass, .brass);
            }
        }
    }
    // Posts close the board ends under the projecting lip at both elbows.
    for ([_][2]f32{ .{ 9.89, 0.69 }, .{ 5.77, 3.96 }, .{ 5.78, 5.89 } }) |p| {
        rect(counter, p[0], -1.222, p[1], 0.294, 2.476, 0.353, dark, .beam);
    }
}

// The entry bay is a room within the hall. These partitions continue around
// the bend of the serving counter, backing the ale casks on the inside.
fn screen(t: T, width: f32, bays: usize) void {
    rect(t, 0, 1.258, 0, width, 7.44, 0.256, 0x82503b, .plaster);
    const gap = width / fl(bays);
    for (0..bays + 1) |i| {
        const post = t.move(gap * fl(i) - 0.5 * width, 0, 0);
        rect(post, 0, 1.258, 0, 0.278, 7.44, 0.374, beam, .beam);
        for ([_]f32{ -2.009, 0.627, 4.25 }) |y|
            rect(post, 0, y, 0, 0.302, 0.129, 0.428, iron, .metal);
    }
    rect(t, 0, -1.185, 0, width, 2.55, 0.281, 0x44221e, .beam);
    for ([_]f32{ -2.27, -0.02, 3.927 }) |y|
        rect(t, 0, y, 0, width, 0.223, 0.334, dark, .wood);
    for (0..bays) |i| {
        const panel = t.move((fl(i) + 0.5) * gap - 0.5 * width, 0, 0);
        rect(panel, 0, -1.136, 0, gap - 0.407, 1.967, 0.307, 0x73402d, .beam);
        for (sides) |s| box(panel.move(s * gap * 0.312, 3.53, 0).roll(-s * 0.78), 0.162, gap * 0.52, 0.344, beam, .wood);
    }
}

fn aleRack(time: f32) void {
    const back = tr(9.54, 0, 3.565).yaw(0.641);
    screen(back, 5.335, 3);
    const ledge = back.move(0, 0.451, 0.691);
    box(ledge, 5.151, 0.23, 1.044, beam, .wood);
    rect(ledge, 0, 0.004, 0.531, 5.16, 0.041, 0.031, brass, .brass);
    for (0..3) |i| {
        const tap = back.move(1.681 * (fl(i) - 1), 1.183, 0.178);
        for (sides) |s| box(tap.move(0.456 * s, -0.463, 0.484).roll(-s * 0.682), 0.233, 0.633, 0.91, dark, .wood);
        // Short, broad tuns leave room to turn between rack and counter.
        var caskBody = tap.pitch(pi * 0.5).scale(0.846);
        caskBody.y = tap.z * d.s(0.59);
        m.barrel(caskBody);
        const front = tap.move(0, 0, 1.029);
        cyl(front.pitch(pi * 0.5), 0.406, 0.037, 12, 0x824021, .wood);
        d.arc(front.move(0, 0, 0.025).pitch(pi * 0.5), 0.382, 0.022, 12, brass, .brass, 255, 0);
        m.badge(front.move(0, 0.091, 0.029).pitch(pi * 0.5), i, 0.032, 0xcf894c);
        cyl(front.move(0, -0.208, 0.126).pitch(pi * 0.5), 0.068, 0.233, 7, brass, .brass);
        cyl(front.move(0, -0.215, 0.199), 0.052, 0.297, 7, brass, .brass);
        rect(front, 0, -0.066, 0.2, 0.196, 0.042, 0.064, dark, .wood);
    }
    const shelf = back.move(0, 2.049, 0.421);
    box(shelf, 5.26, 0.146, 0.684, beam, .wood);
    for (0..10) |k| {
        const place = shelf.move(fl(k) * 0.482 - 2.157, 0.073, 0.034);
        switch (k) {
            2, 7 => m.candle(place.move(0, 0.032, 0), time, fl(k)),
            3, 6 => {},
            else => bottle(place.scale(0.82 + d.rand(k) * 0.48), k),
        }
    }
    const reverse = back.yaw(pi);
    pennant(reverse.move(0, 1.96, 0.196), 2);
    for (sides) |s| {
        const sled = reverse.move(s * 1.701, 0.28, 0.206);
        rect(sled, 0, 0.044, 0.242, 0.797, 0.117, 0.631, beam, .wood);
        box(sled.move(0, -0.198, 0.167).pitch(0.76), 0.127, 0.563, 0.128, dark, .beam);
        m.candle(sled.move(0, 0.135, 0.304), time, s);
    }
}

// The heavy drape separates the entrance from the game. Its rings draw
// towards the end post first, with the hem trailing behind.
fn curtain(g: *const r.Game) void {
    const age: f32 = switch (g.phase) {
        .opening, .welcome, .buy, .choose => 0,
        .walk => g.time,
        .returning => if (g.turningBack()) g.leftAt - g.time else r.returnSeconds - g.time - 0.79,
        else => 1,
    };
    const top = 1 - d.ease((age - 0.031) / 0.491);
    const hem = 1 - d.ease((age - 0.121) / 0.524);
    const pole = tr(6.05, 3.804, 13.15);
    cyl(pole.pitch(pi / 2), 0.057, 6.04, 8, brass, .brass);
    for (sides) |s| rect(pole, 0, 0.347, s * 2.616, 0.094, 0.756, 0.081, iron, .metal);
    const trim = [_]u32{ 0x42212c, 0xbf7744, 0x692430, 0x8e3034, 0x672637, 0xce884a, 0x622232 };
    const levels = [_]f32{ 0, 0.031, 0.044, 0.057, 0.068, 0.943, 0.957, 1 };
    var prev: [levels.len]d.V = undefined;
    for (0..25) |i| {
        const u = fl(i) / 24;
        const ridge = if (i % 2 == 0) @as(f32, -1) else 1;
        const wave = 0.082 * @sin(5 * u + g.clock * 1.92);
        var seam: [levels.len]d.V = undefined;
        for (levels, 0..) |height, k| {
            const span = 0.267 + 5.470 * (top * height + hem * (1 - height));
            seam[k] = d.v(6.032 + ridge * (0.164 - 0.074 * top) + wave * (1 - height), -2.342 + 6.046 * height + 0.04 * ridge * (1 - height), 10.237 + span * u);
        }
        if (i % 3 == 0) d.arc(tr(6.05, 3.787, seam[levels.len - 1][2]).pitch(pi / 2), 0.143, 0.042, 8, brass, .brass, 255, 0);
        if (i != 0) {
            for (trim, 0..) |color, k| d.quad(prev[k], prev[k + 1], seam[k + 1], seam[k], color, .cloth);
        }
        prev = seam;
    }
}

fn porch(g: *const r.Game) void {
    const time = g.clock;
    const long = tr(6.05, 0, 8.265).yaw(pi / 2);
    screen(long, 4.22, 3);
    screen(tr(6.72, 0, 6.15), 1.34, 1);
    screen(tr(7.39, 0, 5.602).yaw(pi / 2), 1.096, 1);
    aleRack(time);
    curtain(g);
    const panel = long.move(0, 0, 0.191);
    pennant(panel.move(-0.36, 1.602, 0.029).scale(0.784), 1);
    const brace = panel.move(1.539, 1.742, -0.042).roll(0.374);
    box(brace, 0.174, 3.47, 0.105, grain, .beam);
    for (sides) |y| box(brace.move(0, 0.819 * y, 0.058).roll(pi / 4), 0.108, 0.108, 0.069, brass, .brass);
    cask(tr(7.03, floor, 9.777), time, true);
    // The lower ceiling and entry truss follow the shorter side room.
    if (d.eye[1] < 4.83) {
        box(tr(12.193, 5.021, 10.93), 12.728, 0.22, 14.159, 0x412427, .wood);
        for (0..8) |i| box(tr(6.025 + fl(i) * 1.674, 4.865, 10.93), 0.145, 0.199, 14.177, beam, .wood);
        for ([_]f32{ 5.06, 8.58, 10.977, 13.61, 16.942 }) |z| {
            box(tr(12.193, 4.493, z), 12.728, 0.633, 0.401, 0x50281e, .wood);
            for (sides) |s| rect(tr(11.878 + 5.079 * s, 4.501, z), 0, 0, 0, 0.175, 0.682, 0.455, iron, .metal);
        }
        lantern(tr(7.0, 2.73, 8.58).scale(0.674), time);
        lantern(tr(15.58, 2.57, 13.61).scale(0.721), time);
    }
}

fn snug(top: T, time: f32) void {
    d.shadow(top.move(0, -2.133, 0), 1.638, 1.352, 122);
    for (sides) |s| {
        const foot = top.move(0, -1.99, s * 0.746);
        box(foot, 2.216, 0.304, 0.273, beam, .wood);
        rect(foot, 0, 0.929, 0, 0.53, 1.769, 0.333, grain, .beam);
        for (sides) |side| box(foot.move(side * 0.486, 1.43, 0).roll(-side * 0.706), 0.158, 0.869, 0.258, beam, .wood);
    }
    rect(top, 0, -1.339, 0, 0.199, 0.298, 2.041, dark, .wood);
    m.bevel(top.move(0, -0.209, 0), 2.868, 0.212, 2.463, 0.054, dark, .wood);
    for (0..5) |i| rect(top, 0, -0.061, (fl(i) - 2) * 0.51, 2.956, 0.122, 0.502, stains[i % stains.len], .oak);
    for (sides) |s| {
        const chair = top.move(0.145 * s, -2.142, s * 2.388).yaw(if (s > 0) pi + 0.09 else 0.237);
        tallSeat(chair);
        people.patron(chair.move(0, 0.32, 0), if (s > 0) 0 else 1, time);
    }
    bottle(top.move(0.934, 0, -0.341), 0);
    m.candle(top.move(0.904, 0.033, 0.257), time, 3);
    cyl(top.move(-0.531, 0.038, 0.021), 0.513, 0.073, 12, brass, .brass);
    for (0..4) |i| {
        const roll = top.move(-0.531, 0.131, 0.021).yaw(fl(i) * pi / 2).move(0.233, 0, 0);
        d.tube(roll, 0.159, 0.124, 0.116, 7, 0xc37b32, .wood);
    }
}

fn taproom(time: f32) void {
    countertop(counter.move(10.8, 0, -6.525).yaw(-pi / 2), 14.55, 2.04, 10);
    counterBend();
    countertop(counter.move(9.125, 0, 6.65), 7.05, 1.58, 5);
    rect(counter, 5.622, 0.014, 6.65, 0.082, 0.063, 1.58, brass, .brass);
    const end = counter.move(5.717, -1.186, 6.65).yaw(-pi / 2);
    box(end, 1.181, 1.955, 0.065, dark, .beam);
    rect(end, 0, 0, 0.041, 1.02, 1.792, 0.043, grain, .beam);
    box(end.move(0, 0, 0.083).roll(pi / 4), 0.298, 0.298, 0.03, brass, .brass);
    for (sides) |s| rect(end, 0, s * 0.895, 0.075, 1.169, 0.051, 0.088, brass, .brass);
    tallSeat(tr(11.09, floor, 12.59).yaw(-0.49));
    for ([_]f32{ -8.91, -4.145, 0.629, 5.395, 10.167 }, 0..) |z, i| rack(tr(east - 1.031, 0, z).yaw(-pi / 2), i * 19);
    // The player uses the short counter. The east end is a staff entrance.
    const runner = counter.move(8.68, floor + 0.007, 4.955);
    box(runner, 3.94, 0.012, 1.60, 0x702528, .cloth);
    for (sides) |s| rect(runner, 0, 0.009, s * 0.673, 3.94, 0.008, 0.051, brass, .cloth);
    // Leave the east chair's pull-out path clear of stools.
    for ([_]f32{ -12.67, -10.39, -7.96, -5.82, -3.70 }, 0..) |z, i| {
        tallSeat(counter.move(8.9, floor, z));
        if (i == 0) people.barPatron(counter.move(8.9, floor + 0.32, z).yaw(pi * 0.5 + 0.127), 2, time);
        const mark = counter.move(10.331, 0.285, z);
        d.arc(mark, 0.318, 0.044, 17, 0x4b201c, .wood, 180, 5);
        if (i != 0 and i % 3 != 1) m.mug(mark.move(0.218, 0.451, 0.197).scale(0.93).yaw(0.364 * fl(i)));
        bottle(counter.move(11.288, 0.282, z + 0.509).yaw(-pi / 2), 6 * i);
    }
    m.candle(counter.move(9.46, 0.311, 6.812).scale(0.82), time, 0);
    m.candle(counter.move(9.981, 0.317, 7.016).scale(1.12), time, 1);
    bottle(counter.move(10.51, 0.281, 6.321).scale(1.26), 0);
    bottle(counter.move(10.952, 0.281, 6.619).scale(0.94), 4);
    if (d.eye[1] < 5.45) {
        for ([_]f32{ -11, -4.6, 0.3 }) |z| lantern(counter.move(10.8, 2.6, z), time);
    }
}

fn backRoom(time: f32) void {
    // The inn's kitchen is tucked under the beam beside the chimney.
    rack(tr(-2.718, 0, -13.981), 266);
    pennant(tr(1.245, 1.99, -13.98), 1);
    lancet(tr(-9.71, 0.124, -14.07));
    pennant(tr(-6.811, 1.99, -13.98), 2);
    countertop(tr(-6.891, -0.598, -12.712), 7.566, 1.618, 5);
    const runner = tr(-6.968, -0.31, -12.655);
    box(runner, 2.432, 0.019, 1.52, 0x882228, .cloth);
    rect(runner, 0, -0.743, 0.778, 2.432, 1.498, 0.047, 0x842527, .cloth);
    for (sides) |side| {
        rect(runner, 1.059 * side, 0.014, 0, 0.05, 0.011, 1.52, brass, .cloth);
        rect(runner, 1.059 * side, -0.743, 0.808, 0.05, 1.49, 0.012, brass, .cloth);
    }
    rect(runner, 0, -1.341, 0.808, 2.43, 0.069, 0.016, brass, .cloth);
    for (0..13) |i| rect(runner, (fl(i) - 6) * 0.186, -1.53, 0.79, 0.112, 0.109, 0.064, 0xb96f48, .cloth);
    for (0..2) |i| {
        const x = -8.27 + 2.592 * fl(i);
        tallSeat(tr(x, floor, -10.901));
        bottle(tr(x + 0.531, -0.317, -13.14), i * 8);
        m.candle(tr(x, -0.286, -13.14), time, x);
        people.patron(tr(x, floor + 0.32, -10.901).yaw(if (i == 0) pi - 0.454 else pi + 0.26), i, time);
    }
    // A copper chafing pot on an articulated hook above the service bench.
    const hook = tr(-4.137, 2.072, -12.36);
    rect(hook, 0, 2.275, 0, 0.043, 4.55, 0.047, iron, .metal);
    d.arc(hook.pitch(pi / 2), 0.388, 0.05, 12, iron, .metal, 255, 0);
    const pot = hook.move(0, -0.514, 0);
    tube(pot, 0.347, 0.526, 0.328, 12, 0xaa5428, .brass);
    cyl(pot.move(0, 0.156, 0), 0.538, 0.067, 12, brass, .brass);
    for (0..3) |i| cask(tr(-2.237 + 1.401 * fl(i), floor, -13.393), time, i == 1);
    if (d.eye[1] < 5.45) {
        for ([_]f32{ -8.25, -2.25 }) |x| lantern(tr(x, 2.75, -11.15), time);
    }
    hearth(time);
}

// Four chains meet above the playing table.
fn wheel(t: T, time: f32) void {
    for (0..8) |i| {
        const a = t.yaw(fl(i) * pi / 4);
        const bracket = a.move(1.326, 0, 0);
        box(bracket, 0.106, 0.163, 1.123, iron, .metal);
        rect(bracket, 0, 0.076, 0, 0.128, 0.03, 1.125, brass, .brass);
        if (i % 2 == 0) box(a.move(0.733, 0.635, 0).roll(pi / 4), 0.064, 1.826, 0.064, iron, .metal);
        m.candle(bracket.move(0, 0.092, 0).scale(0.765), time, fl(i));
    }
    cyl(t.move(0, 1.275, 0), 0.238, 0.317, 8, brass, .brass);
}

// Knee braces rise to a low lintel. Guests can see a second bay through
// the first as they round the corner with a tankard in hand.
fn arcade(t: T, width: f32) void {
    for (sides) |s| {
        const pier = t.move(s * width * 0.5, 0, 0);
        rect(pier, 0, 1.03, 0, 0.536, 6.98, 0.584, 0x4a2922, .beam);
        m.bevel(pier.move(0, -2.182, 0), 0.854, 0.556, 0.913, 0.072, 0x674949, .stone);
        for ([_]f32{ -1.946, -1.617, 2.116, 2.313, 4.097 }) |y| {
            rect(pier, 0, y, 0, 0.655, 0.129, 0.691, iron, .metal);
            for (sides) |side| rect(pier, 0, y, side * 0.359, 0.059, 0.069, 0.035, brass, .brass);
        }
        for (sides) |face| {
            const cap = pier.move(0, 0.656, face * 0.299);
            rect(cap, 0, 0, 0, 0.319, 2.954, 0.029, 0x693829, .beam);
            box(cap.move(0, 0.921, 0.023).roll(pi * 0.25), 0.184, 0.184, 0.022, brass, .brass);
        }
        box(pier.move(-0.809 * s, 3.435, 0).roll(s * 0.727), 0.334, 2.445, 0.457, beam, .wood);
        box(pier.move(-1.612 * s, 4.084, 0).roll(0.276 * s), 2.018, 0.193, 0.397, grain, .wood);
        rect(pier, 0, 4.357, 0, 0.784, 0.214, 0.878, grain, .wood);
    }
    rect(t, 0, 4.724, 0, width + 0.799, 0.521, 0.638, 0x47211a, .wood);
    rect(t, 0, 4.513, 0, width + 0.762, 0.067, 0.693, grain, .wood);
    for (sides) |s| rect(t, 1.615 * s, 4.739, 0, 0.194, 0.603, 0.704, iron, .metal);
}

fn rug(t: T, length: f32) void {
    box(t, length, 0.018, 2.427, 0x5d2130, .cloth);
    for (sides) |s| {
        rect(t, 0, 0.011, s * 1.062, length - 0.038, 0.007, 0.061, 0xb9773a, .cloth);
        rect(t, 0, 0.011, s * 0.901, length - 0.038, 0.007, 0.137, 0x933932, .cloth);
        for (0..17) |i| rect(t, s * 0.5 * length, 0, 0.132 * (fl(i) - 8), 0.231 - 0.066 * d.rand(i), 0.014, 0.076, 0xbc854d, .cloth);
    }
    for (0..9) |i| {
        const p = t.move((fl(i) - 4) * length / 9, 0.012, 0).yaw(pi * 0.25);
        box(p, 0.891, 0.007, 0.891, 0xa14a36, .cloth);
        rect(p, 0, 0.005, 0, 0.707, 0.007, 0.707, 0x71222a, .cloth);
        rect(p, 0, 0.009, 0, 0.203, 0.009, 0.203, 0xc58d43, .cloth);
    }
}

fn gallery(time: f32) void {
    const arch = tr(-4.86, 0, 14.591).yaw(pi / 2);
    arcade(arch, 4.922);
    if (d.eye[1] < 4.84) {
        rect(arch, 0, 5.324, -3.927, 6.188, 0.762, 8.26, 0x342023, .wood);
        for (0..5) |i| rect(arch, 0, 4.914, -0.561 - 1.69 * fl(i), 6.135, 0.221, 0.248, 0x5a3428, .wood);
        for (sides) |s| rect(arch, 2.469 * s, 4.754, -3.976, 0.442, 0.417, 8.168, beam, .beam);
        box(tr(-4.977, 4.708, 12.42), 2.23, 0.175, 0.163, beam, .wood);
        lantern(tr(-4.06, 2.75, 12.42).scale(0.697), time);
        lantern(tr(-4.27, 2.31, 16.60).scale(0.823), time);
        lantern(tr(-8.78, 2.47, 14.29).scale(0.845), time);
    }
    cask(tr(-5.916, floor, 16.672), time, false);
    cask(tr(-3.904, floor, 16.723), time, true);
    rug(tr(1.51, floor + 0.012, 12.931), 8.113);
    if (inView(-8.78, 13.98, 3.46, 3.38)) snug(tr(-8.78, -0.318, 13.98).yaw(-0.845), time);
}

fn farWall(g: *const r.Game) void {
    wall(tr(-2.34, 0, south).yaw(pi), 20.92, 4);
    wall(tr(15.29, 0, south).yaw(pi), 6.42, 1);
    for ([_]f32{ -8.25, 1.50 }) |x| lancet(tr(x, 0.124, 17.073).yaw(pi));
    for ([_]f32{ -5.57, 14.79 }, 0..) |x, i|
        pennant(tr(x, 1.74, 17.109).yaw(pi), i % 3);
    @import("entry.zig").door(g);
}

// Test the whole furnished wall against the four edges of the extended
// 1600 x 864 render area. A heading alone cannot tell which corner is visible.
fn inView(x: f32, z: f32, halfWidth: f32, halfDepth: f32) bool {
    const centre = d.v(x, 2.15, z) - d.eye;
    const radius = d.v(halfWidth, 4.8, halfDepth);
    for (sides) |sign| {
        const horizontal = d.front * d.s(800.0 / 360.0) + d.right * d.s(sign * d.focal);
        const vertical = d.front * d.s(432.0 / 360.0) + d.up * d.s(sign * d.focal);
        for ([_]d.V{ horizontal, vertical }) |n| if (d.dot(centre, n) + d.dot(radius, @abs(n)) < 0) return false;
    }
    return true;
}

// Fade the chandelier before the moving lens reaches its candles.
pub fn overhead(time: f32) void {
    const rise = d.ease((5.45 - d.eye[1]) / 1.20);
    const t = tr(-1.72, 4.343, 4.75);
    const gap = d.eye - t.p;
    const opacity = rise * d.ease((@sqrt(d.dot(gap, gap)) - 3.3) / 2.53);
    if (opacity == 0) return;
    const first = d.out.count;
    wheel(t, time);
    if (opacity < 1) {
        const alpha: u32 = @intFromFloat(opacity * 255);
        for (d.out.vertices[first..d.out.count]) |*p| p.rgba = (p.rgba & 0xffffff) | (alpha << 24);
    }
}

pub fn room(g: *const r.Game) void {
    const time = g.clock;
    // A trailing lens can cross a divider when the piece rebounds along
    // the near edge. Cut away only the bay between that lens and the board.
    const follow = switch (g.phase) {
        .aim, .rolling, .settle, .finish => true,
        .returning => g.leftFrom != .walk and g.time < 0.84,
        else => false,
    };
    const eyeX = d.eye[0];
    const eyeZ = d.eye[2];
    const behindCounter = follow and eyeX > 5.72 and (eyeZ > 5.67 or (eyeX > 6.62 and 0.748 * eyeX + eyeZ > 9.86));
    const behindArch = follow and eyeX < -3.42 and eyeZ > 11.56;
    boards();
    if (d.eye[1] < 5.45) trusses();
    if (inView(midX, -11.5, hallWidth * 0.5 + 1, 4.2)) {
        wall(tr(midX, 0, north), hallWidth, 5);
        lancet(tr(9.7, 0.124, -14.136));
        backRoom(time);
    }
    if (inView(west + 1, midZ, 2.15, hallDepth * 0.5 + 1)) {
        const left = tr(west, 0, midZ).yaw(pi / 2);
        wall(left, hallDepth, 6);
        for ([_]f32{ -6.2, 2.25, 9.6 }) |z| lancet(tr(west + 0.837, 0.131, z).yaw(pi / 2));
        ledger(tr(west + 0.778, 1.342, -1.72).yaw(pi / 2), time);
        for ([_]f32{ -9.85, 5.87, 14.5 }, 0..) |z, i| pennant(tr(west + 0.959, 1.911, z).yaw(pi / 2), i);
        for (0..2) |i| cask(tr(west + 1.797, floor, 6.08 + fl(i) * 1.454), time, i == 1);
    }
    if (inView(12.46, midZ, 7.1, hallDepth * 0.5 + 1)) {
        wall(tr(east, 0, midZ).yaw(-pi / 2), hallDepth, 6);
        for ([_]f32{ -13.1, 14.75 }) |z| lancet(tr(east - 0.88, 0.124, z).yaw(-pi / 2));
        taproom(time);
    }
    if (!behindCounter and inView(11.69, 10.0, 7.13, 8.38)) porch(g);
    if (inView(15.58, 13.61, 2.31, 3.64)) snug(tr(15.58, -0.318, 13.61), time);
    if (!behindArch and inView(-3.15, 14.51, 9.55, 3.01)) gallery(time);
    if (inView(midX, south - 0.85, hallWidth * 0.5 + 1, 1.46)) farWall(g);
}
