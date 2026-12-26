// The back is at local Y=0. Faces and blank caps share one shell and one
// physical scale, including while a draw or a called tile is in the air.
const d = @import("draw.zig");
const art = @import("art.zig");
const std = @import("std");
const State = @import("riichi.zig").State;
const T = d.T;
const fl = d.fl;
pub const mm: f32 = 0.0125;
pub const width = 21 * mm;
pub const length = 28 * mm;
pub const depth = 16.5 * mm;
pub const step = width + 0.14 * mm;
pub const back_bevel = 1.28 * mm;
const porcelain = [_]u32{ 0xfffefd, 0xfefbf9, 0xfdfdfa, 0xfdfcf9, 0xfafbfc, 0xfdfcfc, 0xfbfafa };

pub fn seat(id: usize) T {
    return (T{}).yaw(fl(id) * d.pi / 2);
}

pub fn panel(t: T, w: f32, h: f32, color: u32, material: d.Mat) void {
    const u = t.x * d.s(w / 2);
    const v = t.z * d.s(h / 2);
    d.quad(t.p - u + v, t.p + u + v, t.p + u - v, t.p - u - v, color, material);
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

// The blank cap closes a concealed shell without submitting a private glyph.
const inlays = blk: {
    var names: [34]art.Id = undefined;
    for (0..34) |i| names[i] = @field(art.Id, std.fmt.comptimePrint("riichi_face_{d:0>2}", .{i}));
    break :blk names;
};

pub fn draw(t: T, tile: ?u8, index: usize) void {
    const hue = porcelain[index % porcelain.len];
    // The bone shell casts the tile silhouette; recessed faces and blank caps
    // only need the color pass, avoiding hundreds of thousands of shadow tris.
    art.tinted(t, .riichi_bone, hue);
    art.colorOnly(t, if (tile) |id| inlays[id] else .riichi_blank, hue);
}

pub fn down(t: T) T {
    return t.move(0, depth, 0).pitch(d.pi);
}

// One footprint per stack. A moving tile only casts the room shadow.
// Tabulate the rounded-corner perimeter at comptime (30 verts, 0 runtime trig).
const footprint_corners = [_][2]f32{ .{ 1, 1 }, .{ -1, 1 }, .{ -1, -1 }, .{ 1, -1 } };
pub fn footprint(t: T, len: f32) void {
    const p = t.move(0, 0.003, 0);
    const iw = width * 0.5 - 0.004;
    const il = len * 0.5 - 0.004;
    const ow = width * 0.5 + 0.044;
    const ol = len * 0.5 + 0.044;
    var inner: [4]d.V = undefined;
    var outer: [4]d.V = undefined;
    inline for (footprint_corners, 0..) |c, i| {
        inner[i] = p.move(c[0] * iw, 0, c[1] * il).p;
        outer[i] = p.move(c[0] * ow, 0, c[1] * ol).p;
    }
    const core = d.packedColor(0x190c1e, 136);
    const rim = d.packedColor(0x190c1e, 0);
    const ink = fl(@backingInt(d.Mat.ink));
    // Solid inner shadow (2 triangles).
    d.put(inner[0], d.Y, core, ink);
    d.put(inner[2], d.Y, core, ink);
    d.put(inner[1], d.Y, core, ink);
    d.put(inner[0], d.Y, core, ink);
    d.put(inner[3], d.Y, core, ink);
    d.put(inner[2], d.Y, core, ink);
    // Soft outer penumbra skirt (4 quads = 8 triangles).
    inline for (0..4) |i| {
        const j = (i + 1) % 4;
        d.put(inner[i], d.Y, core, ink);
        d.put(outer[j], d.Y, rim, ink);
        d.put(outer[i], d.Y, rim, ink);
        d.put(inner[i], d.Y, core, ink);
        d.put(inner[j], d.Y, core, ink);
        d.put(outer[j], d.Y, rim, ink);
    }
}

pub const hand_row: f32 = 5.82;
// Leave the calls between the fourth discard row and the wall. Here the
// two-high stack clears the sightline and the side seats clear the HUD.
pub const meld_row: f32 = 3.54;
const tilt = d.pi / 2 - 0.044;
const gap = 5 * mm;
pub const break_between = 6 * mm;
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

// Centre the standing hand on hand_row independently of exposed melds,
// which live forward on meld_row.
pub const Row = struct { left: f32, right: f32 };
pub fn row(m: *const State, id: usize) Row {
    const width_used = fl(m.counts[id]) * step + (if (m.draw < 34 and m.actor == id) gap else 0);
    const right = @min(2.64, width_used * 0.5);
    return .{ .left = right - width_used, .right = right };
}

pub fn meldRight(m: *const State, id: usize) f32 {
    var width_used: f32 = 0;
    for (m.melds[id], 0..) |meld, i| {
        if (meld.kind == 0) break;
        if (i > 0) width_used += break_between;
        width_used += meldWidth(meld);
    }
    return @min(2.64, width_used * 0.5);
}

pub fn standing(m: *const State, id: usize, i: usize, selected: bool) T {
    const n = m.counts[id];
    const split: f32 = if (m.draw < 34 and m.actor == id and i + 1 == n) gap else 0;
    const x = (fl(i) + 0.5) * step + row(m, id).left + split;
    // The chosen tile slides towards the player on its bottom edge.
    const z = hand_row + (if (selected) @as(f32, 0.112) else 0);
    const heel = seat(id).move(x, 0, z - depth / 2 + back_bevel * @sin(tilt));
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
    return t.move((fl(stack % 17) - 8) * step, fl(i % 2) * depth, 4.27);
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
    return seat(id).move(x, 0, 1.28 + fl(line) * (length + 0.009)).yaw(if (turn) d.pi / 2 else 0);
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
                .point = pose.move(0, depth, length * 0.26).p,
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
            return .{ .point = pose.move(0, depth, length * 0.18).p, .amount = amount, .left = left };
        }
    }
    return null;
}
