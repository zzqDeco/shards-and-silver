const layout = @import("layout.zig");
// Argent Hart inn. All four walls continue behind the player as the view orbits.
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const bar = @import("bar.zig");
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

const floor = layout.floor;
const eave = 6.72;
const west = layout.west;
const east = layout.east;
const north = layout.north;
const south = layout.south;
const hallWidth = east - west;
const hallDepth = south - north;
const midX = (west + east) * 0.5;
const midZ = (north + south) * 0.5;
const counter = r.bar;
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
    box(tr(counter.p[0], 5.59, midZ), 0.358, 0.477, hallDepth + 0.86, dark, .beam);
    // Short spandrels support the return beam over the long counter.
    for ([_]f32{ -8, 0, 7.1, 13.35 }) |z| box(tr(east - 2.74, 4.54, z).roll(0.727), 3.16, 0.335, 0.304, grain, .wood);
}

// One uninterrupted view through each opening. A thin central mullion
// carries the weight of the arch without overlaying multiple lattices.
fn lancet(t: T) void {
    const spring = 2.39;
    const radius = 1.44;
    const glass = t.move(0, spring, 0.224);
    const base = -1.16 - spring;
    d.quad(glass.move(-radius, base, 0).p, glass.move(radius, base, 0).p, glass.move(radius, 0, 0).p, glass.move(-radius, 0, 0).p, 0x638cb6, .pane);
    for (0..12) |i| {
        const a = fl(i) * pi / 12;
        const b = fl(i + 1) * pi / 12;
        const p = glass.move(radius * @cos(a), radius * @sin(a), 0).p;
        const q = glass.move(radius * @cos(b), radius * @sin(b), 0).p;
        d.quad(glass.p, p, q, q, 0x638cb6, .pane);
        const arch = t.move(0, spring, 0.03).roll((a + b) * 0.5).move(1.566, 0, 0);
        box(arch, 0.304, 0.416, 0.687, slate[i % slate.len], .stone);
    }
    for (sides) |s| {
        rect(t, 1.56 * s, 0.626, 0.058, 0.294, 3.61, 0.621, beam, .beam);
        rect(t, 1.56 * s, spring, 0.081, 0.411, 0.191, 0.738, grain, .wood);
        box(t.move(0.495 * s, spring + 0.478, 0.273).roll(-s * 0.78), 0.048, 1.37, 0.055, dark, .beam);
    }
    rect(t, 0, 1.337, 0.268, 0.084, 4.98, 0.103, dark, .beam);
    rect(t, 0, spring, 0.268, 2.872, 0.089, 0.104, dark, .beam);
    box(t.move(0, spring, 0.345).roll(pi / 4), 0.158, 0.158, 0.055, brass, .brass);
    rect(t, 0, -1.268, 0.204, 3.71, 0.234, 0.844, grain, .wood);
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
    const t = layout.hearth;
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
    // Fast sparks leave the coals, slow down in the draught, then cool.
    for (0..56) |i| {
        const seed = d.rand(i * 47 + 121);
        const clock = time * (0.51 + 0.76 * seed) + d.rand(i + 53);
        const u = @mod(clock, 1);
        const phase = fl(i) * 2.39 + @floor(clock) * 1.72;
        const height = 0.81 + (2.42 + 0.68 * @sin(phase)) * (1.54 * u - 0.54 * u * u);
        const x = 2.06 * (seed - 0.5) + 0.27 * u * @sin(phase + u * 9.4);
        const z = 1.28 + 0.44 * d.rand(i * 7) + 0.1 * @sin(u * 8 + phase);
        const p = t.move(x, height, z).roll(0.48 * @cos(phase + 8 * u));
        const w = (0.025 + 0.048 * d.rand(7 + i)) * (1 - u * u);
        const hot: u32 = if (u < 0.29) 0xffef9e else if (u < 0.66) 0xffaf3b else 0xe95022;
        box(p, w, w * (1.19 + seed), w, hot, .ember);
        if (i % 3 == 0) rect(p, 0, -w * 2.1, 0, w * 0.65, w * 1.32, w * 0.7, 0xea5624, .ember);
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
    stool(t, 0x942e26);
}

pub fn stool(t: T, leather: u32) void {
    d.shadow(t.move(0, 0.006, 0), 0.887, 0.73, 124);
    for (0..4) |i| {
        const corner = t.yaw(pi * (0.25 + fl(i) * 0.5));
        box(corner.move(0.489, 0.709, 0).roll(0.134), 0.153, 1.406, 0.143, grain, .beam);
        rect(corner, 0.578, 0.114, 0, 0.182, 0.216, 0.171, iron, .metal);
    }
    for (sides) |side| {
        rect(t, 0.357 * side, 0.537, 0, 0.103, 0.098, 0.816, dark, .beam);
        rect(t, 0, 0.537, 0.357 * side, 0.808, 0.098, 0.103, grain, .beam);
    }
    d.arc(t.move(0, 0.594, 0), 0.611, 0.122, 12, brass, .brass, 255, 0);
    for (0..12) |i| box(t.yaw(fl(i) * pi / 6).move(0.663, 1.468, 0), 0.035, 0.047, 0.042, brass, .brass);
    cyl(t.move(0, 1.33, 0), 0.711, 0.149, 12, beam, .wood);
    cyl(t.move(0, 1.393, 0), 0.716, 0.058, 12, brass, .brass);
    tube(t.move(0, 1.473, 0), 0.671, 0.584, 0.123, 12, leather, .leather);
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
    const half = depth / 2;
    const face = t.move(0, 0, half - 0.092);
    bar.molding(face, width);
    bar.rail(face, width);
    const gap = width / fl(sections);
    for (0..sections) |i| {
        const panel = face.move((fl(i) + 0.5) * gap - width / 2, -1.201, 0);
        const span = (gap - 0.18) / 4;
        for (0..4) |j| {
            const x = (fl(j) - 1.5) * span;
            rect(panel, x, 0, -0.037, span - 0.011, 1.844, 0.083, stains[(i * 3 + j) % 4], .beam);
        }
        for (sides) |s| {
            rect(panel, 0, 0.817 * s, 0.028, gap - 0.123, 0.089, 0.061, 0x4c231b, .wood);
            box(panel.move((gap / 2 - 0.214) * s, 0.682, 0.038).roll(-s * 0.785), 0.102, 0.411, 0.092, beam, .wood);
        }
        bar.post(face.move(-width / 2 + (fl(i) + 0.07) * gap, 0, 0));
    }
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

// Mitred oak courses turn through a single square corner. The brass rails
// wrap the same corner post on both faces.
fn elbow(t: T) void {
    const half = 0.79;
    rect(t, 0, -1.18, 0, 1.39, 2.56, 1.39, beam, .beam);
    rect(t, 0.623, -1.17, 0.623, 0.244, 2.56, 0.244, dark, .beam);
    for ([_]T{ t, t.yaw(pi / 2) }, 0..) |side, k| {
        const sign: f32 = if (k == 0) 1 else -1;
        const face = side.move(-0.094 * sign, -1.17, 0.676);
        box(face, 1.29, 2.23, 0.124, dark, .beam);
        rect(face, 0, 0, 0.073, 1.065, 1.971, 0.045, 0x804028, .beam);
        bar.molding(side.move(0, 0, 0.698), 1.58);
        bar.rail(side.move(0.107 * sign, 0, 0.698), 1.794);
        bar.post(side.move(0.512 * sign, 0, 0.729));
        for (sides) |s| {
            rect(side, 0, 0.151, s * 0.777, 1.58, 0.257, 0.026, stains[0], .wood);
            rect(side, 0, 0.014, s * half, 1.58, 0.063, 0.064, brass, .brass);
        }
        for (stains, 0..) |color, j| {
            const a = (fl(j) - 2) * 0.395;
            const b = a + 0.395;
            const p = side.move(0, 0.28, 0);
            const left = p.move(-sign * half, 0, a).p;
            const right = p.move(sign * a, 0, a).p;
            const high = p.move(sign * b, 0, b).p;
            const low = p.move(-sign * half, 0, b).p;
            if (k == 0) d.quad(low, high, right, left, color, .oak) else d.quad(low, left, right, high, color, .oak);
        }
    }
    m.bevel(t.move(0.774, 0.123, 0.774), 0.218, 0.282, 0.218, 0.036, brass, .brass);
    cyl(t.move(1.004, -1.86, 1.004), 0.09, 0.13, 10, brass, .brass);
    box(t.move(0, 0.281, 0).yaw(-pi / 4), 2.22, 0.004, 0.033, brass, .inlay);
    const tile = t.move(0, 0.285, 0).yaw(pi / 4);
    box(tile, 0.65, 0.006, 0.65, brass, .inlay);
    box(tile.move(0, 0.004, 0), 0.572, 0.007, 0.572, dark, .wood);
    m.badge(t.move(0, 0.296, 0), 0, 0.035, cream);
}

fn aleRack() void {
    const back = tr(east - 0.57, 0, counter.p[2]).yaw(-pi / 2);
    rect(back, 0, 1.258, 0, 5.48, 5.35, 0.27, 0x44221e, .wood);
    for (sides) |s| {
        rect(back, 2.711 * s, 0.621, 0.216, 0.23, 6.15, 0.375, grain, .beam);
        for ([_]f32{ -1.94, 0.41, 2.02, 3.42 }) |y| rect(back, 2.711 * s, y, 0.216, 0.268, 0.124, 0.404, brass, .brass);
    }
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
        if (k != 3 and k != 6) bottle(place.scale(0.82 + d.rand(k) * 0.48), k);
    }
    rect(back, 0, 0.043, 0.417, 5.335, 0.84, 0.56, 0x643425, .beam);
    for (0..5) |i| rect(back, (fl(i) - 2) * 1.02, -1.098, 0.325, 0.973, 2.473, 0.66, beam, .beam);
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
    // The door faces the short return. From the stool the long rail runs
    // left into the room, with a clear staff entrance at its far end.
    const corner = layout.corner;
    countertop(corner.move(-12.04, 0, 0), 22.5, 1.58, 14);
    elbow(corner);
    countertop(corner.move(0, 0, -2.85).yaw(pi / 2), 4.12, 1.58, 3);
    aleRack();
    for ([_]f32{ -9.04, -4.29, 3.07 }, 0..) |z, i| {
        rack(tr(east - 1.031, 0, z).yaw(-pi / 2), i * 19);
    }
    pennant(tr(east - 0.91, 1.21, -0.64).yaw(-pi / 2).scale(0.78), 1);
    const runner = counter.move(-2.16, floor + 0.007, -2.16);
    box(runner, 9.47, 0.012, 1.77, 0x702528, .cloth);
    for (sides) |s| rect(runner, 0, 0.009, s * 0.778, 9.47, 0.008, 0.051, brass, .cloth);

    tallSeat(r.barSeat);
    for (layout.stools, 0..) |x, i| {
        const chair = layout.highStool(i);
        tallSeat(chair);
        const mark = counter.move(x, 0.285, 0.26);
        d.arc(mark, 0.318, 0.044, 17, 0x4b201c, .wood, 180, 5);
        if (layout.atCounter(i)) {
            people.barPatron(chair.move(0, 0.32, 0).yaw(pi + 0.087), if (i == 0) 2 else 0, time);
        } else if (i == 2 or i == 4) m.mug(mark.move(0.218, 0.451, 0.197).scale(0.93).yaw(0.364 * fl(i)));
        if (i < 6) bottle(counter.move(x + 0.55, 0.281, -0.49), 6 * i);
    }
    // No candle stands on either worktop. The lanterns are fastened to
    // the continuous beam above the serving rail.
    if (d.scene.eye[1] < 5.45) {
        for (layout.barLights) |lamp| {
            rect(lamp.move(0, 2.25, 0), 0, 0, 0, 0.402, 0.494, 0.206, iron, .metal);
            lantern(lamp.scale(0.78), time);
        }
    }
    bar.service();
    cask(tr(16.46, floor, 13.66), time, false);
    cask(tr(15.26, floor, 14.49), time, false);
}

// Smaller public tables frame the central aisle. Keep the play space open
// for the travelling camera, including the longer side of the third seat.
fn supperTable(top: T, time: f32, occupied: bool) void {
    d.shadow(top.move(0, -2.13, 0), 1.65, 1.6, 113);
    for (0..3) |i| {
        const foot = top.yaw(fl(i) * d.tau / 3);
        box(foot.move(0, -1.978, 0.485), 0.274, 0.298, 1.10, dark, .wood);
        box(foot.move(0, -0.535, 0.496).pitch(-0.89), 0.196, 1.01, 0.228, grain, .beam);
    }
    tube(top.move(0, -1.053, 0), 0.247, 0.186, 1.78, 10, grain, .beam);
    for ([_]f32{ -1.86, -1.64, -0.68 }) |h| cyl(top.move(0, h, 0), 0.27, 0.084, 10, iron, .metal);
    cyl(top.move(0, -0.202, 0), 1.59, 0.174, 18, dark, .wood);
    cyl(top.move(0, -0.085, 0), 1.641, 0.119, 18, brass, .brass);
    tube(top.move(0, -0.045, 0), 1.66, 1.609, 0.09, 18, if (occupied) 0x884a28 else 0x773820, .oak);
    d.arc(top.move(0, 0.004, 0), 1.473, 0.032, 18, brass, .inlay, 255, 0);
    const glass = top.move(-0.586, 0.0, -0.188);
    bottle(glass, if (occupied) 2 else 5);
    for (sides) |side| {
        const seat = layout.supperSeat(top, side);
        tallSeat(seat);
        if (occupied and side < 0) people.patron(seat.move(0, 0.32, 0), 1, time);
        const mug = top.move(0.138 * side, 0, side * 0.978);
        d.arc(mug, 0.325, 0.046, 15, dark, .wood, 185, 4);
        m.mug(mug.move(0.03, 0.364, -0.04).yaw(side * 0.58).scale(0.75));
    }
    const plate = top.move(0.612, 0.048, -0.089);
    tube(plate, 0.346, 0.446, 0.092, 14, 0xb57942, .brass);
    for (0..3) |i| {
        const bun = plate.yaw(fl(i) * d.tau / 3).move(0.195, 0.113, 0);
        tube(bun, 0.151, 0.116, 0.14, 8, 0xc67e3b, .wood);
        cyl(bun.move(0, 0.078, 0), 0.088, 0.031, 8, 0xedad5d, .wood);
    }
}

fn backRoom(time: f32) void {
    // The inn's kitchen is tucked under the beam beside the chimney.
    rack(tr(-2.718, 0, -13.981), 266);
    pennant(tr(1.245, 1.99, -13.98), 1);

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
        const chair = layout.rearGuests.move(2.592 * fl(i), 0, 0);
        const x = chair.p[0];
        tallSeat(chair);
        bottle(tr(x + 0.531, -0.317, -13.14), i * 8);
        m.candle(tr(x, -0.286, -13.14), time, x);
        people.patron(chair.move(0, 0.32, 0).yaw(if (i == 0) pi - 0.454 else pi + 0.26), i, time);
    }
    // A copper chafing pot on an articulated hook above the service bench.
    const hook = tr(-4.137, 2.072, -12.36);
    rect(hook, 0, 2.275, 0, 0.043, 4.55, 0.047, iron, .metal);
    d.arc(hook.pitch(pi / 2), 0.388, 0.05, 12, iron, .metal, 255, 0);
    const pot = hook.move(0, -0.514, 0);
    tube(pot, 0.347, 0.526, 0.328, 12, 0xaa5428, .brass);
    cyl(pot.move(0, 0.156, 0), 0.538, 0.067, 12, brass, .brass);
    for (0..3) |i| cask(tr(-2.237 + 1.401 * fl(i), floor, -13.393), time, i == 1);
    if (d.scene.eye[1] < 5.45) {
        for (layout.backLights[0..2]) |lamp| lantern(lamp, time);
    }
    hearth(time);
}

