const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const knights = @import("knights.zig");
const camera = @import("camera.zig");
const timber = @import("timber.zig");

fn prepared(t: d.T, index: usize) void {
    const map = r.maps[index];
    for (map.coins[0], 1..) |coin, value| m.coin(t.move(coin[0], 0.066, coin[2]), value);
    for (map.shards, 0..) |p, i| m.shard(t.move(p[0], 0.095, p[2]).yaw(p[1]), if (i == 0) 1.52 else 1.78);
    for (map.timbers, 0..) |part, i|
        timber.draw((d.T{ .p = t.p + part.p }).yaw(part.yaw), part.dim, i, index);
}

fn piece(g: *const r.Game, index: usize) void {
    const b = g.bodies[index];
    var a = d.rigid(b.pose);
    a.p += r.origin(g);
    const foot = d.tr(a.p[0], 0.012, a.p[2]);
    if (@abs(b.pose.x) < r.halfW - 0.25 and @abs(b.pose.z) < r.halfL - 0.25 and b.pose.y >= 0) {
        switch (b.kind) {
            .crest, .coin, .cup => d.shadow(foot, b.dim[0] + 0.048, b.dim[0] + 0.048, 109),
            .log => if (b.pose.y < 0.34) {
                const print = foot.yaw(@import("std").math.atan2(-a.x[2], a.x[0]));
                d.shadow(print, b.dim[0] * 0.53, b.dim[2] * 0.61, 73);
            },
            .shard => {},
        }
    }
    switch (b.kind) {
        .crest => m.crest(a, index),
        .coin => m.coin(a, index - 2),
        .cup => m.mug(a),
        .log => timber.draw(a, b.dim, index - r.logStart, g.table),
        .shard => m.shard(a, b.dim[0]),
    }
}

pub fn draw(g: *const r.Game) void {
    @import("hall.zig").room(g);
    defer @import("hall.zig").overhead(g.clock);
    const buy: f32 = switch (g.phase) {
        .welcome => 0,
        .buy => g.time,
        else => 3.25,
    };
    knights.keeper(.{ .p = d.v(7.35, -2.46, 5.2) + r.counterShift }, g.clock, buy);
    const playing = switch (g.phase) {
        .welcome, .buy, .choose => false,
        else => true,
    };
    const arrival: f32 = switch (g.phase) {
        .walk, .wait => 0,
        .arrive => g.time,
        else => 6,
    };
    for (r.shift, 0..) |x, i| {
        const t = d.tr(x, 0, 0);
        const active = playing and g.table == i;
        @import("table.zig").table(t, i, active, arrival, g.role);
        if (!active) prepared(t, i);
    }
    @import("player.zig").draw(g);
    if (!playing) return;
    const table = d.T{ .p = r.origin(g) };
    if (g.phase != .walk) knights.actors(g, table);
    var blockers: u32 = 0;
    for (g.bodies[0..g.n], 0..) |b, i| {
        if (!b.alive) continue;
        if (b.kind == .crest and !g.seated(i)) continue;
        if (b.kind == .cup and !g.seated(i - r.cupStart)) continue;
        if (camera.obstructs(g, i)) {
            blockers |= @as(u32, 1) << @intCast(i);
            continue;
        }
        piece(g, i);
    }
    @import("effects.zig").world(g, table);
    // Occluders retain their outline and cast a shadow, but blend over the
    // already rendered crest, its selected contact and the predicted path.
    const first = d.out.count;
    while (blockers != 0) : (blockers &= blockers - 1) {
        const i = @ctz(blockers);
        piece(g, i);
    }
    for (d.out.vertices[first..d.out.count]) |*vertex| vertex.rgba = (vertex.rgba & 0xffffff) | (36 << 24);
}
