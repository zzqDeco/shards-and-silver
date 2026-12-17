const art = @import("art.zig");
const layout = @import("layout.zig");
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const knights = @import("knights.zig");
const story = @import("story_actors.zig");
const camera = @import("camera.zig");
const staging = @import("staging.zig");
const hall = @import("hall.zig");
const player = @import("player.zig");

fn clearing(g: *const r.Game) f32 {
    const act = g.lesson;
    if (g.phase != .settle or !act.onBoard()) return 0;
    if (act.departure != null) return act.lookingDown();
    return switch (act.beat) {
        .miss => d.clamp((act.beatTime - 0.85) / 0.25),
        .win => if (act.step == .silver or act.step == .duel) d.clamp((act.beatTime - 0.88) / 0.36) else 0,
        .play => 0,
    };
}

// One transform per piece, including the second pass for translucent
// blockers. Keep the settled physics poses intact for scoring and retries.
fn piece(g: *const r.Game, index: usize, pose: d.T, landed: bool) void {
    const u = clearing(g);
    if (u >= 1) return;
    const scale = 1 - d.ease((u - 0.08) / 0.73);
    var a = pose;
    if (u > 0) {
        a = a.scale(scale);
        a.p[1] += 0.43 * d.ease(u);
        const spark = d.clamp((u - 0.31) / 0.69);
        if (spark > 0) {
            const size = 0.091 * @sin(d.pi * spark);
            for (0..3) |i| {
                const ray = (d.T{ .p = a.p }).yaw(d.tau * (d.fl(i) / 3 + d.rand(index)));
                const mote = ray.move(0, spark * (0.09 + d.fl(i) * 0.119), 0.24 * spark);
                d.box(mote.roll(0.78), size, size, size, if (i == 1) 0xffef9e else 0xffb637, .lit);
            }
        }
        if (scale < 0.01) return;
    }
    const b = g.bodies[index];
    const foot = d.tr(a.p[0], 0.012, a.p[2]);
    if (@abs(a.p[0]) < r.halfW - 0.25 and @abs(a.p[2]) < r.halfL - 0.25 and a.p[1] >= 0) {
        switch (b.kind) {
            .crest, .coin, .cup => {
                const shade = scale * d.clamp(1 - (a.p[1] - b.dim[1] * 0.5) * 0.72);
                if (shade > 0) d.shadow(foot, b.dim[0] + 0.048, b.dim[0] + 0.048, @intFromFloat(shade * 109));
            },
            .log => if (b.pose.y < 0.34) {
                const print = foot.yaw(std.math.atan2(-a.x[2], a.x[0]));
                d.shadow(print, b.dim[0] * 0.53, b.dim[2] * 0.61, @intFromFloat(scale * 73));
            },
            .shard => {},
        }
    }
    switch (b.kind) {
        .crest => m.crest(a, b.local),
        .coin => m.coin(a, b.local),
        .cup => m.movingMug(a, d.v(b.pose.vx, 0, b.pose.vz)),
        .log => @import("timber.zig").draw(a, r.maps[g.table].timbers[b.local], g.table == 1),
        .shard => m.shard(a, b.local, landed),
    }
}

pub fn room(g: *const r.Game) void {
    hall.room(g);
    story.draw(g);
    hall.overhead(g.clock);
    if (g.phase != .opening or d.scene.eye[2] < layout.south + 1) {
        for (@import("inn.zig").desks, 0..) |desk, i| {
            // Clear the loose table number from beneath the seated player's hand.
            const dealt = g.riichi() and g.mahjong.phase != 0 and g.inn.mode == desk.mode;
            @import("table.zig").lobby(i, !dealt);
        }
    }
}

