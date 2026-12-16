const layout = @import("layout.zig");
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const knights = @import("knights.zig");
const camera = @import("camera.zig");
const staging = @import("staging.zig");
const hall = @import("hall.zig");
const player = @import("player.zig");

fn piece(g: *const r.Game, index: usize, a: d.T, landed: bool) void {
    const b = g.bodies[index];
    const foot = d.tr(a.p[0], 0.012, a.p[2]);
    if (@abs(a.p[0]) < r.halfW - 0.25 and @abs(a.p[2]) < r.halfL - 0.25 and a.p[1] >= 0) {
        switch (b.kind) {
            .crest, .coin, .cup => {
                const shade = d.clamp(1 - (a.p[1] - b.dim[1] * 0.5) * 0.72);
                if (shade > 0) d.shadow(foot, b.dim[0] + 0.048, b.dim[0] + 0.048, @intFromFloat(shade * 109));
            },
            .log => if (b.pose.y < 0.34) {
                const print = foot.yaw(std.math.atan2(-a.x[2], a.x[0]));
                d.shadow(print, b.dim[0] * 0.53, b.dim[2] * 0.61, 73);
            },
            .shard => {},
        }
    }
    switch (b.kind) {
        .crest => m.crest(a, index),
        .coin => m.coin(a, b.local),
        .cup => m.mug(a),
        .log => @import("timber.zig").draw(a, r.maps[g.table].timbers[b.local], g.table == 1),
        .shard => m.shard(a, b.local, landed),
    }
}

fn room(g: *const r.Game) void {
    hall.room(g);
    knights.keeper(layout.keeper, g.clock, g.phase != .opening and g.phase != .welcome and g.phase != .returning, if (g.phase == .welcome) g.inn.reply else 0);
    hall.overhead(g.clock);
    if (g.phase != .opening or d.scene.eye[2] < 19) {
        for (0..@import("inn.zig").desks.len) |i| @import("table.zig").lobby(i);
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

    // Camera and picking stay in the board's coordinates. Only the completed
    // board mesh, including both hands, is placed into the inn.
    const stage = r.stage(g);
    const boardCamera = d.enterRoom(stage);
    room(g);
    d.exitRoom(stage, boardCamera);
    const start = d.scene.out.count;
    defer d.toRoom(start, stage);
    player.draw(g);
    if (!g.training) knights.actors(g, dt);
    if (g.phase == .setting) knights.server(g);

    const returning = g.phase == .returning;
    const phase = if (returning) g.leftFrom else g.phase;
    const elapsed = if (returning) g.leftAt else g.time;
    var blockers: u32 = 0;
    for (g.bodies[0..g.n], 0..) |b, i| {
        if (!b.alive) continue;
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
    while (blockers != 0) : (blockers &= blockers - 1) {
        const i = @ctz(blockers);
        piece(g, i, d.rigid(g.bodies[i].pose), true);
    }
    for (d.scene.out.vertices[first..d.scene.out.count]) |*vertex| vertex.rgba = (vertex.rgba & 0xffffff) | (36 << 24);
}
