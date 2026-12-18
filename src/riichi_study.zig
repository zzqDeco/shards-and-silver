// Offline still life. This root is linked only by "scripts/build.sh study".
// All six views share one pose. The optional lamp sweep locks the camera.
const d = @import("draw.zig");
const r = @import("rules.zig");
const art = @import("art.zig");
const hands = @import("hands.zig");
const View = @import("journey.zig").View;
const T = d.T;
const v = d.v;
const fl = d.fl;
const pi = d.pi;
const seat = @import("riichi_tiles.zig").seat;

pub const capture = @This();
pub const warmup = @import("warmup.zig").Range{};
export const artPixels = @import("collection").pixels;
comptime {
    if (!@import("builtin").is_test) _ = @import("probe.zig");
}

pub var game = r.Game{
    .phase = .aim,
    .players = 4,
    .placed = 15,
    .role = 1,
    .variant = 2,
    .inn = .{ .mode = .lan, .seat = @import("inn.zig").desks[1].chairs()[0] },
    .mahjong = .{ .phase = 'd' },
    .time = 6.5,
    .clock = 6.5,
};

// AMOS SMART reference. Keep the wall, standing hand and draw in a single scale.
const mm: f32 = 0.0125;
const width = 21 * mm;
const height = 28 * mm;
const depth = 16.5 * mm;
const step = width + 0.14 * mm;
const finish = [_]u32{ 0xfffefd, 0xfefbf9, 0xfdfdfa, 0xfdfcf9, 0xfafbfc, 0xfdfcfc, 0xfbfafa };
const Face = art.Id;
const rack = [_]Face{
    .study_face_00, .study_face_01, .study_face_02,
    .study_face_09, .study_face_10, .study_face_11,
    .study_face_13, .study_face_13, .study_face_18,
    .study_face_19, .study_face_20, .study_face_32,
    .study_face_32,
};
const river = [4][4]Face{
    .{ .study_face_33, .study_face_11, .study_face_19, .study_face_27 },
    .{ .study_face_02, .study_face_27, .study_face_10, .study_face_18 },
    .{ .study_face_13, .study_face_33, .study_face_01, .study_face_19 },
    .{ .study_face_27, .study_face_20, .study_face_04, .study_face_00 },
};

fn tile(t: T, face: Face, index: usize) void {
    const hue = finish[index % finish.len];
    art.tinted(t, .study_body, hue);
    art.tinted(t, face, hue);
}

// Contact darkening follows the footprint even for a crooked discard. The
// light-space pass still renders the directional shadow of the actual mesh.
fn contact(t: T, len: f32) void {
    const corners = [_][2]f32{ .{ 1, 1 }, .{ -1, 1 }, .{ -1, -1 }, .{ 1, -1 } };
    const p = t.move(0, 0.003, 0);
    var inner: [12]d.V = @splat(p.p);
    var shade: u32 = 146;
    for ([_]f32{ -0.016, 0.001, 0.017, 0.044 }, [_]u32{ 132, 88, 34, 0 }) |margin, outer_shade| {
        const bevel = 1.76 * mm;
        const radius = bevel + margin;
        var outer: [12]d.V = undefined;
        for (corners, 0..) |c, j| {
            const v0 = p.move(c[0] * (width / 2 - bevel), 0, c[1] * (len / 2 - bevel));
            for (0..3) |k| {
                const angle = fl(j) * pi / 2 + fl(k) * pi / 4;
                outer[3 * j + k] = v0.move(@cos(angle) * radius, 0, @sin(angle) * radius).p;
            }
        }
        for (0..12) |i| {
            const j = (i + 1) % 12;
            const rim = d.packedColor(0x190c1e, outer_shade);
            const core = d.packedColor(0x190c1e, shade);
            const ink = fl(@backingInt(d.Mat.ink));
            d.put(inner[i], d.Y, core, ink);
            d.put(outer[j], d.Y, rim, ink);
            d.put(outer[i], d.Y, rim, ink);
            if (margin > 0) {
                d.put(inner[i], d.Y, core, ink);
                d.put(inner[j], d.Y, core, ink);
                d.put(outer[j], d.Y, rim, ink);
            }
        }
        shade = outer_shade;
        inner = outer;
    }
}

fn laid(t: T, face: Face, i: usize) void {
    contact(t, height);
    tile(t, face, i);
}

