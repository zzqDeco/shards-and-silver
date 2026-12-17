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
        for ([_][3]f32{ .{ -0.122, 0.028, 0.39 }, .{ 0.176, -0.033, -0.68 }, .{ 0.567, 0.027, 0.34 } }) |p| {
            d.shadow(foot.move(p[0], 0.003, p[1]).yaw(p[2]), 0.184, 0.133, 82);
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
