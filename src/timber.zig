// Each miniature is a single rigid body. The carvings, joints and woodcuts
// follow its local axes when it tips, with both bearing faces at the Jolt size.
const d = @import("draw.zig");
const bevel = @import("models.zig").bevel;
const T = d.T;
const V = d.V;
const v = d.v;
const fl = d.fl;
const sides = [_]f32{ -1, 1 };

const oak = 0xad622f;
const heart = 0x673120;
const cut = 0xe69a55;
const shadow = 0x3e2020;
const pine = 0x884429;
const brass = 0xc28a45;
const gold = 0xf2c16d;
const iron = 0x364051;
const blue = 0x127577;
const red = 0xa22c2b;

// All reliefs face local +Z. A single quad suffices for an inlay.
fn inlay(t: T, w: f32, h: f32, c: u32, mat: d.Mat) void {
    const a = t.x * d.s(w * 0.5);
    const b = t.y * d.s(h * 0.5);
    d.quad(t.p - a - b, t.p + a - b, t.p + a + b, t.p - a + b, c, mat);
}

fn diamond(t: T, radius: f32, c: u32, mat: d.Mat) void {
    const x = t.x * d.s(radius);
    const y = t.y * d.s(radius);
    d.quad(t.p - x, t.p - y, t.p + x, t.p + y, c, mat);
}

// Long, split fibres make the moving surface readable even at grazing angles.
fn grain(t: T, w: f32, h: f32, seed: usize) void {
    for (0..4) |i| {
        const k = seed * 17 + i;
        const left = (d.rand(k) * 0.58 - 0.98) * w;
        const right = (0.96 - d.rand(k + 5) * 0.78) * w;
        const y = (fl(i) - 1.5) * 0.415 * h;
        const rise = (d.rand(k + 27) - 0.5) * 0.21 * h;
        const tip = 0.5 * (left + right);
        const c: u32 = if (i == 1 or i == 3) cut else heart;
        const a = t.at(v(tip, y + rise - 0.055 * h, 0));
        const b = t.at(v(tip, y + rise + 0.055 * h, 0));
        d.quad(t.at(v(left, y, 0)), a, t.at(v(right, y + rise, 0)), b, c, .flat);
    }
}

fn endGrain(t: T, w: f32, h: f32) void {
    inlay(t, w * 2, h * 2, 0xce8347, .wood);
    for (0..3) |j| {
        const y = (fl(j) - 1.27) * h * 0.53;
        const bend = (0.26 - fl(j) * 0.044) * h;
        const a = t.at(v(-w, y, 0.001));
        const b = t.at(v(0, y + bend, 0.001));
        const c = t.at(v(w, y, 0.001));
        const offset = t.y * d.s(0.093 * h);
        d.quad(a, b, b + offset, a + offset, 0x8e4522, .flat);
        d.quad(b, c, c + offset, b + offset, 0x8e4522, .flat);
    }
    const tip = t.at(v(0.18 * w, -0.1 * h, 0.002));
    d.quad(t.at(v(0.21 * w, -h, 0.002)), t.at(v(0.41 * w, -h, 0.002)), tip, tip, shadow, .flat);
}

// Stepped octagonal cuts form the foot, narrowed shaft and flared capital.
// The bridge piers keep their full width and wear a pair of iron shoes.
fn course(t: T, h: V, y: f32, scale: f32) [8]V {
    const x = h[0] * scale;
    const z = h[2] * scale;
    const b = @min(x, z) * 0.22;
    const p = t.move(0, h[1] * y, 0);
    return .{
        p.at(v(b - x, 0, -z)), p.at(v(x - b, 0, -z)), p.at(v(x, 0, b - z)),  p.at(v(x, 0, z - b)),
        p.at(v(x - b, 0, z)),  p.at(v(b - x, 0, z)),  p.at(v(-x, 0, z - b)), p.at(v(-x, 0, b - z)),
    };
}

