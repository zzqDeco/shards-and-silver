// Bone tiles in local board units. The patterned back is the only surface
// available for opponents' concealed tiles and the face-down wall.
const d = @import("draw.zig");
const T = d.T;
const fl = d.fl;
pub const width: f32 = 0.488;
pub const length: f32 = 0.664;
pub const depth: f32 = 0.231;
pub const step: f32 = width + 0.03;
const ivory = 0xffefd1;
const cinnabar = 0xb22924;
const blue = 0x1d4373;
const jade = 0x126442;
const soot = 0x181625;

pub fn panel(t: T, w: f32, h: f32, color: u32, mat: d.Mat) void {
    const u = t.x * d.s(w / 2);
    const v = t.z * d.s(h / 2);
    d.quad(t.p - u + v, t.p + u + v, t.p + u - v, t.p - u - v, color, mat);
}

fn paint(t: T, x: f32, z: f32, w: f32, h: f32, c: u32) void {
    panel(t.move(x, 0, z), w, h, c, .ink);
}

// The smaller numerals share the face with a vermilion 萬 stamp.
const ranks = [_][7]u8{
    .{ 0, 0, 0, 127, 0, 0, 0 },
    .{ 0, 62, 0, 0, 0, 127, 0 },
    .{ 62, 0, 0, 28, 0, 0, 127 },
    .{ 127, 85, 85, 85, 99, 65, 127 },
    .{ 127, 16, 62, 18, 34, 34, 127 },
    .{ 16, 8, 127, 0, 20, 34, 65 },
    .{ 16, 16, 19, 124, 16, 17, 15 },
    .{ 36, 36, 36, 36, 34, 66, 65 },
    .{ 16, 16, 62, 18, 18, 35, 65 },
    .{ 127, 20, 62, 42, 62, 107, 73 },
};

// 東南西北白發中. The same wind marks sit on the four sides of the dial.
const honors = [_][9]u16{
    .{ 16, 511, 16, 254, 146, 254, 56, 84, 403 },
    .{ 16, 511, 16, 511, 325, 381, 273, 381, 275 },
    .{ 511, 40, 40, 511, 297, 335, 385, 257, 511 },
    .{ 40, 40, 41, 490, 44, 40, 105, 425, 47 },
    .{ 511, 257, 257, 257, 257, 257, 257, 257, 511 },
    .{ 490, 205, 86, 169, 460, 94, 466, 332, 475 },
    .{ 16, 16, 511, 273, 273, 273, 511, 16, 16 },
};

fn stamp(t: T, glyph: anytype, w: f32, h: f32, c: u32) void {
    const n = glyph.len;
    const x_step = w / fl(n);
    const y_step = h / fl(n);
    for (glyph, 0..) |row, y| {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const start = i;
            while (i < n and row & (@as(u16, 1) << @intCast(n - 1 - i)) != 0) i += 1;
            if (i > start) paint(t, (fl(i + start) * x_step - w) / 2, (fl(y) + 0.5) * y_step - h / 2, fl(i - start) * x_step, y_step, c);
        }
    }
}

pub fn wind(t: T, id: usize, c: u32) void {
    stamp(t, honors[id], 0.423, 0.472, c);
}

fn spot(t: T, r: f32, c: u32) void {
    paint(t, 0, 0, 2 * r, 1.26 * r, c);
    paint(t, 0, 0, 1.26 * r, 2 * r, c);
    paint(t.move(0, 0.003, 0), 0, 0, r * 0.68, r * 0.68, ivory);
}

fn feather(t: T) void {
    // The one-bamboo crane has a vermilion comb and swept tail.
    for ([_]f32{ -1, 1 }) |s| {
        const wing = t.move(s * 0.085, 0, -0.02).yaw(s * 0.53);
        paint(wing, 0, 0, 0.072, 0.267, jade);
        paint(wing, s * 0.077, 0, 0.036, 0.14, jade);
        paint(t.move(s * 0.051, 0.002, 0.162).yaw(-s * 0.27), 0, 0, 0.042, 0.193, blue);
    }
    paint(t, 0, -0.067, 0.063, 0.265, blue);
    paint(t, 0.048, -0.182, 0.104, 0.036, soot);
    paint(t, 0, -0.219, 0.079, 0.057, cinnabar);
}

