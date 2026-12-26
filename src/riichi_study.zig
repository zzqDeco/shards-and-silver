// Offline still life. This root is linked only by "scripts/build.sh study".
// All six views share one pose. The optional lamp sweep locks the camera.
const d = @import("draw.zig");
const r = @import("rules.zig");
const art = @import("art.zig");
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

const tiles = @import("riichi_tiles.zig");
const mm = tiles.mm;
const width = tiles.width;
const height = tiles.length;
const depth = tiles.depth;
const step = tiles.step;
const contact = tiles.footprint;
const tile = tiles.draw;
const rack = [_]u8{
    0,  1,  2,
    9,  10, 11,
    13, 13, 18,
    19, 20, 32,
    32,
};
const river = [4][4]u8{
    .{ 33, 11, 19, 27 },
    .{ 2, 27, 10, 18 },
    .{ 13, 33, 1, 19 },
    .{ 27, 20, 4, 0 },
};

fn laid(t: T, face: u8, i: usize) void {
    contact(t, height);
    tile(t, face, i);
}

// Four rows in wire order. This renders the same meshes as a live discard.
const set_view = View.toward(v(0, 2.56, 3.38), v(0, depth, 2.75), 2.51);
fn set() void {
    for (0..34) |i| {
        const mid: f32 = if (i < 27) 4 else 3;
        const x = (fl(i % 9) - mid) * (width + 0.026);
        const z = (fl(i / 9) - 1.5) * (height + 0.029) + 2.75;
        laid(d.tr(x, 0, z), @intCast(i), i);
    }
}

fn table() void {
    // 52 concealed, 16 in the rivers, 67 in the wall, one held.
    for (0..4) |player| {
        const home = seat(player);
        for (0..13) |i| {
            const k = fl(i + player * 13);
            const yaw = 0.0035 * @sin(3.45 * k + 0.22);
            const tilt = 0.044 + 0.004 * @cos(k * 1.59);
            const heel = home.move((fl(i) - 6) * step, 0, tiles.hand_row + 0.005 * @sin(k * 2.11)).yaw(yaw);
            // Start of the parallel sides, just above the back rounding.
            const back_bevel = tiles.back_bevel;
            contact(heel.move(0, 0, depth / 2 - back_bevel), depth);
            const pose = heel.pitch(pi / 2 - tilt).move(0, -back_bevel, -height / 2);
            tile(pose, if (player == 0) rack[i] else null, i + player);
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
        if (i == 5) tile(rest, 4, i) else tile(tiles.down(rest), null, i);
    }
}

// Local grip frame: origin in the centre, +Y up, +Z out of the face.
const centre = d.tr(2.12, 0.52, 5.73).yaw(-0.19).pitch(-0.22).roll(0.11);
fn drawTile() void {
    tile(centre.move(0, 0, -depth / 2).pitch(pi / 2), 33, 0);
    @import("riichi_world.zig").drawGrip(centre, seat(0), 1);
}

const views = [_]View{
    @import("riichi_world.zig").view(&r.Game{}),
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
var full_set = false;
export fn game_at_door() c_int {
    return 0;
}
export fn game_background(_: f32) ?[*:0]const u8 {
    return null;
}
export fn game_update(_: *const d.Input, frame: *d.Frame) void {
    if (exposure == 0) {
        const getenv = @import("std").c.getenv;
        full_set = getenv("SHARDS_STUDY_SET") != null;
        sweep = !full_set and getenv("SHARDS_STUDY_SWEEP") != null;
    }
    const camera = if (full_set) set_view else if (sweep) detail else views[exposure];
    camera.show(&game, frame);
    art.begin();
    const stage = r.stage(&game);
    @import("riichi_world.zig").lamps(&game, &frame.camera);
    if (sweep) {
        const lamp = stage.at(keyAt(exposure));
        frame.camera.key = .{ lamp[0], lamp[1], lamp[2], 2.3 };
    }
    const before = d.enterRoom(stage);
    @import("world.zig").room(&game);
    @import("knights.zig").actors(&game, 0);
    d.exitRoom(stage, before);
    const start = frame.count;
    art.stage = stage;
    if (full_set) {
        set();
    } else {
        table();
        drawTile();
    }
    art.stage = null;
    d.toRoom(start, stage);
    art.finish(frame);
    d.ui();
    exposure += 1;
    frame.quit = @intFromBool(full_set or exposure == (if (sweep) @as(usize, sweep_frames) else views.len));
}

test "study standing and flat tiles rest on the oak or on the lower tile" {
    const std = @import("std");
    const bank = @import("collection");
    const body = bank.catalog[@backingInt(art.Id.riichi_bone)];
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
        if (batch.firstIndex < body.start or batch.firstIndex >= body.far) continue;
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
    for ([_]art.Id{ .hand_thumb_tip, .hand_index_tip }, [_]f32{ 1, -1 }) |id, sign| {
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
