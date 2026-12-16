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
    const buy: f32 = switch (g.phase) {
        .opening, .welcome, .returning => 0,
        .buy => g.time,
        else => 3.85,
    };
    hall.room(g);
    knights.keeper(layout.keeper, g.clock, buy, if (g.phase == .welcome) g.inn.reply else 0);
    hall.overhead(g.clock);
}

fn bare(g: *const r.Game, stage: d.T) void {
    const eye = d.scene.eye;
    const q = eye - stage.p;
    const start = d.scene.out.count;
    d.scene.eye = d.v(d.dot(q, stage.x), d.dot(q, stage.y), d.dot(q, stage.z)) * d.s(1 / d.dot(stage.x, stage.x));
    @import("table.zig").table(g);
    d.toRoom(start, stage);
    d.scene.eye = eye;
}

const onlineTable = @import("inn.zig").onlineTable;
const lanTable = layout.tableEdge.move(0, 0, -r.halfL * r.sceneScale).scale(r.sceneScale);

pub fn draw(g: *r.Game, dt: f32) void {
    switch (g.phase) {
        .opening, .welcome, .buy, .choose => {
            room(g);
            player.draw(g);
            if (g.phase != .opening or d.scene.eye[2] < 19) {
                for (0..@import("inn.zig").desks.len) |i| @import("table.zig").lobby(i);
            }
            return;
        },
        else => {},
    }

    // Camera and picking stay in the board's coordinates. Only the completed
    // board mesh, including both hands, is placed into the inn.
    const stage = r.stage(g);
    const boardCamera = d.enterRoom(stage);
    room(g);
    bare(g, if (g.inn.mode == .online) lanTable else onlineTable);
    d.exitRoom(stage, boardCamera);
    const start = d.scene.out.count;
    defer d.toRoom(start, stage);
    @import("table.zig").table(g);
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
            if (!g.seated(id) or (returning and id == g.localPlayer())) continue;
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
