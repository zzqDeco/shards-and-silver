// Each beam or support moves with a single rigid body, including its
// carvings, shoes and pegs. Both maps use the original Jolt box sizes.
const art = @import("art.zig");
const d = @import("draw.zig");
const rules = @import("rules.zig");

pub fn draw(t: d.T, wood: rules.Timber, bridge: bool) void {
    art.draw(t, switch (wood.style) {
        .pier => if (bridge) .truss_pier else .gate_pier,
        .arch => .gate_arch,
        .span => .truss_span,
    });
}

test "scene bridge meshes fill their local collision boxes without protruding" {
    const std = @import("std");
    defer d.scene = .{};
    var vertices: [4096]d.Vertex = undefined;
    var frame = d.Frame{ .vertices = &vertices, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    // A zero light direction keeps every shadow caster in the vertex stream.
    d.scene = .{ .out = &frame, .daylight = d.zero };
    for (rules.maps, 0..) |map, index| {
        for (map.timbers) |wood| {
            var low = d.zero;
            var high = d.zero;
            frame.count = 0;
            draw(.{}, wood, index == 1);
            try std.testing.expect(frame.failure == null);
            for (vertices[0..frame.count]) |vertex| {
                const p: d.V = vertex.p;
                low = @min(low, p);
                high = @max(high, p);
            }
            inline for (0..3) |axis| {
                try std.testing.expectApproxEqAbs(-wood.dim[axis] / 2, low[axis], 0.00001);
                try std.testing.expectApproxEqAbs(wood.dim[axis] / 2, high[axis], 0.00001);
            }
        }
    }
}
