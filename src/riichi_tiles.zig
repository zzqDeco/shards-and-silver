// Bone tiles in local board units. The patterned back is the only surface
// available for opponents' concealed tiles and the face-down wall.
const d = @import("draw.zig");
const art = @import("art.zig");
const std = @import("std");
const State = @import("riichi.zig").State;
const T = d.T;
const fl = d.fl;
pub const width: f32 = 0.52;
pub const length: f32 = 0.69;
pub const depth: f32 = 0.34;
pub const step: f32 = width + 0.019;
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
    for (glyph, 0..) |bits, y| {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            const start = i;
            while (i < n and bits & (@as(u16, 1) << @intCast(n - 1 - i)) != 0) i += 1;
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

// Tile origins sit at the centre of the lacquer back. The front is
// depth units along +Y. Tilt about the lower edge resting on the felt.
pub const felt: f32 = 0.003;
pub const hand_row: f32 = 6.46;
pub const meld_row: f32 = 5.95;
// First full-length ring on the rounded lacquer back in riichi.blend.
pub const back_bevel: f32 = 0.038;
const tilt = d.pi / 2 - 0.207;
const gap: f32 = 0.155;
pub const Face = struct {
    pose: T,
    centre: d.Point,
    top: f32,
    bottom: f32,
};

// The visible cap and the two side edges belong to the tile as well.
// Transform the pointer ray to its three local axes and take the
// nearest intersection where a selected tile overlaps a neighbour.
pub fn hit(pose: T, dir: d.V) ?f32 {
    const delta = d.scene.eye - pose.move(0, depth / 2, 0).p;
    var near: f32 = 0;
    var far = std.math.inf(f32);
    inline for (.{ pose.x, pose.y, pose.z }, .{ step / 2, depth / 2, length / 2 }) |axis, half| {
        const origin = d.dot(delta, axis);
        const slope = d.dot(dir, axis);
        if (@abs(slope) < 0.00001) {
            if (@abs(origin) > half) return null;
        } else {
            const a = (-half - origin) / slope;
            const b = (half - origin) / slope;
            near = @max(near, @min(a, b));
            far = @min(far, @max(a, b));
        }
    }
    return if (far >= near) near else null;
}

pub fn meldWidth(meld: @import("riichi.zig").Meld) f32 {
    const quad = meld.kind == 'a' or meld.kind == 'k';
    return (if (quad) 4 * step else 3 * step) + (if (meld.kind == 'a') 0 else length - width);
}

// Centre ordinary hands. A row with several quads can extend towards
// the left corner while its exposed end stays clear of the next seat.
pub const Row = struct { left: f32, right: f32 };
pub fn row(m: *const State, id: usize) Row {
    var width_used = fl(m.counts[id]) * step + (if (m.draw < 34 and m.actor == id) gap else 0);
    for (m.melds[id]) |meld| {
        if (meld.kind == 0) break;
        width_used += meldWidth(meld) + 0.17;
    }
    const right = @min(4.71, width_used * 0.5);
    return .{ .left = right - width_used, .right = right };
}

pub fn standing(m: *const State, id: usize, i: usize, selected: bool) T {
    const n = m.counts[id];
    const split: f32 = if (m.draw < 34 and m.actor == id and i + 1 == n) gap else 0;
    const x = (fl(i) + 0.5) * step + row(m, id).left + split;
    // The chosen tile slides towards the player on its bottom edge.
    const z = hand_row + (if (selected) @as(f32, 0.195) else 0);
    const heel = seat(id).move(x, felt, z - depth / 2 + back_bevel * @sin(tilt));
    return heel.pitch(tilt).move(0, -back_bevel, -length / 2);
}

pub fn face(m: *const State, id: usize, i: usize) Face {
    const pose = handPose(m, id, i, true);
    const cap = pose.move(0, depth, 0);
    return .{ .pose = pose, .centre = d.project(cap.p), .top = d.project(pose.move(0, 0, -length / 2).p).y, .bottom = d.project(cap.move(0, 0, length / 2).p).y };
}

pub fn wallPose(dealer: usize, i: usize) T {
    const stack = i / 2;
    const t = seat((dealer + stack / 17) % 4);
    return t.move((fl(stack % 17) - 8) * step, felt + fl(i % 2) * depth, 5.045);
}

pub fn riverLength(m: *const State, id: usize) usize {
    return std.mem.findScalar(u8, &m.rivers[id], 255) orelse 32;
}

pub fn riverPose(m: *const State, id: usize, index: usize) T {
    // A claimed discard no longer occupies a space in the public river.
    var total: usize = 0;
    var count: usize = 0;
    var turned: ?usize = null;
    for (m.rivers[id], m.called[id], 0..) |tile, taken, i| {
        if (tile >= 34) break;
        if (taken) continue;
        if (i == m.ready_at[id]) turned = total;
        if (i < index) count += 1;
        total += 1;
    }
    const line: usize = @min(count / 6, 3);
    const col = count - 6 * line;
    const columns = if (line == 3) @max(total - 18, 6) else 6;
    const turn = index == m.ready_at[id];
    const shifted = if (turned) |t| t >= 6 * line and t < count else false;
    const extra: f32 = if (turn) (length - width) * 0.5 else if (shifted) length - width else 0;
    const x = (fl(col) + 0.5 - 0.5 * fl(columns)) * step + extra;
    return seat(id).move(x, felt, 2.126 + fl(line) * (length + 0.017)).yaw(if (turn) d.pi / 2 else 0);
}

// A short lifted arc clears the two-high wall. Interpolate the yaw through
// its shortest turn, including the opposite player's half turn.
pub fn flight(a: T, b: T, u: f32, height: f32) T {
    if (u <= 0) return a;
    if (u >= 1) return b;
    const f = d.ease(u);
    const ax = d.norm(a.x);
    const bx = d.norm(b.x);
    const yaw = std.math.atan2(-ax[2], ax[0]) + f * std.math.atan2(d.cross(ax, bx)[1], d.dot(ax, bx));
    const start = std.math.atan2(-a.z[1], a.y[1]);
    const finish = std.math.atan2(-b.z[1], b.y[1]);
    const peak = 4 * f * (1 - f);
    const origin = T{ .p = d.mix(a.p, b.p, f) + d.Y * d.s(height * peak) };
    return origin.yaw(yaw).pitch(start + (finish - start) * f + peak * 0.14);
}

pub fn discardPose(m: *const State, id: usize, i: usize) T {
    const rest = riverPose(m, id, i);
    if (m.motion.thrown) |b| {
        if (b.who == id and b.index == i) {
            const contact = @import("riichi_motion.zig").discard_contact;
            const t = (b.age - 0.10) / (contact - 0.10);
            if (t < 1) return flight(b.start, rest, t, 1.05);
            const bounce = d.clamp((b.age - contact) / 0.073);
            return rest.move(0, 0.18 * bounce * (1 - bounce), 0);
        }
    }
    return rest;
}

pub fn handPose(m: *const State, id: usize, i: usize, own: bool) T {
    const rest = standing(m, id, i, own and m.selected == i);
    // Close the gap once the thrown tile has cleared its neighbours.
    if (m.motion.thrown) |b| {
        if (b.who == id and b.age < 0.32) {
            const offset = b.left - row(m, id).left + (if (i >= b.slot) step else 0);
            var pose = rest;
            pose.p += seat(id).x * d.s(offset * (1 - d.ease((b.age - 0.16) / 0.16)));
            return pose;
        }
    }
    if (m.motion.drawn) |b| {
        if (b.who == id and b.index == i) {
            const u = b.age / @import("riichi_motion.zig").draw_contact;
            // Turn the drawn tile about its centre, from back-up to standing.
            const p = flight(b.start, rest, u, 1.35);
            return p.move(0, depth / 2, 0).pitch(d.pi * (1 - d.ease((u - 0.15) / 0.69))).move(0, -depth / 2, 0);
        }
    }
    return rest;
}

pub fn arriving(m: *const State, id: usize, i: usize) bool {
    const b = m.motion.drawn orelse return false;
    return b.who == id and b.index == i and b.age < @import("riichi_motion.zig").draw_contact;
}

// The same wrist follows a play only inside the knight's reach. A distant
// draw slides the first stretch from the wall, then gets caught at the rail.
pub const Reach = struct { point: d.V, amount: f32, left: bool = false };
pub fn reach(m: *const State, id: usize, me: usize) ?Reach {
    if (m.motion.thrown) |b| {
        if (b.who == id and b.age < 0.43 and !m.called[id][b.index]) {
            const pose = discardPose(m, id, b.index);
            const home = seat(id);
            const release = d.ease((b.age - 0.15) / 0.18);
            return .{
                .point = pose.move(0, depth, 0.19).p,
                .amount = d.ease(b.age / 0.11) * (1 - release),
                .left = d.dot(b.start.p - home.p, home.x) < -0.60,
            };
        }
    }
    if (m.motion.drawn) |b| {
        if (b.who == id and b.age > 0 and b.age < 0.51) {
            const pose = handPose(m, id, b.index, id == me);
            const amount = d.ease((b.age - 0.13) / 0.16) * (1 - d.ease((b.age - 0.31) / 0.20));
            const home = seat(id);
            const left = id == me and d.dot(standing(m, id, b.index, false).p - home.p, home.x) < -0.6;
            return .{ .point = pose.move(0, depth, 0.13).p, .amount = amount, .left = left };
        }
    }
    return null;
}
