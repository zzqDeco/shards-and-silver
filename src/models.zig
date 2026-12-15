const d = @import("draw.zig");
const r = @import("rules.zig");
const T = d.T;
const V = d.V;
const fl = d.fl;
const v = d.v;
const box = d.box;
const rect = d.rect;
const cyl = d.cyl;
const tube = d.tube;
const arc = d.arc;
const iron = 0x344057;
const brass = 0xbc7538;
const gold = 0xf4bc5e;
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

// Eight-sided section, beveled on both rims. Keep the outer dimensions
// equal to the Jolt box, including on every layer of the timber pile.
fn section(t: T, x: f32, y: f32, z: f32, b: f32) [8]V {
    return .{
        t.at(v(b - x, y, -z)), t.at(v(x - b, y, -z)), t.at(v(x, y, b - z)),  t.at(v(x, y, z - b)),
        t.at(v(x - b, y, z)),  t.at(v(b - x, y, z)),  t.at(v(-x, y, z - b)), t.at(v(-x, y, b - z)),
    };
}

pub fn bevel(t: T, w: f32, h: f32, l: f32, b: f32, c: u32, mat: d.Mat) void {
    const x = w * 0.5;
    const z = l * 0.5;
    const y = h * 0.5;
    const low = section(t, x, -y + b, z, b);
    const high = section(t, x, y - b, z, b);
    const base = section(t, x - b, -y, z - b, b * 0.41);
    const lid = section(t, x - b, y, z - b, b * 0.41);
    for (0..8) |i| {
        const j = (i + 1) % 8;
        d.quad(base[i], low[i], low[j], base[j], c, mat);
        d.quad(low[i], high[i], high[j], low[j], c, mat);
        d.quad(high[i], lid[i], lid[j], high[j], c, mat);
    }
    for ([_]usize{ 1, 3, 5 }) |i| {
        d.quad(base[0], base[i], base[i + 1], base[i + 2], c, mat);
        d.quad(lid[0], lid[i + 2], lid[i + 1], lid[i], c, mat);
    }
}

pub fn crest(t: T, id: usize) void {
    const enamel = [_]u32{ 0x094d50, 0x792228, 0x383078 };
    const main = r.colors[id];
    cyl(t, r.radius, 0.14, 32, iron, .metal);
    for (0..24) |i| {
        const knurl = t.yaw(d.tau * fl(i) / 24);
        rect(knurl, 0.399, 0, 0, 0.014, 0.081, 0.044, if (i % 3 == 0) main else brass, if (i % 3 == 0) .lit else .brass);
    }
    for (r.sides) |side| {
        const face = if (side > 0) t else t.pitch(d.pi);
        tube(face.move(0, 0.075, 0), r.radius, 0.373, 0.04, 32, 0xda9e49, .brass);
        arc(face.move(0, 0.096, 0), 0.357, 0.033, 32, main, .lit, 255, 0);
        cyl(face.move(0, 0.09, 0), 0.318, 0.016, 32, enamel[id], .flat);
        arc(face.move(0, 0.099, 0), 0.303, 0.011, 32, 0xf0cc80, .inlay, 255, 4);
        badge(face.move(0, 0.101, 0.012), id, 0.041, 0x251b27);
        badge(face.move(0, 0.106, 0), id, 0.041, 0xfff2bf);
        for (0..8) |i| {
            const stud = face.yaw(d.tau * fl(i) / 8).move(0.352, 0.096, 0);
            box(stud.yaw(0.785), 0.047, 0.015, 0.047, gold, .brass);
        }
    }
}