fn table() void {
    // 52 concealed, 16 in the rivers, 67 in the wall, one held.
    for (0..4) |player| {
        const home = seat(player);
        for (0..13) |i| {
            const k = fl(i + player * 13);
            const yaw = 0.0035 * @sin(3.45 * k + 0.22);
            const tilt = 0.044 + 0.004 * @cos(k * 1.59);
            const heel = home.move((fl(i) - 6) * step, 0, 5.82 + 0.005 * @sin(k * 2.11)).yaw(yaw);
            // Start of the parallel sides, just above the back rounding.
            const back_bevel = 1.28 * mm;
            contact(heel.move(0, 0, depth / 2 - back_bevel), depth);
            const pose = heel.pitch(pi / 2 - tilt).move(0, -back_bevel, -height / 2);
            tile(pose, if (player == 0) rack[i] else .study_blank, i + player);
        }
        for (river[player], 0..) |face, i| {
            const j = fl(i + player * 4);
            laid(home.move((fl(i) - 2.5) * (width + 0.009), 0, 1.28 + 0.014 * @cos(j * 1.3)).yaw(0.026 * @sin(j * 2.03)), face, i + player * 2);
        }
    }
    for (0..67) |i| {
        const j = i / 2;
        const p = seat(j / 17).move((fl(j % 17) - 8) * step, 0, 4.27 + 0.003 * @cos(fl(j) * 1.7));
        if (i % 2 == 0) contact(p, height);
        const rest = p.move(0, fl(i % 2) * depth, 0).yaw(0.0021 * @cos(fl(i)));
        if (i == 5) tile(rest, .study_face_04, i) else tile(rest.move(0, depth, 0).pitch(pi), .study_blank, i);
    }
}

// Local grip frame: origin in the centre, +Y up, +Z out of the face.
const centre = d.tr(2.12, 0.52, 5.73).yaw(-0.19).pitch(-0.22).roll(0.11);
fn drawTile() void {
    tile(centre.move(0, 0, -depth / 2).pitch(pi / 2), .study_face_33, 0);
    const glove = T{
        .x = v(0.621795, 0.663467, -0.416153),
        .y = v(-0.644868, 0.735255, 0.208676),
        .z = v(-0.444428, -0.138610, -0.885026),
        .p = v(0.543965, 0.668294, 0.393799),
    };
    const wrist = @import("rig.zig").compose(centre, glove.scale(2.58));
    hands.grasp(wrist, v(4.46, 1.31, 9.78), 1, .{ .point = 1, .load = 0, .extension = 0.26071448 }, .{ .curl = 0.61 });
}

const views = [_]View{
    View.toward(v(0, 4.01, 9.65), v(0, 0.08, 2.34), 2.29),
    View.toward(v(-0.86, 1.27, 8.69), v(0.08, 0.217, 5.52), 2.57),
    View.toward(v(-3.25, 1.14, 6.34), v(-1.05, 0.15, 5.01), 2.02),
    View.toward(v(0.96, 1.19, 7.82), v(2.15, 0.62, 5.73), 3.32),
    View.toward(v(-1.54, 0.75, 7.08), v(-0.59, 0.175, 5.86), 3.38),
    View.toward(v(-1.96, 1.42, 4.78), v(-1.5, 0.39, 4.27), 2.83),
};
// Four seconds at the capture client's 30 fps. Leave the tiles, camera and
// room clock fixed so changes in the carving come solely from the key light.
const sweep_frames = 120;
const marks = v(-0.89, 0.18, 6.0);
const detail = View.toward(v(-1.19, 0.345, 6.875), marks, 3.75);
fn keyAt(i: usize) d.V {
    const angle = -1.27 * @cos(2 * pi * fl(i) / sweep_frames);
    return marks + v(5.2 * @sin(angle), 1.95, 5.2 * @cos(angle));
}

var exposure: usize = 0;
var sweep = false;
export fn game_at_door() c_int {
    return 0;
}
export fn game_background(_: f32) ?[*:0]const u8 {
    return null;
}
export fn game_update(_: *const d.Input, frame: *d.Frame) void {
    if (exposure == 0) sweep = @import("std").c.getenv("SHARDS_STUDY_SWEEP") != null;
    const camera = if (sweep) detail else views[exposure];
    camera.show(&game, frame);
    art.begin();
    const stage = r.stage(&game);
    const lamp = stage.at(if (sweep) keyAt(exposure) else v(-5.2, 5.5, 10.7));
    frame.camera.key = .{ lamp[0], lamp[1], lamp[2], if (sweep) 2.3 else 3.15 };
    const bounce = stage.at(v(7, 7, -2));
    frame.camera.fill = .{ bounce[0], bounce[1], bounce[2], 2.15 };
    const before = d.enterRoom(stage);
    @import("world.zig").room(&game);
    @import("knights.zig").actors(&game, 0);
    d.exitRoom(stage, before);
    const start = frame.count;
    art.stage = stage;
    table();
    drawTile();
    art.stage = null;
    d.toRoom(start, stage);
    art.finish(frame);
    d.ui();
    exposure += 1;
    frame.quit = @intFromBool(exposure == (if (sweep) @as(usize, sweep_frames) else views.len));
}