fn pier(t: T, h: V, id: usize, bridge: bool) void {
    const shaft: f32 = if (bridge) 0.932 else 0.831;
    const timber: u32 = if (bridge) pine else oak;
    const collar: u32 = if (bridge) iron else 0x774024;
    const height = [_]f32{ -0.88, -0.694, -0.54, 0.54, 0.694, 0.88, 1 };
    const radius = [_]f32{ 1, 1, shaft, shaft, 1, 1, 0.92 };
    const color = [_]u32{ heart, collar, cut, timber, heart, collar, cut };
    const base = course(t, h, -1, 0.92);
    var a = base;
    for (height, radius, color, 0..) |y, k, c, j| {
        const b = course(t, h, y, k);
        const mat: d.Mat = if (bridge and (j == 1 or j == 5)) .metal else .beam;
        for (0..8) |i| {
            const next = (i + 1) % 8;
            d.quad(a[i], b[i], b[next], a[next], c, mat);
        }
        a = b;
    }
    for ([_]usize{ 1, 3, 5 }) |i| {
        d.quad(base[0], base[i], base[i + 1], base[i + 2], heart, .wood);
        d.quad(a[0], a[i + 2], a[i + 1], a[i], oak, .wood);
    }
    for (0..4) |i| {
        const x = if (i % 2 == 0) h[0] else h[2];
        const z = if (i % 2 == 0) h[2] else h[0];
        const face = t.yaw(fl(i) * d.pi * 0.5).move(0, 0, z * shaft + 0.002);
        grain(face.roll(d.pi / 2), 0.51 * h[1], x * shaft * 0.71, id * 4 + i);
        if (bridge) {
            const brace = face.move(0, 0, 0.002);
            for (sides) |s| {
                const y = 0.40 * h[1] * s;
                const a0 = brace.at(v(-0.65 * x, -y, 0));
                const b0 = brace.at(v(0.65 * x, y, 0));
                const o = t.y * d.s(0.075 * h[1]);
                d.quad(a0 - o, b0 - o, b0 + o, a0 + o, brass, .brass);
            }
            diamond(brace.move(0, 0, 0.002), 0.215 * x, iron, .metal);
        } else {
            const slot = face.move(0, 0, 0.004);
            inlay(slot, x * 0.842, h[1], shadow, .wood);
            inlay(slot.move(0, 0, 0.002), x * 0.61, h[1] * 0.895, blue, .flat);
            diamond(slot.move(0, 0, 0.004), 0.279 * x, gold, .inlay);
        }
    }
}

// The load rests on flat seats. A shallow scallop between them is only
// 3 cm high at the centre, with a deeper arch carved into both aprons.
fn arch(t: T, h: V) void {
    const w = h[0] - 0.003;
    const z = h[2] - 0.009;
    const profile = [_]f32{ -1, -0.55, -0.4125, -0.275, -0.1375, 0, 0.1375, 0.275, 0.4125, 0.55, 1 };
    const rise = [_]f32{ 0, 0, 0.44, 0.75, 0.94, 1, 0.94, 0.75, 0.44, 0, 0 };
    var previous: [8]V = undefined;
    for (profile, rise, 0..) |ratio, lift, j| {
        const x = ratio * w;
        const low = lift * 0.030 - h[1];
        const top = h[1] - 0.007;
        const b = 0.019;
        const ring = [_]V{
            t.at(v(x, low + b, -z)), t.at(v(x, top - b, -z)), t.at(v(x, top, b - z)), t.at(v(x, top, z - b)),
            t.at(v(x, top - b, z)),  t.at(v(x, low + b, z)),  t.at(v(x, low, z - b)), t.at(v(x, low, b - z)),
        };
        if (j == 0 or j == profile.len - 1) {
            for ([_]usize{ 1, 3, 5 }) |i| {
                if (j == 0) d.quad(ring[0], ring[i + 2], ring[i + 1], ring[i], oak, .wood) else d.quad(ring[0], ring[i], ring[i + 1], ring[i + 2], oak, .wood);
            }
        }
        if (j != 0) {
            const c = [_]u32{ oak, cut, oak, cut, oak, heart, shadow, heart };
            for (c, 0..) |tint, i| {
                const next = (i + 1) % 8;
                d.quad(previous[i], previous[next], ring[next], ring[i], tint, .wood);
            }
        }
        previous = ring;
    }
    for (sides) |s| {
        const face = t.move(0, 0, s * (z + 0.001)).yaw(if (s > 0) 0 else d.pi);
        for (1..9) |i| {
            const x0 = profile[i] * w + 0.007;
            const x1 = profile[i + 1] * w - 0.007;
            const y0 = rise[i] * 0.082 - h[1] + 0.022;
            const y1 = rise[i + 1] * 0.082 - h[1] + 0.022;
            d.quad(face.at(v(x0, y0, 0)), face.at(v(x1, y1, 0)), face.at(v(x1, y1 + 0.074, 0)), face.at(v(x0, y0 + 0.074, 0)), if (i % 2 == 0) heart else 0x874023, .wood);
            d.quad(face.at(v(x0, y0, 0.001)), face.at(v(x1, y1, 0.001)), face.at(v(x1, y1 + 0.013, 0.001)), face.at(v(x0, y0 + 0.013, 0.001)), cut, .inlay);
        }
        const gem = face.move(0, 0.009, 0.003);
        diamond(gem, 0.079, brass, .brass);
        diamond(gem.move(0, 0, 0.002), 0.051, blue, .flat);
    }
}

