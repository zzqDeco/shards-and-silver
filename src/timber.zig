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

// Project onto the flat joint. Bounds alone miss an arch floating just
// above a support, or a peg holding the entire span off its piers.
fn covers(vertices: []const d.Vertex, p: d.V, up: f32) bool {
    var i: usize = 0;
    faces: while (i < vertices.len) : (i += 3) {
        const triangle = vertices[i..][0..3];
        for (triangle, 0..) |v, j| {
            const a: d.V = v.p;
            const b: d.V = triangle[(j + 1) % 3].p;
            if (@abs(a[1] - p[1]) > 0.00001 or d.cross(a - p, b - p)[1] * up < -1e-7) continue :faces;
        }
        return true;
    }
    return false;
}

test "scene gate and truss rest flush on the four corners of each shoulder" {
    const std = @import("std");
    defer d.scene = .{};
    var vertices: [4096]d.Vertex = undefined;
    var frame = d.Frame{ .vertices = &vertices, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    d.scene = .{ .out = &frame, .daylight = d.zero };
    for (rules.maps, 0..) |map, index| {
        for (0..rules.maxPlayers) |seat| {
            const span = map.timbers[3 * seat + 2];
            for (map.timbers[3 * seat ..][0..2]) |support| {
                const post = (d.T{ .p = support.p }).yaw(support.yaw);
                for ([_]rules.Timber{ support, span }) |wood| {
                    frame.count = 0;
                    draw((d.T{ .p = wood.p }).yaw(wood.yaw), wood, index == 1);
                    try std.testing.expect(frame.failure == null);
                    for (rules.sides) |x| for (rules.sides) |z| {
                        const corner = post.at(support.dim * d.v(x * 0.375, 0.5, z * 0.35));
                        try std.testing.expect(covers(vertices[0..frame.count], corner, if (wood.style == .pier) 1 else -1));
                    };
                }
            }
        }
    }
}
