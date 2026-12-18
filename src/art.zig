// Meshes live in local coordinates. Physics, animation and input use their
// original frames, independent of the camera and the selected level of detail.
const std = @import("std");
const bank = @import("collection");
const d = @import("draw.zig");
const layout = @import("layout.zig");
pub const Id = bank.Id;
const vertices = std.mem.bytesAsSlice(d.Vertex, &bank.vertices);
const indices = std.mem.bytesAsSlice(u32, &bank.indices);
const V = d.V;

export fn game_meshes(out: *d.MeshBank) void {
    out.* = .{ .vertices = vertices.ptr, .indices = indices.ptr, .vertexCount = vertices.len, .indexCount = indices.len };
}

const color = 1;
const shadow = 2;
const late = 4;
const coarse = 8;
const keyCount = 16 * bank.catalog.len;
const Request = struct { key: usize, instance: d.Instance };
const Queue = struct {
    requests: [d.instanceLimit]Request = undefined,
    instances: [d.instanceLimit]d.Instance = undefined,
    batches: [keyCount]d.Batch = undefined,
    counts: [keyCount]u32 = @splat(0),
    count: u32 = 0,
    // Only static background objects use a coarser mesh. Remember their
    // previous band so a small camera motion won't flip it every frame.
    band: [d.instanceLimit]struct { id: Id, pos: V, far: bool } = undefined,
    previous: u32 = 0,
};
var queue = Queue{};
var collecting = false;
// Spectral arrivals are colored per vertex for a fraction of a second.
pub var immediate = false;
pub var blockers = false;
pub var stage: ?d.T = null;

pub fn begin() void {
    queue.previous = queue.count;
    queue.count = 0;
    collecting = true;
}

pub fn finish(frame: *d.Frame) void {
    collecting = false;
    var first: u32 = 0;
    var batch: u32 = 0;
    for (&queue.counts, 0..) |*count, key| {
        if (count.* == 0) continue;
        const mesh = bank.catalog[key / 16];
        const start = if (key & coarse != 0) mesh.end else mesh.start;
        const end = if (key & coarse != 0) mesh.far else mesh.end;
        queue.batches[batch] = .{
            .firstIndex = start,
            .indexCount = end - start,
            .firstInstance = first,
            .instanceCount = count.*,
            .passes = @intCast(key & 7),
        };
        first += count.*;
        count.* = first;
        batch += 1;
    }
    // Scatter in reverse to keep stable order within each mesh.
    var i = queue.count;
    while (i != 0) {
        i -= 1;
        const req = &queue.requests[i];
        queue.counts[req.key] -= 1;
        queue.instances[queue.counts[req.key]] = req.instance;
    }
    @memset(&queue.counts, 0);
    frame.instances = &queue.instances;
    frame.batches = &queue.batches;
    frame.instanceCount = queue.count;
    frame.batchCount = batch;
}

fn vec(a: [4]f32) V {
    return .{ a[0], a[1], a[2] };
}

// Conservatively project the object's enclosing sphere, including shear.
// Shadow space has a different origin and never follows the viewer.
fn passes(center: V, half: V, depth: f32, cam: *const d.Camera) usize {
    const radius = @sqrt(d.dot(half, half));
    const offset = center - vec(cam.eye);
    const scale = cam.right[3];
    const aspectX = @as(f32, d.viewport.fullWidth) / d.viewport.height;
    const aspectY = @as(f32, d.viewport.fullHeight) / d.viewport.height;
    const visible = depth + radius > layout.near and
        @abs(d.dot(offset, vec(cam.right))) * scale < depth * aspectX + radius * @sqrt(aspectX * aspectX + scale * scale) and
        @abs(d.dot(offset, vec(cam.up))) * scale < depth * aspectY + radius * @sqrt(aspectY * aspectY + scale * scale);
    const ray = layout.sun / d.s(layout.sun[1]);
    const light = center - ray * d.s(center[1]) - layout.shadowCenter;
    const bound = layout.shadowExtent + half + @abs(ray) * d.s(half[1]);
    const casts = @abs(light[0]) <= bound[0] and @abs(light[2]) <= bound[2] and
        center[1] - half[1] <= layout.shadowCenter[1] and
        center[1] + half[1] >= layout.shadowCenter[1] - layout.shadowExtent[1];
    return (if (visible) @as(usize, color) else 0) | (if (casts) @as(usize, shadow) else 0);
}