// A through-strap wraps all four sides. Iron pegs sit flush, leaving no
// invisible step under a support stacked on top.
fn straps(t: T, h: V, offset: f32, width: f32) void {
    for (sides) |s| {
        const band = t.move(s * offset, 0.001, 0);
        d.box(band, width, h[1] * 2 - 0.002, h[2] * 2 - 0.01, iron, .metal);
        for (sides) |dir| {
            const plate = band.move(0, 0, dir * (h[2] - 0.004)).yaw(if (dir > 0) 0 else d.pi);
            diamond(plate, 0.316 * width, gold, .brass);
        }
    }
}

fn beam(t: T, h: V, id: usize, bridge: bool) void {
    const archway = !bridge and id == 2;
    const crown = !bridge and id == 5;
    const color: u32 = if (bridge) pine else if (id % 2 == 0) oak else 0x965028;
    if (archway) {
        arch(t, h);
    } else {
        bevel(t.move(0, -0.004, 0), 2 * h[0] - 0.006, 2 * h[1] - 0.008, 2 * h[2] - 0.018, 0.024, color, .wood);
    }
    for (sides) |s| {
        const end = t.move(s * (h[0] - 0.002), 0, 0).yaw(s * d.pi / 2);
        endGrain(end, h[2] - 0.044, h[1] - 0.037);
        if (!archway) {
            const face = t.move(0, 0, s * (h[2] - 0.008)).yaw(if (s > 0) 0 else d.pi);
            grain(face, h[0] - 0.026, h[1] - 0.031, id);
            if (crown or bridge) {
                const flag = face.move(0, 0, 0.002);
                inlay(flag, 1.32 * h[0], 1.02 * h[1], shadow, .flat);
                inlay(flag.move(0, 0, 0.001), 1.28 * h[0], 0.81 * h[1], if (bridge) red else blue, .cloth);
                for ([_]f32{ -0.41, 0, 0.41 }) |u| diamond(flag.move(h[0] * u, 0, 0.002), 0.312 * h[1], gold, .brass);
            }
        }
    }
    const top = t.move(0, h[1] - 0.006, 0).pitch(-d.pi / 2);
    grain(top, h[0] - 0.05, h[2] - 0.043, id + 17);
    if (archway or crown) {
        const seal = top.move(0, 0, 0.002);
        inlay(seal, h[0] * 1.10, 0.06, heart, .wood);
        inlay(seal.move(0, 0, 0.001), h[0] * 0.994, 0.022, brass, .inlay);
        diamond(seal.move(0, 0, 0.002), h[2] * 0.71, brass, .inlay);
        diamond(seal.move(0, 0, 0.003), h[2] * 0.587, blue, .flat);
        diamond(seal.move(0, 0, 0.004), h[2] * 0.282, gold, .inlay);
    }
    const offset = if (archway) h[0] * 0.676 else h[0] - 0.127;
    straps(t, h, offset, if (archway) 0.137 else 0.089);
}

