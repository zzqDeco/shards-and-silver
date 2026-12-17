const shapes = @import("shapes.zig");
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
pub const emblems = [r.maxPlayers][11]u16{
    .{ 0b10000000001, 0b10100000101, 0b01100100110, 0b00110101100, 0b00011111000, 0b11011111011, 0b01111111110, 0b00010101000, 0b00001110000, 0b00001110000, 0b00000100000 },
    .{ 0b10000000001, 0b11100000111, 0b11110101111, 0b01111111110, 0b00111111100, 0b11011111011, 0b01101110110, 0b00001110000, 0b00011011000, 0b00110001100, 0b00000100000 },
    .{ 0b00001110000, 0b00011111000, 0b00110111111, 0b00111110000, 0b01111110000, 0b01111111000, 0b11101111000, 0b11011110000, 0b10111100000, 0b00110110000, 0b01100011000 },
    .{ 0b10000000001, 0b11000000011, 0b11111111111, 0b01111111110, 0b01001110010, 0b00111111100, 0b00011011000, 0b00001110000, 0b00000100000, 0b00001110000, 0b00000100000 },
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

pub fn crest(body: T, id: usize) void {
    const dieRadius = 0.405;
    var t = body;
    t.x *= d.s(r.radius / dieRadius);
    t.z *= d.s(r.radius / dieRadius);
    const enamel = [_]u32{ 0x094d50, 0x792228, 0x383078, 0x83531a };
    const main = r.colors[id];
    cyl(t, dieRadius, 0.14, 32, iron, .metal);
    for (0..24) |i| {
        const knurl = t.yaw(d.tau * fl(i) / 24);
        rect(knurl, 0.399, 0, 0, 0.014, 0.081, 0.044, if (i % 3 == 0) main else brass, if (i % 3 == 0) .lit else .brass);
    }
    for (r.sides) |side| {
        const face = if (side > 0) t else t.pitch(d.pi);
        tube(face.move(0, 0.075, 0), dieRadius, 0.373, 0.04, 32, 0xda9e49, .brass);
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

// The mint uses the same radius and denomination as the table layout.
// Only the diameter changes. Both faces finish exactly 0.066 from the centre.
pub fn coin(t: T, index: usize) void {
    const radius = r.coinRadii[index];
    const value = r.coinValues[index];
    const large = value == 3;
    const steps: usize = if (large) 32 else 24;
    const silver = 0xaebfd2;
    const blue = 0x243652;
    const border: u32 = if (large) 0xe7b064 else 0x627ea5;
    cyl(t, radius - 0.004, 0.09, steps, blue, .metal);

    // An I or III in each dark panel remains legible from the seated eye.
    const panels = steps / 4;
    for (0..panels) |i| {
        const panel = t.yaw(d.tau * fl(i) / fl(panels));
        for (0..value) |j| {
            const a = (fl(j) - fl(value - 1) * 0.5) * 0.061 / radius;
            rect(panel.yaw(a), radius - 0.006, 0, 0, 0.01, 0.071, 0.034, 0xc8d5ef, .silver);
        }
        const stud = panel.yaw(d.pi / fl(panels)).move(radius - 0.006, 0, 0);
        box(stud.pitch(d.pi / 4), 0.01, 0.032, 0.032, border, .inlay);
    }

    // A stepped serif and heavy inked strokes hold up when reduced to a
    // handful of pixels. The triple crown has a second gilt rim and rivets.
    const one = [_]u8{ 12, 28, 60, 12, 12, 12, 63 };
    const three = [_]u8{ 62, 3, 3, 30, 3, 3, 62 };
    const unit = radius * 0.159;
    for ([_]T{ t, t.pitch(d.pi) }) |die| {
        tube(die.move(0, 0.049, 0), radius, radius * 0.925, 0.019, steps, silver, .silver);
        const face = die.move(0, 0.059, 0);
        arc(face, radius * 0.899, radius * 0.094, steps, blue, .flat, 255, 0);
        arc(face.move(0, 0.001, 0), radius * 0.87, radius * 0.048, steps, border, .inlay, 255, 4);
        if (large) {
            arc(face, radius * 0.785, radius * 0.02, steps, 0xaf733b, .brass, 255, 0);
            for (0..8) |i| {
                const jewel = face.yaw((fl(i) + 0.125) * d.pi / 4).move(radius * 0.856, 0.003, 0);
                box(jewel.yaw(d.pi / 4), 0.032, 0.007, 0.032, 0xffdb79, .brass);
            }
        }
        for (if (large) three else one, 0..) |row, j| {
            for (0..6) |i| {
                if (row & (@as(u8, 32) >> @intCast(i)) == 0) continue;
                rect(face, (fl(i) - 2.5) * unit, 0.001, (fl(j) - 3) * unit, unit, 0.012, unit, 0x11192c, .flat);
            }
        }
    }
}

// Small open pixel rings swell from the head and pop into a pair of glints.
// They stay attached to the ale, and never float off a fallen tankard.
fn fizz(t: T) void {
    if (t.y[1] < 0.51) return;
    const time = d.scene.out.camera.eye[3];
    for (0..8) |i| {
        const k = d.rand(i + 191);
        const u = @mod(time * (0.78 + k * 0.61) + fl(i) * 0.377 + t.p[0] * 0.23, 1);
        if (u > 0.87) continue;
        const drift = 0.028 * @sin(fl(i) + u * 7);
        const origin = t.move(0.43 * (k - 0.5) + drift, 0.457 + u * (0.22 + d.rand(i + 9) * 0.24), 0.36 * (d.rand(i + 72) - 0.5)).p;
        const size = (0.008 + 0.007 * d.rand(i + 91)) * @min(1, 0.43 + u * 3);
        const puff = (T{ .p = origin, .x = d.scene.right, .y = d.scene.up, .z = -d.scene.front }).scale(size);
        if (u > 0.71) {
            for (r.sides) |s| rect(puff, s * (2.3 + (u - 0.71) * 14), s * 1.7, 0, 1.3, 1.3, 1, 0xffe2a1, .lit);
        } else {
            for (r.sides) |s| {
                const col: u32 = if (s > 0) 0xfffae2 else 0xffc35b;
                rect(puff, 0, 2 * s, 0, 3, 1, 1, col, .lit);
                rect(puff, -2 * s, 0, 0, 1, 3, 1, col, .lit);
            }
        }
    }
}
pub fn mug(t: T) void {
    tankard(t, 1);
}

// Keep the stave, handle and brasswork fixed while the ale and head rise.
pub fn tankard(t: T, level: f32) void {
    const ale = t.move(0, -0.771 * (1 - level), 0);
    if (level > 0.68) fizz(ale);
    const stave = [4]u32{ 0xa75a2b, 0x854324, 0x934822, 0xb26433 };
    // Outside and inside walls are separate so the lip reads even at eye level.
    const base = 0.09 + level * 0.67;
    cyl(t.move(0, -shapes.cupBase + base * 0.5, 0), 0.351, base, 16, 0x361c1c, .wood);
    for (0..16) |i| {
        const a = t.yaw(d.tau * fl(i) / 16);
        rect(a, 0.347, -0.014, 0, 0.045, 0.9, 0.134, stave[i % 4], .beam);
        rect(a, 0.326, 0.397, 0, 0.032, 0.12, 0.134, 0x733319, .beam);
        if (i % 2 == 0) rect(a, 0.372, 0, -0.031, 0.006, 0.29, 0.012, 0xd48546, .beam);
    }
    for ([_]f32{ -0.434, -0.273, 0.27 }) |y| {
        cyl(t.move(0, y, 0), shapes.cupRadius, 0.084, 16, 0x4a4b54, .metal);
        cyl(t.move(0, y + 0.034, 0), 0.394, 0.014, 16, 0xcb9a60, .brass);
        for (0..6) |i| {
            const hoop = t.yaw(d.tau * fl(i) / 6);
            rect(hoop, 0.386, y, 0, 0.024, 0.033, 0.036, brass, .brass);
        }
    }
    // A continuous open brass rim with two different bevel profiles.
    const lip = t.move(0, shapes.cupBase, 0);
    arc(lip, 0.374, 0.049, 16, 0xe4bc79, .brass, 255, 0);
    for (0..16) |i| {
        const a = t.dir(d.circle(d.tau * fl(i) / 16));
        const b = t.dir(d.circle(d.tau * fl(i + 1) / 16));
        const top = lip.p;
        const bottom = t.move(0, 0.417, 0).p;
        d.quad(bottom + a * d.s(shapes.cupRadius), top + a * d.s(0.374), top + b * d.s(0.374), bottom + b * d.s(shapes.cupRadius), 0xbd8240, .brass);
        d.quad(bottom + b * d.s(0.311), top + b * d.s(0.325), top + a * d.s(0.325), bottom + a * d.s(0.311), 0x925023, .brass);
    }
    if (level > 0) head(ale, level);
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
    for (shapes.cup[1..], 0..) |part, i| {
        const size = part.half * d.s(2);
        const a = part.at(t);
        if (i == 0) bevel(a, size[0], size[1], size[2], 0.017, 0x5c3023, .leather) else box(a, size[0], size[1], size[2], if (i % 2 == 1) 0xb6743c else brass, .brass);
    }
    for ([_]f32{ -0.15, 0.15 }) |y| rect(t, shapes.grip, y, 0, 0.096, 0.044, 0.101, 0xc58642, .brass);
}

fn head(ale: T, level: f32) void {
    cyl(ale.move(0, 0.346, 0), 0.33, 0.112, 16, 0x793315, .flat);
    cyl(ale.move(0, 0.415, 0), 0.318, 0.032, 16, 0xcb641c, .wax);
    // Uneven clusters leave the amber surface visible between the bubbles.
    for (0..28) |i| {
        const a = ale.yaw(d.tau * (fl(i) + d.rand(i + 61)) / 28);
        const size = 0.034 + 0.078 * d.rand(i);
        const height = 0.018 + 0.053 * d.rand(i + 7);
        const bubble = a.move(0.319 - size - 0.057 * d.rand(i + 23), 0.417 + height * 0.5, 0);
        cyl(bubble, size, height, 7, if (i % 4 == 0) 0xffcd7b else 0xffe5a5, .foam);
        if (i % 3 == 0) rect(bubble, 0, height * 0.5, 0.015, 0.034, 0.009, 0.029, 0xfff0be, .foam);
    }
    for (0..9) |i| {
        const a = ale.yaw(d.tau * d.rand(i + 37));
        rect(a, d.rand(i + 11) * 0.145, 0.431, 0, 0.026 + 0.055 * d.rand(i + 31), 0.048, 0.045, 0xffdd81, .foam);
    }
    if (level < 0.96) return;
    const froth = ale.yaw(-1.985);
    rect(froth, 0.347, 0.477, 0, 0.119, 0.039, 0.076, 0xffe3a4, .foam);
    rect(froth, 0.39, 0.41, 0, 0.034, 0.131, 0.046, 0xffd699, .foam);
    rect(froth, 0.387, 0.443, 0.047, 0.036, 0.064, 0.038, 0xffebb2, .foam);
}

pub const shard = @import("relic.zig").draw;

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
    const phase = t.p[0] * 0.46 + t.p[2];
    const swing = t.move(0, 0.94, 0).roll(0.028 * @sin(time * 1.6 + phase)).move(0, -0.94, 0);
    cyl(swing.move(0, 0.872, 0), 0.109, 0.154, 6, brass, .brass);
    tube(swing.move(0, 0.626, 0), 0.49, 0.177, 0.425, 6, iron, .metal);
    cyl(swing.move(0, 0.42, 0), 0.487, 0.06, 6, gold, .metal);
    cyl(swing, 0.336, 0.83, 6, 0xffa545, .ember);
    const light = 0.51 + 0.043 * @sin(time * 4.1 + phase) + 0.021 * @sin(time * 7.4);
    cyl(swing.move(0, 0.026, 0), 0.348, light, 6, 0xffdc77, .ember);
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
