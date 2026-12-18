const art = @import("art.zig");
const d = @import("draw.zig");
const r = @import("rules.zig");
const shapes = @import("shapes.zig");

pub fn glow(index: usize) u32 {
    const light = [r.maxPlayers]u32{ 0x6afde0, 0xff9247, 0xda9eff, 0xffbf44 };
    return light[index];
}

// The belt attaches at the jewel in the guard, in the same frame as Jolt.
pub fn anchor(t: d.T) d.V {
    return shapes.ornament(shapes.base(t)).at(d.v(shapes.socket, 0, 0));
}

pub fn draw(t: d.T, index: usize, landed: bool) void {
    const foot = shapes.base(t);
    const tint = r.colors[index];
    // Splinters and contact shadows stay on the board. The belt and the
    // airborne blade share the same model without the impact marks.
    if (landed) {
        d.shadow(foot.move(shapes.breachX, 0.004, 0), 0.226, 0.205, 124);
        for ([_][3]f32{ .{ -0.133, 0.046, 0.38 }, .{ 0.159, -0.056, 2.90 }, .{ 0.549, 0.024, 0.32 } }) |p| {
            d.shadow(foot.move(p[0], 0.003, p[1]).yaw(p[2]), 0.168, 0.109, 82);
        }
        art.tinted(foot, .relic_breach, tint);
    }
    art.tinted(shapes.ornament(foot), .relic_blade, tint);
}

test "scene sword crosses the tabletop inside its banking edge" {
    const std = @import("std");
    var vertices: [6000]d.Vertex = undefined;
    var frame = d.Frame{ .vertices = &vertices, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    d.scene = .{ .out = &frame, .daylight = d.zero };
    defer d.scene = .{};
    art.draw(shapes.ornament(.{}), .relic_blade);
    try std.testing.expect(frame.failure == null);

    // Intersect the blade with both horizontal faces of the low collider.
    // A long edge can cross the contact area with neither endpoint inside.
    for ([_]f32{ 0, shapes.height }) |y| {
        var hits: usize = 0;
        for (vertices[0..frame.count], 0..) |vertex, i| {
            const p: d.V = vertex.p;
            const q: d.V = vertices[if (i % 3 == 2) i - 2 else i + 1].p;
            if ((p[1] < y) == (q[1] < y)) continue;
            const point = d.mix(p, q, (y - p[1]) / (q[1] - p[1]));
            try std.testing.expect(@abs(point[0]) <= shapes.width / 2);
            try std.testing.expect(@abs(point[2]) <= shapes.depth / 2);
            hits += 1;
        }
        try std.testing.expect(hits > 0);
    }
}

test "scene sword belt socket and lifted oak chips follow the fixed collider" {
    const std = @import("std");
    const hanging = d.tr(0.18, 0.91, -0.5).yaw(0.7).roll(-0.76).scale(0.36);
    const gap = anchor(hanging) - shapes.relic[2].at(hanging).p;
    try std.testing.expect(d.dot(gap, gap) < 1e-8);

    var vertices: [1500]d.Vertex = undefined;
    var frame = d.Frame{ .vertices = &vertices, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    d.scene = .{ .out = &frame, .daylight = d.zero };
    defer d.scene = .{};
    art.draw(.{}, .relic_breach);
    try std.testing.expect(frame.failure == null);
    var raised = false;
    for (vertices[0..frame.count]) |vertex| {
        const p = vertex.p;
        if (p[1] <= 0.01) continue; // Hairline cracks continue across the board.
        try std.testing.expect(@abs(p[0]) <= shapes.width / 2 and @abs(p[2]) <= shapes.depth / 2);
        try std.testing.expect(p[1] <= shapes.height);
        if (p[1] > shapes.height / 2 and @abs(p[0] - shapes.breachX) < shapes.depth / 2) raised = true;
    }
    try std.testing.expect(raised);
}