// Sculpt the denomination into both dies so a flipped coin is legible.
const numeral = [3][7]u8{
    .{ 4, 12, 20, 4, 4, 4, 31 },
    .{ 14, 17, 1, 2, 4, 8, 31 },
    .{ 30, 1, 1, 14, 1, 1, 30 },
};
pub fn coin(t: T, value: usize) void {
    cyl(t, 0.279, 0.096, 24, 0x27364f, .metal);
    // Groups of I, II or III on the edge are visible below the coin's face.
    for (0..6) |i| {
        const panel = t.yaw(d.tau * fl(i) / 6);
        for (0..value) |j| {
            const tick = panel.yaw((fl(j) - fl(value - 1) * 0.5) * 0.235);
            rect(tick, 0.278, 0, 0, 0.012, 0.078, 0.032, 0xc7d3e2, .silver);
        }
        box(panel.yaw(d.pi / 6).move(0.278, 0, 0).pitch(d.pi / 4), 0.01, 0.025, 0.025, gold, .inlay);
    }
    for (r.sides) |side| {
        const die = if (side > 0) t else t.pitch(d.pi);
        tube(die.move(0, 0.055, 0), 0.282, 0.258, 0.021, 24, 0x98a7bc, .silver);
        arc(die.move(0, 0.066, 0), 0.246, 0.018, 24, 0x425270, .flat, 255, 0);
        arc(die.move(0, 0.067, 0), 0.215, 0.013, 20, 0xf9dba2, .inlay, 255, 4);
        for (numeral[value - 1], 0..) |row, j| {
            for (0..5) |i| {
                if (row & (@as(u8, 16) >> @intCast(i)) == 0) continue;
                const digit = die.move((fl(i) - 2) * 0.041, 0.068, (fl(j) - 3) * 0.041);
                box(digit, 0.042, 0.01, 0.042, 0x192338, .flat);
            }
        }
    }
}

pub fn mug(t: T) void {
    const stave = [4]u32{ 0xa75a2b, 0x854324, 0x934822, 0xb26433 };
    // Outside and inside walls are separate so the lip reads even at eye level.
    cyl(t.move(0, -0.105, 0), 0.351, 0.76, 16, 0x361c1c, .wood);
    for (0..16) |i| {
        const a = t.yaw(d.tau * fl(i) / 16);
        rect(a, 0.347, -0.014, 0, 0.045, 0.9, 0.134, stave[i % 4], .beam);
        rect(a, 0.326, 0.397, 0, 0.032, 0.12, 0.134, 0x733319, .beam);
        if (i % 2 == 0) rect(a, 0.372, 0, -0.031, 0.006, 0.29, 0.012, 0xd48546, .beam);
    }
    for ([_]f32{ -0.434, -0.273, 0.27 }) |y| {
        cyl(t.move(0, y, 0), 0.392, 0.084, 16, 0x4a4b54, .metal);
        cyl(t.move(0, y + 0.034, 0), 0.394, 0.014, 16, 0xcb9a60, .brass);
        for (0..6) |i| {
            const hoop = t.yaw(d.tau * fl(i) / 6);
            rect(hoop, 0.386, y, 0, 0.024, 0.033, 0.036, brass, .brass);
        }
    }
    // A continuous open brass rim with two different bevel profiles.
    const lip = t.move(0, 0.484, 0);
    arc(lip, 0.374, 0.049, 16, 0xe4bc79, .brass, 255, 0);
    for (0..16) |i| {
        const a = t.dir(d.circle(d.tau * fl(i) / 16));
        const b = t.dir(d.circle(d.tau * fl(i + 1) / 16));
        const top = lip.p;
        const bottom = t.move(0, 0.417, 0).p;
        d.quad(bottom + a * d.s(0.392), top + a * d.s(0.374), top + b * d.s(0.374), bottom + b * d.s(0.392), 0xbd8240, .brass);
        d.quad(bottom + b * d.s(0.311), top + b * d.s(0.325), top + a * d.s(0.325), bottom + a * d.s(0.311), 0x925023, .brass);
    }
    cyl(t.move(0, 0.346, 0), 0.33, 0.112, 16, 0x793315, .flat);
    cyl(t.move(0, 0.415, 0), 0.318, 0.032, 16, 0xcb641c, .wax);
    // Uneven clusters leave the amber surface visible between the bubbles.
    for (0..28) |i| {
        const a = t.yaw(d.tau * (fl(i) + d.rand(i + 61)) / 28);
        const size = 0.034 + 0.078 * d.rand(i);
        const height = 0.018 + 0.053 * d.rand(i + 7);
        const bubble = a.move(0.319 - size - 0.057 * d.rand(i + 23), 0.417 + height * 0.5, 0);
        cyl(bubble, size, height, 7, if (i % 4 == 0) 0xffcd7b else 0xffe5a5, .foam);
        if (i % 3 == 0) rect(bubble, 0, height * 0.5, 0.015, 0.034, 0.009, 0.029, 0xfff0be, .foam);
    }
    for (0..9) |i| {
        const a = t.yaw(d.tau * d.rand(i + 37));
        rect(a, d.rand(i + 11) * 0.145, 0.431, 0, 0.026 + 0.055 * d.rand(i + 31), 0.048, 0.045, 0xffdd81, .foam);
    }
    const froth = t.yaw(-1.985);
    rect(froth, 0.347, 0.477, 0, 0.119, 0.039, 0.076, 0xffe3a4, .foam);
    rect(froth, 0.39, 0.41, 0, 0.034, 0.131, 0.046, 0xffd699, .foam);
    rect(froth, 0.387, 0.443, 0.047, 0.036, 0.064, 0.038, 0xffebb2, .foam);
    // Stamped brewery seal visible on either side of the tankard.
    for (r.sides) |side| {
        const seal = t.move(0, 0, side * 0.367).pitch(side * d.pi / 2);
        cyl(seal, 0.146, 0.028, 8, brass, .brass);
        cyl(seal.move(0, 0.015, 0), 0.117, 0.007, 8, 0x5b3023, .leather);
        const stamp = seal.move(0, 0.022, 0);
        box(stamp.yaw(d.pi / 4), 0.083, 0.011, 0.083, 0xf2b95b, .brass);
        for (r.sides) |i| rect(stamp, 0, 0, i * 0.069, 0.019, 0.008, 0.04, 0xf2b95b, .brass);
    }
    // Leather-wrapped D handle and paired cast lugs.
    for (r.sides) |side| {
        rect(t, 0.426, side * 0.269, 0, 0.109, 0.127, 0.125, 0xb6743c, .brass);
        box(t.move(0.496, side * 0.22, 0).roll(-side * 0.75), 0.176, 0.079, 0.082, brass, .brass);
    }
    bevel(t.move(0.552, 0, 0), 0.082, 0.397, 0.094, 0.017, 0x5c3023, .leather);
    for ([_]f32{ -0.15, 0.15 }) |y| rect(t, 0.55, y, 0, 0.096, 0.044, 0.101, 0xc58642, .brass);
}