// The vertex in bind space shares the primary joint and its neighbour.
// Weights are affine along a local axis. The two weights always sum to 1.
const Skin = struct {
    other: d.T,
    gradient: V,
    bias: f32,

    fn factor(self: Skin, p: V, material: f32) f32 {
        if (material != @backingInt(d.Mat.leather) and material != @backingInt(d.Mat.cloth) and material != @backingInt(d.Mat.flat)) return 0;
        return std.math.clamp(d.dot(self.gradient, p) + self.bias, 0, 1);
    }

    fn point(self: Skin, t: d.T, p: V, material: f32) V {
        return d.mix(t.at(p), self.other.at(p), self.factor(p, material));
    }
};

fn column(v: V, w: f32) [4]f32 {
    return .{ v[0], v[1], v[2], w };
}

fn submit(local: d.T, id: Id, rgb: u32, skin: ?Skin, channels: usize) void {
    const cam = &d.scene.out.camera;
    const t = if (stage) |board| @import("rig.zig").compose(board, local) else local;
    const mesh = bank.catalog[@backingInt(id)];
    const p = t.at(mesh.center);
    var half = @abs(t.x) * d.s(mesh.half[0]) + @abs(t.y) * d.s(mesh.half[1]) + @abs(t.z) * d.s(mesh.half[2]);
    var instance = d.Instance{ .x = t.x, .y = t.y, .z = t.z, .p = t.p, .rgba = d.packedColor(rgb, if (blockers) 36 else 255) };
    if (skin) |joint| {
        const other = if (stage) |board| @import("rig.zig").compose(board, joint.other) else joint.other;
        const dp = other.p - t.p;
        instance.blend = column(joint.gradient, joint.bias);
        instance.dx = column(other.x - t.x, dp[0]);
        instance.dy = column(other.y - t.y, dp[1]);
        instance.dz = column(other.z - t.z, dp[2]);
        // Enclose both endpoints of the blend in the culling bounds.
        const extent = @abs(other.x) * d.s(mesh.half[0]) + @abs(other.y) * d.s(mesh.half[1]) + @abs(other.z) * d.s(mesh.half[2]);
        half = @max(half, extent + @abs(other.at(mesh.center) - p));
    }
    const depth = d.dot(p - vec(cam.eye), vec(cam.front));
    var mask = passes(p, half, depth, cam) & channels;
    if (mask == 0) return;
    const i = queue.count;
    if (i == d.instanceLimit) {
        d.scene.out.failure = "Model instance capacity exceeded";
        return;
    }
    const prev = &queue.band[i];
    var far = false;
    if (mesh.end != mesh.far and depth > 0) {
        const stay = i < queue.previous and prev.id == id and @reduce(.And, prev.pos == t.p) and prev.far;
        const radiusPixels = @sqrt(d.dot(half, half)) * cam.right[3] * d.viewport.cy / depth;
        far = radiusPixels < (if (stay) @as(f32, 26) else 20);
        if (far) mask |= coarse;
    }
    prev.* = .{ .id = id, .pos = t.p, .far = far };
    if (blockers and mask & color != 0) mask |= late;
    const key = @as(usize, @backingInt(id)) * 16 + mask;
    queue.requests[i] = .{ .key = key, .instance = instance };
    queue.counts[key] += 1;
    queue.count += 1;
}

pub fn draw(t: d.T, id: Id) void {
    tinted(t, id, 0xffffff);
}

// First-person headgear surrounds the eye. It belongs to the light's view
// of the knight but must never intersect the near plane of the color pass.
pub fn cast(t: d.T, id: Id) void {
    if (!collecting) return;
    // The light volume stops below the rafters. Shift tall plumes along
    // the light ray just enough to preserve their whole floor silhouette.
    const mesh = bank.catalog[@backingInt(id)];
    const top = t.at(mesh.center)[1] + d.dot(@abs(d.v(t.x[1], t.y[1], t.z[1])), mesh.half);
    var caster = t;
    caster.p -= layout.sun * d.s(@max(0, top - layout.shadowCenter[1]) / layout.sun[1]);
    submit(caster, id, 0xffffff, null, shadow);
}

fn dye(paint: u32, tint: u32) u32 {
    var colorOut: u32 = 0;
    inline for (.{ 0, 8, 16 }) |k| {
        const a = (paint >> k) & 255;
        const b = (tint >> k) & 255;
        colorOut |= ((a * b + 127) / 255) << k;
    }
    return colorOut;
}

pub fn tinted(t: d.T, id: Id, rgb: u32) void {
    emit(t, id, rgb, null);
}

pub fn flex(t: d.T, id: Id, other: d.T, gradient: V, bias: f32) void {
    emit(t, id, 0xffffff, .{ .other = other, .gradient = gradient, .bias = bias });
}