// Notches along the parapet split the two watchtower caps into merlons.
fn parapet(t: T, h: V, id: usize) void {
    bevel(t.move(0, -0.029, 0), h[0] * 2, h[1] * 2 - 0.058, h[2] * 2 - 0.012, 0.025, oak, .wood);
    for (sides) |s| {
        const p = t.move(s * h[0] * 0.625, h[1] - 0.029, 0);
        d.box(p, h[0] * 0.596, 0.058, 2 * h[2] - 0.024, cut, .wood);
        const face = t.move(0, -0.023, s * (h[2] - 0.005)).yaw(if (s > 0) 0 else d.pi);
        grain(face, h[0] * 0.85, h[1] * 0.51, id);
        inlay(face.move(0, 0, 0.002), 0.084, 0.133, heart, .flat);
        inlay(face.move(0, 0, 0.004), 0.053, 0.109, blue, .flat);
    }
}

// Separate fitted crossboards and a pegged triangular truss read as a
// bridge in silhouette. All of them move with the same breakaway span.
fn span(t: T, h: V, id: usize) void {
    const panels: usize = if (id == 10) 7 else 10;
    const pitch = 2 * h[0] / fl(panels);
    const boards = [_]u32{ 0xb16a37, 0x9c4d29, 0xba6937, 0xa05830 };
    bevel(t.move(0, -0.025, 0), 2 * h[0] - 0.006, 2 * h[1] - 0.05, 2 * h[2] - 0.012, 0.014, heart, .wood);
    for (sides) |s| {
        const end = t.move(s * (h[0] - 0.002), -0.025, 0).yaw(s * d.pi / 2);
        endGrain(end, h[2] - 0.033, h[1] - 0.048);
    }
    for (0..panels) |i| {
        const x = (fl(i) + 0.5) * pitch - h[0];
        const board = t.move(x, h[1] - 0.027, 0);
        const length = 2 * h[2] - 0.035 * d.rand(i + id);
        d.box(board, pitch - 0.012, 0.046, length, boards[(i * 3 + id) % 4], .beam);
        const deck = t.move(x, h[1] - 0.003, 0).pitch(-d.pi / 2);
        grain(deck.roll(d.pi / 2), h[2] * 0.83, pitch * 0.415, i + id);
        inlay(deck.move(0.5 * pitch - 0.018, 0, 0.001), 0.011, length - 0.004, cut, .flat);
        for (sides) |s| {
            const pin = deck.move(0, s * (h[2] - 0.069), 0.002);
            diamond(pin, 0.036, iron, .metal);
            diamond(pin.move(0, 0, 0.001), 0.018, brass, .brass);
            const face = t.move(x, -0.025, s * (h[2] - 0.005)).yaw(if (s > 0) 0 else d.pi);
            const y = if (i % 2 == 0) 0.038 * s else -0.038 * s;
            const a = face.at(v(-0.5 * pitch, -y, 0));
            const b = face.at(v(0.5 * pitch, y, 0));
            const v0 = t.y * d.s(0.019);
            d.quad(a - v0, b - v0, b + v0, a + v0, 0xd78442, .wood);
            if (i + 1 < panels) {
                const joint = face.move(s * 0.5 * pitch, s * y, 0.002);
                diamond(joint, 0.031, iron, .metal);
                diamond(joint.move(0, 0, 0.002), 0.015, gold, .brass);
            }
        }
    }
}

pub fn draw(t: T, size: V, index: usize, table: usize) void {
    const half = size * d.s(0.5);
    switch (table) {
        0 => switch (index) {
            0, 1, 3, 4 => pier(t, half, index, false),
            10, 11 => parapet(t, half, index),
            else => beam(t, half, index, false),
        },
        1 => switch (index) {
            0, 1, 3 => pier(t, half, index, true),
            2, 4, 10 => span(t, half, index),
            else => beam(t, half, index, true),
        },
        else => unreachable,
    }
}
