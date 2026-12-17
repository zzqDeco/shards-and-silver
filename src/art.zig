// Blender library compiled by scripts/pack_art.py. The collision shapes and
// gameplay sockets live in their own local frames, never in the art file.
const std = @import("std");
const bank = @import("collection");
const d = @import("draw.zig");
pub const Id = bank.Id;

const Facet = extern struct {
    p: [3][3]f32,
    n: [3]f32,
    uv: [3][2]u16,
    paint: u32,
};
const facets = std.mem.bytesAsSlice(Facet, &bank.triangles);
const kinds = blk: {
    var k: [bank.surfaces.len]f32 = undefined;
    for (bank.surfaces, 0..) |name, i| k[i] = d.fl(@backingInt(@field(d.Mat, name)));
    break :blk k;
};

pub fn draw(t: d.T, id: Id) void {
    tinted(t, id, 0xffffff);
}

fn dye(paint: u32, tint: u32) u32 {
    var color: u32 = 0;
    inline for (.{ 0, 8, 16 }) |k| {
        const a = (paint >> k) & 255;
        const b = (tint >> k) & 255;
        color |= ((a * b + 127) / 255) << k;
    }
    return color;
}

pub fn tinted(t: d.T, id: Id, rgb: u32) void {
    // Inverse transpose, including the handedness of the left glove. The
    // final normalization removes the magnitude of the determinant.
    const x = d.cross(t.y, t.z);
    const normal = (d.T{ .x = x, .y = d.cross(t.z, t.x), .z = d.cross(t.x, t.y) }).scale(if (d.dot(x, t.x) < 0) -1 else 1);
    const frame = d.scene.out;
    const span = bank.spans[@backingInt(id)];
    const tint = d.packedColor(rgb, 0);
    for (facets[span[0]..span[1]]) |*face| {
        const n = d.norm(normal.dir(face.n));
        const a = t.at(face.p[0]);
        // Keep shadow casters even when turned away from the viewer.
        if (d.dot(n, d.scene.eye - a) < 0 and d.dot(n, d.scene.daylight) < 0) continue;
        if (frame.count + 3 > d.vertexLimit) {
            frame.failure = "Scene exceeds the vertex buffer";
            return;
        }
        const channel = face.paint >> 24;
        const color = if (channel & 128 != 0) dye(face.paint, tint) else face.paint;
        const points = [3]d.V{ a, t.at(face.p[1]), t.at(face.p[2]) };
        inline for (0..3) |i| {
            frame.vertices[frame.count + i] = .{
                .p = points[i],
                .n = n,
                .rgba = color | 0xff000000,
                .kind = kinds[channel & 127],
                .uv = face.uv[i],
            };
        }
        frame.count += 3;
    }
}

test "scene uses aligned, textured triangles with known surface channels" {
    try std.testing.expectEqual(64, @sizeOf(Facet));
    for (bank.spans) |span| {
        try std.testing.expect(span[0] < span[1] and span[1] <= facets.len);
        for (facets[span[0]..span[1]]) |face| {
            try std.testing.expect((face.paint >> 24) & 127 < kinds.len);
            const p: d.V = face.p[0];
            const q: d.V = face.p[1];
            const r: d.V = face.p[2];
            try std.testing.expect(d.dot(d.cross(q - p, r - p), face.n) > 0);
            for (face.uv) |uv| try std.testing.expect(uv[0] > 0 and uv[1] > 0);
        }
    }
}