// Broken facets at the foot fill the low, fixed collision volume. Their outer
// edges follow the long axis of the box, splitting the oak at each end.
fn splinters(t: T, len: f32) void {
    const foot = t.move(0, -t.p[1], 0);
    for (r.sides) |side| {
        const end = (if (side > 0) foot else foot.yaw(d.pi)).move(len / 2, 0, 0);
        for ([_]f32{ -0.91, 0.219, 1.21 }, 0..) |angle, j| {
            const split = end.yaw(angle * side);
            const tip = split.at(v(0.38 - fl(j) * 0.093, 0.005, 0.034));
            d.quad(split.at(v(-0.17, 0.005, 0.056)), tip, tip, split.at(v(-0.17, 0.005, -0.052)), 0x35191b, .wood);
            box(split.move(0.024, 0.028, -0.015).roll(0.39), 0.174, 0.045, 0.044, 0xe19d54, .wood);
        }
    }
    // The blow has lifted the board into sharp, uneven teeth around the fragments.
    const edges = [_][3]f32{
        .{ -0.51, 0.004, 0.0 },   .{ -0.46, 0.14, 0.126 },
        .{ -0.38, 0.045, 0.159 }, .{ -0.247, 0.126, 0.149 },
        .{ -0.159, 0.049, 0.15 }, .{ 0.025, 0.197, 0.16 },
        .{ 0.061, 0.033, 0.119 }, .{ 0.213, 0.144, 0.159 },
        .{ 0.311, 0.059, 0.149 }, .{ 0.49, 0.148, 0.13 },
        .{ 0.5, 0.004, 0.0 },
    };
    for (r.sides) |side| {
        var last: [4]V = undefined;
        for (edges, 0..) |p, i| {
            const x = len * p[0];
            const face = [_]V{
                foot.at(v(x, -0.005, side * p[2])),
                foot.at(v(x, 0.59 * p[1], side * p[2])),
                foot.at(v(x, 0.8 * p[1], side * p[2] * 0.62)),
                foot.at(v(x - p[2] * 0.4 * @sin(fl(i)), p[1], 0)),
            };
            if (i > 0) strip(&last, &face, side, &.{ 0x50271f, 0xd99852, 0x95512b }, .wood);
            last = face;
        }
    }
    // Tilted metal shards wedged into the wood, with separate split faces.
    for ([_][3]f32{ .{ -0.45, 0.196, 0.29 }, .{ -0.093, 0.145, -0.08 }, .{ 0.14, 0.224, -0.42 }, .{ 0.34, 0.171, 0.32 } }) |chip| {
        const p = foot.move(chip[0] * len, 0, 0).yaw(chip[2]);
        const a = p.at(v(-0.09, 0, 0.092));
        const b = p.at(v(-0.118, 0, -0.096));
        const c = p.at(v(0.083, 0, -0.122));
        const e = p.at(v(0.102, 0, 0.119));
        const tip = p.at(v(0.108, chip[1], -0.016));
        const ridge = p.at(v(-0.07, chip[1] * 0.84, 0.057));
        d.quad(a, e, tip, ridge, 0x4a587c, .metal);
        d.quad(e, c, tip, tip, 0xacbbcf, .silver);
        d.quad(c, b, ridge, tip, 0x99acce, .silver);
        d.quad(b, a, ridge, ridge, 0x384764, .metal);
    }
}