// The viewer usually sees the underside. Carry the enamel, brass edging
// and cast droplets around both faces of the forged band.
fn wheel(mount: T, time: f32) void {
    const t = mount.move(0, 1.35, 0).roll(0.026 * @sin(1.16 * time)).pitch(0.016 * @sin(1.65 * time)).move(0, -1.35, 0);
    const gold = 0xf4bb62;
    const enamel = 0x23827c;
    for (0..8) |i| {
        const a = t.yaw(fl(i) * pi / 4);
        const band = a.move(1.326, 0, 0);
        box(band, 0.183, 0.227, 1.106, 0x513237, .metal);
        rect(band, 0.094, 0, 0, 0.023, 0.144, 1.019, enamel, .flat);
        for (sides) |s| {
            rect(band, 0, s * 0.112, 0, 0.222, 0.045, 1.126, gold, .brass);
            box(band.move(0.121, 0, s * 0.292).pitch(pi / 4), 0.043, 0.091, 0.091, gold, .brass);
            rect(band, 0, -0.139, s * 0.303, 0.136, 0.019, 0.378, enamel, .flat);
        }
        box(band.move(0.124, 0, 0).pitch(pi / 4), 0.047, 0.177, 0.177, 0xffbf50, .lit);
        tube(band.move(0, 0.163, 0), 0.103, 0.241, 0.122, 8, brass, .brass);
        m.candle(band.move(0, 0.225, 0).scale(0.855), time, fl(i));
        tube(band.move(0, -0.183, 0), 0.08, 0.16, 0.093, 8, gold, .brass);
        tube(band.move(0, -0.302, 0), 0.012, 0.083, 0.184, 5, 0x419a87, .metal);
        if (i % 2 == 0) {
            const cable = a.move(1.21, 0.107, 0).roll(0.744);
            for (0..9) |j| {
                var link = cable.move(0, 0.101 + fl(j) * 0.187, 0).yaw(fl(j % 2) * pi / 2).pitch(pi / 2);
                link.x *= d.s(0.62);
                d.arc(link, 0.127, 0.032, 8, if (j % 3 == 0) gold else iron, .metal, 255, 0);
            }
        }
    }
    cyl(t.move(0, 1.354, 0), 0.229, 0.254, 8, brass, .brass);
    cyl(t.move(0, 0.833, 0), 0.046, 0.812, 8, iron, .metal);
    tube(t.move(0, 0.394, 0), 0.386, 0.076, 0.281, 8, gold, .brass);
    tube(t.move(0, 0.031, 0), 0.221, 0.308, 0.451, 8, 0xffb347, .ember);
    for (0..8) |i| box(t.yaw(fl(i) * pi / 4).move(0.254, 0.034, 0).roll(-0.19), 0.051, 0.472, 0.045, iron, .metal);
    tube(t.move(0, -0.235, 0), 0.108, 0.268, 0.142, 8, brass, .brass);
    tube(t.move(0, -0.398, 0), 0.012, 0.105, 0.194, 5, gold, .brass);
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
    if (d.scene.eye[1] < 4.84) {
        rect(arch, 0, 5.324, -3.927, 6.188, 0.762, 8.26, 0x342023, .wood);
        for (0..5) |i| rect(arch, 0, 4.914, -0.561 - 1.69 * fl(i), 6.135, 0.221, 0.248, 0x5a3428, .wood);
        for (sides) |s| rect(arch, 2.469 * s, 4.754, -3.976, 0.442, 0.417, 8.168, beam, .beam);
        box(tr(-4.977, 4.708, 12.42), 2.23, 0.175, 0.163, beam, .wood);
        lantern(layout.backLights[2].scale(0.697), time);
        lantern(layout.backLights[3].scale(0.823), time);
        lantern(layout.backLights[4].scale(0.845), time);
    }
    cask(tr(-5.916, floor, 16.672), time, false);
    cask(tr(-3.904, floor, 16.723), time, true);
    rug(tr(1.51, floor + 0.012, 12.931), 8.113);
    if (inView(-8.78, 13.98, 3.46, 3.38)) snug(layout.snug, time);
}