test "study enamel follows sloped cuts with distinct depths and corner normals" {
    const std = @import("std");
    const bank = @import("collection");
    const vertices = std.mem.bytesAsSlice(d.Vertex, &bank.vertices);
    const indices = std.mem.bytesAsSlice(u32, &bank.indices);
    var faces: usize = 0;
    for (@typeInfo(Face).@"enum".field_names, bank.catalog) |name, mesh| {
        if (!std.mem.startsWith(u8, name, "study_face_")) continue;
        faces += 1;
        var lip = false;
        var floor = false;
        var curved = false;
        var i = mesh.start;
        while (i < mesh.end) : (i += 3) {
            const a = vertices[indices[i]];
            if (a.kind != fl(@backingInt(d.Mat.enamel))) continue;
            const p: d.V = a.p;
            const q: d.V = vertices[indices[i + 1]].p;
            const r0: d.V = vertices[indices[i + 2]].p;
            const outward = d.cross(q - p, r0 - p);
            for (indices[i..][0..3]) |j| {
                const b = vertices[j];
                try std.testing.expect(d.dot(outward, b.n) > 0);
                const cut = (depth - b.p[1]) / mm;
                try std.testing.expect(cut > 0 and cut < 0.6);
                lip = lip or cut < 0.15;
                floor = floor or cut > 0.4;
                curved = curved or d.dot(a.n, b.n) < 0.95;
            }
        }
        try std.testing.expect(lip and floor and curved);
    }
    try std.testing.expectEqual(14, faces);
}

test "study standing and flat tiles rest on the oak or on the lower tile" {
    const std = @import("std");
    const bank = @import("collection");
    const body = bank.catalog[@backingInt(Face.study_body)];
    for ([_]f32{ width, depth, height }, 0..) |size, i| {
        try std.testing.expectApproxEqAbs(size, 2 * body.half[i], 0.00001);
    }
    const vertices = std.mem.bytesAsSlice(d.Vertex, &bank.vertices);
    const indices = std.mem.bytesAsSlice(u32, &bank.indices);
    const buffer = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(buffer);
    var frame = d.Frame{ .vertices = buffer.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    defer d.scene = .{};
    d.cameraRoll(&frame, v(0, 2, 16), -d.Z, 1.4, 0, 0, 0, d.zero, d.X);
    art.begin();
    table();
    art.finish(&frame);
    try std.testing.expect(frame.failure == null);

    // Transform the actual bevel vertices. A tilted bounding box would put
    // its back corner below the wood even when the model touches perfectly.
    var counts = [_]usize{ 0, 0, 0 };
    for (frame.batches.?[0..frame.batchCount]) |batch| {
        if (batch.firstIndex != body.start) continue;
        for (frame.instances.?[batch.firstInstance..][0..batch.instanceCount]) |item| {
            const row = v(item.x[1], item.y[1], item.z[1]);
            var bottom = std.math.inf(f32);
            for (indices[body.start..body.end]) |i| {
                bottom = @min(bottom, item.p[1] + d.dot(row, vertices[i].p));
            }
            const layer: usize = if (@abs(item.z[1]) > 0.9) 0 else if (bottom < depth / 2) 1 else 2;
            try std.testing.expectApproxEqAbs(if (layer == 2) depth else @as(f32, 0), bottom, 0.00001);
            counts[layer] += 1;
        }
    }
    try std.testing.expectEqual([_]usize{ 52, 16 + 34, 33 }, counts);
}

test "study thumb and index pads meet opposite faces of the drawn tile" {
    const std = @import("std");
    const bank = @import("collection");
    const vertices = std.mem.bytesAsSlice(d.Vertex, &bank.vertices);
    const indices = std.mem.bytesAsSlice(u32, &bank.indices);
    var frame = d.Frame{ .vertices = undefined, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    defer d.scene = .{};
    d.cameraRoll(&frame, v(0, 2, 16), -d.Z, 1.4, 0, 0, 0, d.zero, d.X);
    art.begin();
    drawTile();
    art.finish(&frame);
    for ([_]Face{ .hand_thumb_tip, .hand_index_tip }, [_]f32{ 1, -1 }) |id, sign| {
        const pad = bank.catalog[@backingInt(id)];
        var gap = std.math.inf(f32);
        var contact_point: d.V = undefined;
        for (frame.batches.?[0..frame.batchCount]) |batch| {
            if (batch.firstIndex != pad.start) continue;
            const item = frame.instances.?[batch.firstInstance];
            const joint = T{ .x = item.x, .y = item.y, .z = item.z, .p = item.p };
            for (indices[pad.start..pad.end]) |i| {
                const p = joint.at(vertices[i].p) - centre.p;
                const distance = sign * d.dot(p, centre.z) - depth / 2;
                if (distance < gap) {
                    gap = distance;
                    contact_point = p;
                }
            }
        }
        try std.testing.expect(@abs(gap) < 0.01 * mm);
        try std.testing.expect(@abs(d.dot(contact_point, centre.x)) < width / 2 - 1.76 * mm);
        try std.testing.expect(@abs(d.dot(contact_point, centre.y)) < height / 2 - 1.76 * mm);
    }
}