fn strip(last: []const V, next: []const V, side: f32, colors: []const u32, mat: d.Mat) void {
    const a = if (side > 0) last else next;
    const b = if (side > 0) next else last;
    for (colors, 0..) |c, j| d.quad(a[j], b[j], b[j + 1], a[j + 1], c, mat);
}

// The relic has a raised ridge and asymmetric missing chunks on both edges.
fn bladeFaces(blade: T) void {
    const notches = [_][3]f32{
        .{ -0.08, -0.131, 0.099 }, .{ 0.151, -0.18, 0.178 },
        .{ 0.237, -0.074, 0.183 }, .{ 0.24, -0.182, 0.18 },
        .{ 0.391, -0.191, 0.185 }, .{ 0.402, -0.181, 0.092 },
        .{ 0.47, -0.199, 0.177 },  .{ 0.59, -0.206, 0.209 },
        .{ 0.629, -0.144, 0.196 }, .{ 0.694, -0.212, 0.208 },
        .{ 0.828, -0.214, 0.211 },
    };
    for (r.sides) |side| {
        var last: [5]V = undefined;
        for (notches, 0..) |slice, i| {
            const x = slice[0];
            const face = [_]V{
                blade.at(v(x, slice[1], 0)),
                blade.at(v(x, slice[1] * 0.67, side * 0.054)),
                blade.at(v(x, 0, side * 0.077)),
                blade.at(v(x, slice[2] * 0.67, side * 0.054)),
                blade.at(v(x, slice[2], 0)),
            };
            if (i > 0) strip(&last, &face, side, &.{ 0xbbc8da, 0x455476, 0x7182a7, 0xd1d8e0 }, .silver);
            last = face;
        }
    }
}