fn farWall(g: *const r.Game) void {
    wall(tr((west + 8.12) * 0.5, 0, south).yaw(pi), 8.12 - west, 5);
    wall(tr(15.29, 0, south).yaw(pi), 6.42, 1);
    for (layout.southWindows) |p| lancet(p);
    for ([_]f32{ -5.57, 14.79 }, 0..) |x, i|
        pennant(tr(x, 1.74, 17.109).yaw(pi), i % 3);
    @import("entry.zig").door(g);
}

// Test the whole furnished wall against the four edges of the extended
// 1600 x 864 render area. A heading alone cannot tell which corner is visible.
fn inView(x: f32, z: f32, halfWidth: f32, halfDepth: f32) bool {
    const centre = d.v(x, 2.15, z) - d.scene.eye;
    const radius = d.v(halfWidth, 4.8, halfDepth);
    for (sides) |sign| {
        const horizontal = d.scene.front * d.s(800.0 / 360.0) + d.scene.right * d.s(sign * d.scene.focal);
        const vertical = d.scene.front * d.s(432.0 / 360.0) + d.scene.up * d.s(sign * d.scene.focal);
        for ([_]d.V{ horizontal, vertical }) |n| if (d.dot(centre, n) + d.dot(radius, @abs(n)) < 0) return false;
    }
    return true;
}