// Three columns per row. The HUD uses the same motifs at a larger size.
pub const mask = [_]u16{ 0, 0, 0o202, 0o124, 0o505, 0o525, 0o555, 0o55124, 0o5555, 0o777 };

pub fn rows(rank: u8) usize {
    return if (rank == 7) 5 else if (rank == 8) 4 else 3;
}

pub fn pipColor(rank: u8, i: usize, bamboo: bool) u32 {
    if ((rank == 5 and i == 4) or (rank == 7 and i < 9) or (rank == 9 and i / 3 == 1)) return cinnabar;
    return if (bamboo or i / 3 == 0) jade else blue;
}

fn suit(t: T, rank: u8, bamboo: bool) void {
    if (rank == 1) {
        if (bamboo) return feather(t);
        spot(t, 0.176, blue);
        spot(t.move(0, 0.005, 0), 0.094, cinnabar);
        return;
    }
    const n = rows(rank);
    for (0..n * 3) |i| {
        if ((mask[rank] >> @intCast(i)) & 1 == 0) continue;
        const p = t.move((fl(i % 3) - 1) * 0.128, 0, (fl(i / 3) * 2 + 1 - fl(n)) * 0.272 / fl(n));
        const color = pipColor(rank, i, bamboo);
        if (bamboo) {
            paint(p, 0, 0, 0.046, 0.43 / fl(n), color);
            paint(p, 0, 0, 0.078, 0.041, color);
        } else spot(p, if (rank <= 4) 0.066 else if (n == 5) 0.047 else 0.058, color);
    }
}

fn face(t: T, tile: u8) void {
    if (tile < 9) {
        stamp(t.move(0, 0, -0.142), ranks[tile], 0.317, 0.23, soot);
        stamp(t.move(0, 0, 0.126), ranks[9], 0.328, 0.242, cinnabar);
    } else if (tile < 27) {
        suit(t, tile % 9 + 1, tile >= 18);
    } else {
        stamp(t, honors[tile - 27], 0.359, 0.468, switch (tile) {
            31 => blue,
            32 => jade,
            33 => cinnabar,
            else => soot,
        });
    }
}

// The light-catching bevel is geometry. Ink stays unlit under the candles.
pub fn draw(t: T, tile: ?u8, back: u32) void {
    const face_up = tile != null;
    const base: u32 = if (face_up) back else 0xb68450;
    const top: u32 = if (face_up) 0xd3ac76 else back;
    d.rect(t, 0, 0.034, 0, width, 0.068, length, base, .leather);
    d.rect(t, 0, 0.135, 0, width, 0.134, length, 0xe6c89c, .wax);
    const cap = t.move(0, depth, 0);
    for (0..4) |i| {
        const w = if (i % 2 == 0) width / 2 else length / 2;
        const z = if (i % 2 == 0) length / 2 else width / 2;
        const p = cap.yaw(fl(i) * d.pi / 2);
        const a = p.move(-w, -0.029, z).p;
        const b = p.move(w, -0.029, z).p;
        const c = p.move(w - 0.026, 0, z - 0.026).p;
        const e = p.move(0.026 - w, 0, z - 0.026).p;
        d.quad(a, b, c, e, top, .wax);
    }
    panel(cap, width - 0.052, length - 0.052, if (face_up) ivory else 0xddae65, if (face_up) .lit else .brass);
    const mark = cap.move(0, 0.005, 0);
    if (tile) |id| {
        face(mark, id);
    } else {
        panel(mark, width - 0.091, length - 0.091, back, .leather);
        panel(mark.move(0, 0.004, 0).yaw(d.pi / 4), 0.15, 0.15, 0xe6bd76, .brass);
        panel(mark.move(0, 0.008, 0).yaw(d.pi / 4), 0.08, 0.08, back, .leather);
    }
}