pub fn shard(t: T, len: f32) void {
    const axis = if (len < 1.6) t.yaw(d.pi) else t;
    splinters(axis, len);
    const blade = axis.move(-len * 0.325, -t.p[1], 0).roll(0.697).pitch(-0.966);
    bladeFaces(blade);
    for (r.sides) |side| {
        const face = if (side > 0) blade else blade.pitch(d.pi);
        rect(face, 0.543, 0, 0.076, 0.522, 0.043, 0.009, 0x263655, .flat);
        rect(face, 0.681, 0, 0.081, 0.156, 0.016, 0.007, 0x7be6de, .lit);
        box(face.move(0.544, 0, 0.08).roll(0.785), 0.055, 0.055, 0.009, 0xb9ede2, .lit);
        box(face.move(0.334, 0.03, 0.07).roll(-0.62), 0.139, 0.015, 0.013, 0x29375b, .metal);
        const wing = blade.move(0.855, side * 0.248, 0).roll(-side * 0.388);
        bevel(wing, 0.127, 0.389, 0.141, 0.023, 0xc59047, .brass);
        box(wing, 0.04, 0.348, 0.145, 0x73432c, .metal);
        bevel(blade.move(0.947, side * 0.429, 0), 0.144, 0.118, 0.161, 0.026, 0xe8b561, .brass);
    }
    bevel(blade.move(0.825, 0, 0), 0.136, 0.362, 0.189, 0.037, 0xd69e53, .brass);
    const gem = blade.move(0.826, 0, 0).roll(d.pi / 4);
    box(gem, 0.162, 0.162, 0.211, 0x2d4554, .metal);
    box(gem, 0.102, 0.102, 0.223, 0x41c9c0, .lit);
    const grip = blade.move(1.114, 0, 0).roll(-d.pi / 2);
    cyl(grip, 0.063, 0.452, 8, 0x54242b, .leather);
    for (0..5) |i| cyl(grip.move(0, fl(i) * 0.079 - 0.155, 0), 0.069, 0.019, 8, 0xbc7a45, .brass);
    const pommel = blade.move(1.35, 0, 0).roll(d.pi / 4);
    bevel(pommel, 0.194, 0.194, 0.14, 0.041, 0xe2a658, .brass);
    box(pommel, 0.1, 0.1, 0.153, 0x354264, .metal);
}

fn endGrain(end: T, id: usize) void {
    const face = end.yaw(fl(id % 4) * d.pi / 2);
    const tones = [_]u32{ 0xc47939, 0xc07a42, 0xe19755, 0xc77631, 0xb76632 };
    box(face, 0.266, 0.002, 0.273, tones[id % tones.len], .wood);

    // Off-centre growth rings showing only the part cut through by the saw.
    const center = d.rand(id * 73) * 0.184 - 0.092;
    const curve = 0.64 + d.rand(id * 17) * 0.71;
    for (0..5) |i| {
        const x = fl(i) * 0.047 - 0.106;
        var last: V = undefined;
        for (0..7) |k| {
            const z = (fl(k) - 3) * 0.043;
            const offset = z - center;
            const p = v(x + curve * offset * offset, 0.002, z);
            if (k != 0 and p[0] < 0.12 and last[0] < 0.12) {
                const w = v(if (i == 1) 0.014 else 0.009, 0, 0);
                d.quad(face.at(last), face.at(p), face.at(p + w), face.at(last + w), if (i == 2) 0xe6a35b else 0x9b5529, .wood);
            }
            last = p;
        }
    }
    const crack = face.move(center * 0.65, 0.004, -0.131);
    const tip = crack.at(v(-0.026, 0, 0.059 + 0.08 * d.rand(id + 49)));
    d.quad(crack.at(v(-0.016, 0, 0)), tip, tip, crack.at(v(0.011, 0, 0)), 0x6a3420, .wood);
}

pub fn log(t: T, id: usize) void {
    const grain = [4]u32{ 0xb36831, 0x9b512a, 0xb76432, 0xa7582a };
    const heart = d.rand(7 * id) - 0.5;
    const direction = d.rand(id + 73);
    bevel(t, 0.88, 0.32, 0.335, 0.026, grain[id % 4], .wood);
    for (r.sides, 0..) |side, i| {
        endGrain(t.move(side * 0.44, 0, 0).roll(-side * d.pi / 2), 2 * id + i);
        for ([_]T{ t.move(0, 0, side * 0.1675), t.move(0, side * 0.16, 0).pitch(d.pi / 2) }) |face| {
            rect(face, 0.25 * heart, 0.057 * side, 0, 0.409, 0.015, 0.002, 0x7a3f25, .wood);
            rect(face, 0.071, -0.094 * side, 0, 0.326 + direction * 0.26, 0.012, 0.002, 0xd48c48, .wood);
            rect(face, 0.187 * side, 0.078 * side, 0, 0.202, 0.016, 0.002, 0x8d4324, .wood);
        }
    }
}

