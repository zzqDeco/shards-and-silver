// Bone tiles in local board units. The patterned back is the only surface
// available for opponents' concealed tiles and the face-down wall.
const d = @import("draw.zig");
const art = @import("art.zig");
const std = @import("std");
const State = @import("riichi.zig").State;
const T = d.T;
const fl = d.fl;
pub const width: f32 = 0.488;
pub const length: f32 = 0.664;
pub const depth: f32 = 0.231;
pub const step: f32 = width + 0.03;
pub const mat = d.tr(0, 0.09, 0);
pub fn seat(id: usize) T {
    return mat.yaw(fl(id) * d.pi / 2);
}

pub fn panel(t: T, w: f32, h: f32, color: u32, material: d.Mat) void {
    const u = t.x * d.s(w / 2);
    const v = t.z * d.s(h / 2);
    d.quad(t.p - u + v, t.p + u + v, t.p + u - v, t.p - u - v, color, material);
}

fn paint(t: T, x: f32, z: f32, w: f32, h: f32, c: u32) void {
    panel(t.move(x, 0, z), w, h, c, .ink);
}

// The four wind marks sit on the four sides of the dial.
const honors = [_][9]u16{
    .{ 16, 511, 16, 254, 146, 254, 56, 84, 403 },
    .{ 16, 511, 16, 511, 325, 381, 273, 381, 275 },
    .{ 511, 40, 40, 511, 297, 335, 385, 257, 511 },
    .{ 40, 40, 41, 490, 44, 40, 105, 425, 47 },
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

// Three columns per row. The HUD uses the same motifs at a larger size.
pub const mask = [_]u16{ 0, 0, 0o202, 0o124, 0o505, 0o525, 0o555, 0o55124, 0o5555, 0o777 };

pub fn rows(rank: u8) usize {
    return if (rank == 7) 5 else if (rank == 8) 4 else 3;
}

pub fn pipColor(rank: u8, i: usize, bamboo: bool) u32 {
    if ((rank == 5 and i == 4) or (rank == 7 and i < 9) or (rank == 9 and i / 3 == 1)) return 0xb22924;
    return if (bamboo or i / 3 == 0) 0x126442 else 0x1d4373;
}

// Each face is a separate inlay. Concealed tiles submit the shell alone,
// including when a draw is crossing the table. No opponent glyph is needed.
const inlays = blk: {
    var names: [34]art.Id = undefined;
    for (0..34) |i| names[i] = @field(art.Id, std.fmt.comptimePrint("riichi_face_{d:0>2}", .{i}));
    break :blk names;
};

pub fn draw(t: T, tile: ?u8, back: u32) void {
    const bone = if (tile == null) t.move(0, depth, 0).pitch(d.pi) else t;
    art.tinted(bone, .riichi_bone, back);
    if (tile) |id| art.draw(bone, inlays[id]);
}

// A near, sloping rack on the rail makes the local tiles thumb-sized.
// The mesh, the pointer ray and the lift all share this board-space pose.
const scale = 1.84;
const spacing = step * scale;
const tilt = 0.81;
pub const Face = struct {
    pose: T,
    centre: d.Point,
    top: f32,
    bottom: f32,
    pub fn contains(self: Face, point: d.Point, touch: bool) bool {
        const margin: f32 = if (touch) 12 else 3;
        if (point.y < self.top - margin or point.y > self.bottom + margin) return false;
        const dir = d.ray(point);
        const plane = self.pose.move(0, depth, 0);
        const denom = d.dot(plane.y, dir);
        if (denom >= 0) return false;
        const ray_length = d.dot(plane.y, plane.p - d.scene.eye) / denom;
        const hit = d.scene.eye + dir * d.s(ray_length) - plane.p;
        return ray_length > 0 and @abs(d.dot(hit, plane.x)) <= step * scale * scale / 2;
    }
};

pub fn meldWidth(meld: @import("riichi.zig").Meld) f32 {
    const quad = meld.kind == 'a' or meld.kind == 'k';
    return (if (quad) 4 * step else 3 * step) + (if (meld.kind == 'a') 0 else length - width);
}

pub fn halfTray(m: *const State, id: usize) f32 {
    var width_used = fl(m.counts[id]) * spacing + (if (m.draw < 34) @as(f32, 0.26) else 0);
    for (m.melds[id]) |meld| {
        if (meld.kind == 0) break;
        width_used += meldWidth(meld) + 0.17;
    }
    return width_used * 0.5;
}

pub fn standing(m: *const State, id: usize, i: usize, raised: bool) T {
    const gap: f32 = if (m.draw < 34 and i + 1 == m.counts[id]) 0.26 else 0;
    const x = (fl(i) + 0.5) * spacing - halfTray(m, id) + gap;
    const half = length * scale / 2;
    const lift: f32 = if (raised) 0.24 else 0;
    return seat(id).move(x, 0.104 + half * @sin(tilt), 7.065 - half * @cos(tilt)).pitch(tilt).move(0, 0, -lift).scale(scale);
}

pub fn face(m: *const State, id: usize, i: usize) Face {
    const pose = standing(m, id, i, m.selected == i);
    const cap = pose.move(0, depth, 0);
    const bottom = standing(m, id, i, false).move(0, depth, length / 2);
    return .{ .pose = pose, .centre = d.project(cap.p), .top = d.project(cap.move(0, 0, -length / 2).p).y, .bottom = d.project(bottom.p).y };
}