fn emit(t: d.T, id: Id, rgb: u32, skin: ?Skin) void {
    if (collecting and !immediate) return submit(t, id, rgb, skin, color | shadow);
    // Per-vertex effects and geometry probes share the actual indexed bank.
    const x = d.cross(t.y, t.z);
    const normal = (d.T{ .x = x, .y = d.cross(t.z, t.x), .z = d.cross(t.x, t.y) }).scale(if (d.dot(x, t.x) < 0) -1 else 1);
    const frame = d.scene.out;
    const mesh = bank.catalog[@backingInt(id)];
    const tint = d.packedColor(rgb, 0);
    var start = mesh.start;
    while (start < mesh.end) : (start += 3) {
        const a = vertices[indices[start]];
        var n = d.norm(normal.dir(a.n));
        const origin = if (skin) |joint| joint.point(t, a.p, a.kind) else t.at(a.p);
        if (skin) |joint| {
            const b = joint.point(t, vertices[indices[start + 1]].p, a.kind);
            const c = joint.point(t, vertices[indices[start + 2]].p, a.kind);
            const face = d.cross(b - origin, c - origin);
            if (d.dot(face, face) > 0) n = d.norm(if (d.dot(x, t.x) < 0) -face else face);
        }
        if (d.dot(n, d.scene.eye - origin) < 0 and d.dot(n, d.scene.daylight) < 0) continue;
        if (frame.count + 3 > d.vertexLimit) {
            frame.failure = "Scene exceeds the vertex buffer";
            return;
        }
        const paint = if (a.rgba >> 24 == 0) dye(a.rgba, tint) else a.rgba;
        for (indices[start..][0..3]) |index| {
            const v = vertices[index];
            frame.vertices[frame.count] = .{ .p = if (skin) |joint| joint.point(t, v.p, a.kind) else t.at(v.p), .n = n, .rgba = paint | 0xff000000, .kind = a.kind, .uv = v.uv };
            frame.count += 1;
        }
    }
}

test "scene indexed bank preserves textured triangles and shader material IDs" {
    const expect = std.testing.expect;
    inline for (bank.materials, 0..) |name, i| try expect(@backingInt(@field(d.Mat, name)) == i);
    try expect(@sizeOf(d.Vertex) == 36);
    for (bank.catalog) |mesh| {
        try expect(mesh.start < mesh.end and mesh.end <= mesh.far and mesh.far <= indices.len);
        var i = mesh.start;
        while (i < mesh.far) : (i += 3) {
            const a = vertices[indices[i]];
            const p: V = a.p;
            const q: V = vertices[indices[i + 1]].p;
            const r: V = vertices[indices[i + 2]].p;
            if (i < mesh.end) try expect(d.dot(d.cross(q - p, r - p), a.n) > 0);
            for (indices[i..][0..3]) |j| {
                try expect(vertices[j].kind == a.kind and a.kind < bank.materials.len);
                try expect(vertices[j].uv[0] > 0 and vertices[j].uv[1] > 0);
            }
        }
    }
}

test "scene mesh batches retain offscreen casters and separate camera occluders" {
    const expect = std.testing.expect;
    var frame = d.Frame{ .vertices = undefined, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    defer d.scene = .{};
    d.cameraRoll(&frame, d.zero, -d.Z, 1.6, 0, 0, 0, d.zero, d.X);
    begin();
    draw(d.tr(0, 0, -2), .silver_three);
    draw(d.tr(0, 0, -3), .silver_three);
    draw(d.tr(0, 0, 4), .silver_three);
    draw(d.tr(150, 0, 4), .silver_three);
    blockers = true;
    draw(d.tr(0, 0, -2), .silver_three);
    blockers = false;
    finish(&frame);
    try expect(frame.instanceCount == 4 and frame.batchCount == 3);
    try expect(frame.batches.?[0].passes == shadow);
    try expect(frame.batches.?[1].instanceCount == 2);
    try expect(frame.instances.?[3].rgba >> 24 == 36);
}

test "scene flexible joints keep the pad and hard trim locked to their primary bone" {
    const expect = std.testing.expect;
    const skin = Skin{ .other = d.tr(1, 0, 0), .gradient = -d.Z * d.s(6), .bias = 0.31 };
    const pad = d.Z * d.s(0.116);
    try expect(@reduce(.And, skin.point(.{}, pad, @backingInt(d.Mat.flat)) == pad));
    try expect(skin.point(.{}, d.zero, @backingInt(d.Mat.leather))[0] == 0.31);
    try expect(skin.point(.{}, d.zero, @backingInt(d.Mat.cloth))[0] == 0.31);
    inline for (.{ d.Mat.brass, d.Mat.metal, d.Mat.inlay }) |mat| try expect(skin.point(.{}, d.zero, @backingInt(mat))[0] == 0);
}