pub fn draw(g: *r.Game, dt: f32) void {
    switch (g.phase) {
        .opening, .welcome, .choose => {
            room(g);
            player.draw(g);
            return;
        },
        else => {},
    }

    const returning = g.phase == .returning;
    const phase = if (returning) g.leftFrom else g.phase;
    const elapsed = if (returning) g.leftAt else g.time;

    // Draw the people with the furniture in room units. Only the play
    // pieces, first-person gestures and picking use the smaller board units.
    const stage = r.stage(g);
    const boardCamera = d.enterRoom(stage);
    room(g);
    art.immediate = (phase == .arrive and elapsed < 0.39 + r.guestStagger * (r.maxPlayers - 2));
    if (!g.training) knights.actors(g, dt);
    art.immediate = false;
    if (phase == .setting) knights.server(g, elapsed);
    player.atTable(g);
    d.exitRoom(stage, boardCamera);
    art.stage = stage;
    defer art.stage = null;
    const start = d.scene.out.count;
    defer d.toRoom(start, stage);
    if (g.riichi()) return @import("riichi_world.zig").draw(g);
    player.draw(g);
    var blockers: u32 = 0;
    for (g.bodies[0..g.n], 0..) |b, i| {
        if (!b.alive or (i == 1 and story.collected(g))) continue;
        if (b.kind == .cup) {
            const id = b.local;
            if (!g.seated(id)) continue;
        } else switch (phase) {
            .walk, .wait, .arrive => continue,
            .setting => {
                const a = staging.pose(g, i, elapsed) orelse continue;
                piece(g, i, a, elapsed >= staging.land(g, i));
                continue;
            },
            else => {},
        }
        if (camera.obstructs(g, i)) {
            blockers |= @as(u32, 1) << @intCast(i);
            continue;
        }
        piece(g, i, d.rigid(b.pose), true);
    }
    @import("effects.zig").world(g, .{});
    // Blend occluders over the selected crest and predicted path.
    const first = d.scene.out.count;
    art.blockers = true;
    defer art.blockers = false;
    while (blockers != 0) : (blockers &= blockers - 1) {
        const i = @ctz(blockers);
        piece(g, i, d.rigid(g.bodies[i].pose), true);
    }
    for (d.scene.out.vertices[first..d.scene.out.count]) |*vertex| vertex.rgba = (vertex.rgba & 0xffffff) | (36 << 24);
}

