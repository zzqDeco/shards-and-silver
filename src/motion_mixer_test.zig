// Exercise the real burst and pulse mixer against a headless sound sink.
const std = @import("std");
const r = @import("rules.zig");
const d = @import("draw.zig");
const effects = @import("effects.zig");

var sounds: [16]usize = @splat(0);
export fn sound(id: c_int, _: f32) void {
    sounds[@intCast(id)] += 1;
}

fn record(g: *r.Game, time: f32, dropped: bool) void {
    g.time = time;
    g.lost = r.coinStart;
    g.drop = if (dropped) 1.35 else 0;
    const pose = d.Pose{ .x = time * 10, .y = 0.1, .z = 0, .qx = 0, .qy = 0, .qz = 0, .qw = 1, .speed = 8 };
    for (&g.bodies, 0..) |*b, i| {
        b.* = .{ .id = @intCast(i + 1), .kind = if (i == r.coinStart) .coin else .crest, .dim = d.X, .pose = pose, .alive = i != r.coinStart or !dropped };
    }
    const poses: [r.bodyCount]d.Pose = @splat(pose);
    g.contactCount = @intFromBool(dropped);
    g.contacts[0] = .{ .x = 0.5, .speed = 4, .a = 1, .b = r.coinStart + 1 };
    g.net.motion.record(g, &poses, g.contacts[0..g.contactCount], dropped);
}

fn draw(g: *r.Game, dt: f32) void {
    const shown = g.net.motion.present(g, dt);
    defer if (shown) |sample| sample.restore(g);
    effects.step(g, if (shown) |sample| sample.elapsed else dt, shown);
}

test "a collision and a loss play once with their visible sample, even while the live batch is still populated" {
    const expect = std.testing.expect;
    var g = r.Game{ .phase = .rolling };
    record(&g, 0, false);
    record(&g, 0.05, true);
    draw(&g, 0.025);
    try expect(g.effects.cursor == 0 and sounds[4] == 0 and sounds[2] == 0 and g.effects.pulse[0] == 0);
    draw(&g, 0.035);
    try expect(g.effects.cursor == 1 and sounds[4] == 1 and sounds[2] == 1 and g.effects.pulse[0] > 0);
    const pulse = g.effects.pulse[0];
    for (0..6) |_| draw(&g, 0.01);
    try expect(g.effects.cursor == 1 and sounds[4] == 1 and sounds[2] == 1 and g.effects.pulse[0] == pulse);
    g.net.paused = true;
    draw(&g, 0.035);
    try expect(g.effects.cursor == 1 and sounds[4] == 1 and sounds[2] == 1);
    g.net.paused = false;
    record(&g, 0.42, false);
    draw(&g, 0.01);
    try expect(g.effects.length == 1 and g.effects.pulse[0] == 0 and g.effects.cursor == 0);
    try expect(sounds[4] == 1 and sounds[2] == 1);
}