pub fn candle(t: T, time: f32, k: f32) void {
    tube(t, 0.161, 0.234, 0.065, 10, brass, .brass);
    arc(t.move(0, 0.035, 0), 0.234, 0.023, 10, gold, .brass, 255, 0);
    cyl(t.move(0, 0.049, 0), 0.168, 0.038, 9, 0xd8874b, .wax);
    cyl(t.move(0, 0.272, 0), 0.113, 0.49, 10, 0xeebc74, .wax);
    for (0..5) |i| {
        const drip = t.yaw(1.24 * fl(i) + k);
        const h = 0.051 + 0.198 * d.rand(i);
        rect(drip, 0.103, 0.528 - h * 0.5, 0, 0.049, h, 0.069, 0xffdfa1, .wax);
    }
    const flame = t.move(0.023 * @sin(9 * time + k), 0.625, 0).roll(0.07 * @sin(time * 5 + k));
    rect(flame, 0, -0.116, 0, 0.02, 0.08, 0.024, 0x55231c, .flat);
    box(flame, 0.117, 0.214, 0.126, 0xff9324, .ember);
    rect(flame, 0, 0.126, 0, 0.06, 0.09, 0.065, 0xffbc39, .lit);
    rect(flame, 0, -0.04, 0.044, 0.075, 0.134, 0.079, 0xfff6ab, .lit);
    if (@sin(3 * time + k) > 0) rect(flame, 0.05, 0.29 + 0.12 * @sin(3 * time + k), 0, 0.032, 0.04, 0.03, 0xffc245, .lit);
}
pub fn lamp(t: T, time: f32) void {
    for (0..8) |i| {
        var link = t.move(0, 1.05 + fl(i) * 0.24, 0).yaw(fl(i % 2) * d.pi / 2).pitch(d.pi / 2);
        link.x *= d.s(0.61);
        arc(link, 0.161, 0.042, 8, iron, .metal, 255, 0);
    }
    const swing = t.roll(0.025 * @sin(time * 1.6));
    cyl(swing.move(0, 0.872, 0), 0.109, 0.154, 6, brass, .brass);
    tube(swing.move(0, 0.626, 0), 0.49, 0.177, 0.425, 6, iron, .metal);
    cyl(swing.move(0, 0.42, 0), 0.487, 0.06, 6, gold, .metal);
    cyl(swing, 0.336, 0.83, 6, 0xffa545, .ember);
    cyl(swing.move(0, 0.026, 0), 0.348, 0.55, 6, 0xffdc77, .ember);
    for (0..6) |i| {
        const post = swing.yaw(fl(i) * d.tau / 6);
        rect(post, 0.348, 0, 0, 0.076, 0.91, 0.079, brass, .brass);
        box(post.move(0.365, -0.253, 0).pitch(d.pi / 4), 0.066, 0.173, 0.173, iron, .metal);
    }
    cyl(swing.move(0, -0.449, 0), 0.435, 0.117, 6, iron, .metal);
    tube(swing.move(0, -0.6, 0), 0.09, 0.34, 0.21, 6, brass, .brass);
}
pub fn barrel(t: T) void {
    const wood = [5]u32{ 0x79371f, 0x9a4e2c, 0x854224, 0xad5b2c, 0x8d4327 };
    for (0..12) |i| {
        const stave = t.yaw(d.tau * (fl(i) + 0.5) / 12);
        for (r.sides) |side| {
            const half = stave.move(0.616, 0.86 + side * 0.43, 0).roll(side * 0.115);
            const end = half.at(v(0, side * 0.43, 0));
            const mid = half.at(v(0, -side * 0.43, 0));
            const narrow = half.z * d.s(0.152 * side);
            const wide = half.z * d.s(0.179 * side);
            d.quad(mid - wide, end - narrow, end + narrow, mid + wide, wood[i % 5], .beam);
        }
    }
    cyl(t.move(0, 1.699, 0), 0.588, 0.042, 12, 0x96532a, .wood);
    arc(t.move(0, 1.722, 0), 0.587, 0.064, 12, 0x52251c, .wood, 255, 0);
    for ([_]f32{ 0.11, 0.463, 1.26, 1.63 }) |h| {
        const radius: f32 = if (h < 0.2 or h > 1.4) 0.624 else 0.667;
        const hoop = t.move(0, h, 0);
        cyl(hoop, radius, 0.086, 12, iron, .metal);
        for (0..6) |i| rect(hoop.yaw(fl(i) * d.tau / 6), radius, 0, 0, 0.022, 0.042, 0.042, brass, .brass);
    }
}