test "scene glass edges, oak planks and camera lights follow the shared room layout" {
    const close = std.testing.expectApproxEqAbs;
    const vertices = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(vertices);
    defer d.scene = .{};
    var frame = d.Frame{ .vertices = vertices.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    var g = r.Game{ .phase = .welcome };
    @import("journey.zig").enter(&g).show(&g, &frame);
    try std.testing.expectEqualSlices(f32, &@as([3]f32, layout.key), frame.camera.key[0..3]);
    hall.room(&g);
    for (layout.panes) |window| {
        var lower: f32 = 100;
        var upper: f32 = -100;
        var width: f32 = 0;
        for (vertices[0..frame.count]) |vertex| {
            if (vertex.kind != d.fl(@backingInt(d.Mat.pane))) continue;
            const p = @as(d.V, vertex.p) - window.p;
            const along = @abs(d.dot(p, window.x));
            if (@abs(d.dot(p, window.z)) > 0.5 or along > layout.window.radius + 0.1) continue;
            lower = @min(lower, p[1]);
            upper = @max(upper, p[1]);
            width = @max(width, along);
        }
        try close(@as(f32, layout.window.sill), lower, 1e-5);
        try close(@as(f32, layout.window.spring + layout.window.radius), upper, 1e-5);
        try close(@as(f32, layout.window.radius), width, 1e-5);
    }
    for (@import("inn.zig").desks, 0..) |desk, i| {
        g.inn.mode = desk.mode;
        g.phase = .wait;
        @import("journey.zig").enter(&g).show(&g, &frame);
        const light: [3]f32 = layout.tables[i].p + layout.tableKey;
        try std.testing.expectEqualSlices(f32, &light, frame.camera.key[0..3]);
        @import("table.zig").lobby(i, true);
        var extent = d.zero;
        for (vertices[0..frame.count]) |vertex| {
            if (vertex.kind == d.fl(@backingInt(d.Mat.oak))) extent = @max(extent, @abs(@as(d.V, vertex.p) - layout.tables[i].p));
        }
        try close(@as(f32, layout.halfW * layout.tableScale), extent[0], 1e-5);
        try close(@as(f32, (layout.halfL - 0.006) * layout.tableScale), extent[2], 1e-5);
    }
    try std.testing.expect(frame.failure == null);
}

test "scene keeps all four seats level and rotates the serving wave with the viewer" {
    const inn = @import("inn.zig");
    const table = @import("table.zig");
    const expect = std.testing.expect;
    const close = std.testing.expectApproxEqAbs;
    for (inn.desks) |desk| for (desk.chairs()) |chair| {
        for ([_]d.V{ desk.stage.x, desk.stage.y, desk.stage.z }) |axis|
            try close(@as(f32, inn.tableScale * inn.tableScale), d.dot(axis, axis), 0.00001);
        for (0..r.maxPlayers) |viewer| {
            var g = r.Game{ .role = @intCast(viewer + 1), .inn = .{ .mode = chair.mode, .seat = chair } };
            for (0..r.maxPlayers) |id| {
                const home = table.seat(&g, id);
                try close(@as(f32, layout.floor), home.p[1], 0.00001);
                try close(@as(f32, 1), d.dot(home.x, home.x), 0.00001);
                if (id == viewer) {
                    try expect(d.dot(home.p - chair.pos, home.p - chair.pos) < 1e-8);
                } else {
                    const delay = d.fl(r.arrivalIndex(&g, id)) * r.guestStagger;
                    try expect(delay + r.guestSeconds <= r.arriveSeconds + 0.00001);
                }
            }
            const server = staging.inRoom(&g, staging.service(&g, 0.7).root);
            try close(@as(f32, layout.floor), server.p[1], 0.00001);
            try close(@as(f32, 1), d.dot(server.y, server.y), 0.00001);
            const right = d.cross(@import("journey.zig").inward(viewer), d.Y);
            for ([_]r.Kind{ .shard, .log }) |kind| {
                g.bodies[0] = .{ .id = 0, .kind = kind, .dim = d.Y, .pose = std.mem.zeroes(d.Pose) };
                g.bodies[0].pose.x = -right[0];
                g.bodies[0].pose.z = -right[2];
                const near = staging.land(&g, 0);
                g.bodies[0].pose.x = right[0];
                g.bodies[0].pose.z = right[2];
                try expect(near < staging.land(&g, 0));
            }
        }
    };
}

test "scene grounds guests and preserves the server mid-service on departure" {
    const vertices = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(vertices);
    defer d.scene = .{};
    var frame = d.Frame{ .vertices = vertices.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    var g = r.Game{ .phase = .arrive, .placed = r.fullMask, .role = 1 };
    for (0..r.maxPlayers) |i| {
        const at = r.spawn(0, i);
        g.bodies[i] = .{ .id = 0, .kind = .crest, .local = i, .dim = d.Y, .pose = .{ .x = at[0], .y = at[1], .z = at[2], .qx = 0, .qy = 0, .qz = 0, .qw = 1, .speed = 0 } };
    }
    for (0..r.coinValues.len) |i| {
        const coin = r.coinIndex(i);
        g.bodies[coin] = .{ .id = 0, .kind = .coin, .local = i, .dim = d.Y, .pose = std.mem.zeroes(d.Pose) };
        const release = staging.land(&g, coin) - staging.flight;
        const tray = staging.inRoom(&g, staging.service(&g, release).tray);
        const held = staging.trayCoin(tray, i);
        const airborne = staging.inRoom(&g, staging.pose(&g, coin, release) orelse return error.MissingCoin);
        try std.testing.expect(d.dot(held.p - airborne.p, held.p - airborne.p) < 1e-8);
        try std.testing.expect(d.dot(held.y - airborne.y, held.y - airborne.y) < 1e-8);
    }
    g.enter(.setting);
    g.time = 0.87;
    camera.update(&g, &frame, 0);
    g.enter(.returning);
    g.time = 0.33;
    camera.update(&g, &frame, 0);
    draw(&g, 0);
    try std.testing.expect(frame.failure == null);
    const root = staging.inRoom(&g, staging.service(&g, g.leftAt).root);
    var shadow = false;
    var soles: [r.maxPlayers]bool = @splat(false);
    for (vertices[0..frame.count]) |vertex| {
        const point: d.V = vertex.p;
        if (vertex.rgba == d.packedColor(0x190d20, 95)) {
            const gap = point - root.move(0, 0.01, 0).p;
            if (d.dot(gap, gap) < 1e-8) shadow = true;
        }
        if (@abs(point[1] - layout.floor) > 0.0001) continue;
        if (vertex.rgba == d.packedColor(0x522f2a, 255)) {
            const gap = point - root.p;
            if (d.dot(gap, gap) < 1) soles[0] = true;
        }
        if (vertex.rgba != d.packedColor(0x141726, 255)) continue;
        for (1..r.maxPlayers) |i| {
            const gap = point - r.stage(&g).at(r.seats[i]);
            if (d.dot(gap, gap) < 4) soles[i] = true;
        }
    }
    try std.testing.expect(shadow);
    for (soles) |grounded| try std.testing.expect(grounded);
}

test "scene tutorial serves only live coins and waits for a hand before taking the crest" {
    const expect = std.testing.expect;
    const vertices = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(vertices);
    defer d.scene = .{};
    var frame = d.Frame{ .vertices = vertices.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    d.cameraRoll(&frame, d.Z, d.zero, 1, 0, 0, 0, d.zero, d.X);
    var g = r.Game{ .phase = .setting, .training = true, .lesson = .{ .step = .silver }, .n = r.bodyCount };
    for (0..r.coinValues.len) |i| {
        g.bodies[r.coinIndex(i)] = .{ .id = 0, .kind = .coin, .local = i, .dim = d.Y, .pose = std.mem.zeroes(d.Pose), .alive = false };
    }
    knights.server(&g, 0.71);
    const empty = frame.count;
    frame.count = 0;
    g.bodies[r.coinIndex(0)].alive = true;
    knights.server(&g, 0.71);
    const one = frame.count;
    frame.count = 0;
    const tray = staging.inRoom(&g, staging.service(&g, 0.71).tray);
    m.coin(staging.trayCoin(tray, 0), 0);
    try expect(one == empty + frame.count);
    const placement = (@import("puzzles.zig").layout(.shards) orelse unreachable)[1].?.p;
    g.bodies[1] = .{ .id = 1, .kind = .crest, .local = 1, .dim = d.Y, .pose = .{ .x = placement[0], .y = placement[1], .z = placement[2], .qx = 0, .qy = 0, .qz = 0, .qw = 1, .speed = 0 } };
    g.phase = .settle;
    for (@import("inn.zig").desks[0].chairs()) |chair| {
        g.inn.seat = chair;
        g.lesson = .{ .step = .ending, .time = 0.61 };
        try expect(!story.collected(&g));
        g.lesson.time = 1.25;
        try expect(story.collected(&g));
        g.lesson = .{ .step = .choice };
        try expect(story.collected(&g));
    }
    g.bodies[1].alive = false;
    try expect(!story.collected(&g));
    g.bodies[1].alive = true;
    g.bodies[1].pose.z = 0;
    try expect(!story.collected(&g));
    try expect(frame.failure == null);
}

test "scene tutorial clears only spent attempts and preserves the final shot" {
    var g = r.Game{ .phase = .settle, .lesson = .{ .step = .silver, .beat = .win, .beatTime = 0.88 } };
    try std.testing.expect(clearing(&g) == 0);
    g.lesson.beatTime = 1.07;
    try std.testing.expect(clearing(&g) > 0 and clearing(&g) < 1);
    g.lesson.step = .shards;
    try std.testing.expect(clearing(&g) == 0);
    g.lesson.beat = .miss;
    try std.testing.expect(clearing(&g) > 0 and clearing(&g) < 1);
    g.lesson.step = .off;
    try std.testing.expect(clearing(&g) == 0);
}