// Fade the chandelier before the moving lens reaches its candles.
pub fn overhead(time: f32) void {
    const rise = d.ease((5.45 - d.scene.eye[1]) / 1.20);
    const t = layout.wheel;
    const gap = d.scene.eye - t.p;
    const opacity = rise * d.ease((@sqrt(d.dot(gap, gap)) - 3.3) / 2.53);
    if (opacity == 0) return;
    const first = d.scene.out.count;
    wheel(t, time);
    if (opacity < 1) {
        const alpha: u32 = @intFromFloat(opacity * 255);
        for (d.scene.out.vertices[first..d.scene.out.count]) |*p| p.rgba = (p.rgba & 0xffffff) | (alpha << 24);
    }
}

pub fn room(g: *const r.Game) void {
    const time = g.clock;
    // Cut away the west arch if the tracking lens crosses it.
    const follow = switch (g.phase) {
        .aim, .rolling, .settle, .finish => true,
        .returning => g.leftFrom != .walk and g.time < 0.84,
        else => false,
    };
    const eyeX = d.scene.eye[0];
    const eyeZ = d.scene.eye[2];
    const behindArch = follow and eyeX < -3.42 and eyeZ > 11.56;
    boards();
    if (d.scene.eye[1] < 5.45) trusses();
    if (inView(midX, -9.8, hallWidth * 0.5 + 1, 6.9)) {
        wall(tr(midX, 0, north), hallWidth, 5);
        for (layout.northWindows) |p| lancet(p);
        backRoom(time);
        for (layout.suppers, 0..) |top, i| {
            if (inView(top.p[0], top.p[2], 3.25, 3.45)) supperTable(top, time, i == 0);
        }
    }
    if (inView(west + 1, midZ, 2.15, hallDepth * 0.5 + 1)) {
        const left = tr(west, 0, midZ).yaw(pi / 2);
        wall(left, hallDepth, 6);
        for (layout.westWindows) |p| lancet(p);
        ledger(tr(west + 0.778, 1.342, -1.72).yaw(pi / 2), time);
        for ([_]f32{ -9.85, 5.87, 14.5 }, 0..) |z, i| pennant(tr(west + 0.959, 1.911, z).yaw(pi / 2), i);
        for (0..2) |i| cask(tr(west + 1.797, floor, 6.08 + fl(i) * 1.454), time, i == 1);
    }
    if (inView(12.46, midZ, 7.1, hallDepth * 0.5 + 1)) {
        wall(tr(east, 0, midZ).yaw(-pi / 2), hallDepth, 6);
        for (layout.eastWindows) |p| lancet(p);
        taproom(time);
    }
    if (!behindArch and inView(-3.15, 14.51, 9.55, 3.01)) gallery(time);
    if (inView(midX, south - 0.85, hallWidth * 0.5 + 1, 1.46)) farWall(g);
}
