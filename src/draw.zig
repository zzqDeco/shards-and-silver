const layout = @import("layout.zig");
pub const viewport = @import("viewport.zig");
// Immediate triangle batches shared by the two Apple targets. Y up, +Z faces the player.
pub const V = @Vector(3, f32);
pub const pi: f32 = 3.14159265;
pub const tau = 2 * pi;
pub const zero: V = .{ 0, 0, 0 };
pub const X: V = .{ 1, 0, 0 };
pub const Y: V = .{ 0, 1, 0 };
pub const Z: V = .{ 0, 0, 1 };
pub const vertexLimit = 1200000;
pub const Vertex = extern struct {
    p: [3]f32,
    n: [3]f32,
    rgba: u32,
    kind: f32,
    // (0, 0) selects the procedural surface. The UI keeps glyph UVs in n.
    uv: [2]u16 = .{ 0, 0 },
};
pub const instanceLimit = 4096;
pub const Instance = extern struct {
    x: [3]f32,
    y: [3]f32,
    z: [3]f32,
    p: [3]f32,
    rgba: u32,
    blend: [4]f32 = @splat(0),
    dx: [4]f32 = @splat(0),
    dy: [4]f32 = @splat(0),
    dz: [4]f32 = @splat(0),
};
pub const Batch = extern struct { firstIndex: u32, indexCount: u32, firstInstance: u32, instanceCount: u32, passes: u32 };
pub const MeshBank = extern struct { vertices: [*]const Vertex, indices: [*]const u32, vertexCount: u32, indexCount: u32 };
pub const Camera = extern struct { eye: [4]f32, right: [4]f32, up: [4]f32, front: [4]f32, key: [4]f32, fill: [4]f32 };
pub const Frame = extern struct {
    vertices: [*]Vertex,
    count: u32,
    split: u32,
    camera: Camera,
    quit: c_int,
    mouseLook: c_int = 0,
    walkTouch: c_int = 0,
    menuMask: u32 = 0,
    failure: ?[*:0]const u8 = null,
    instances: ?[*]const Instance = null,
    batches: ?[*]const Batch = null,
    instanceCount: u32 = 0,
    batchCount: u32 = 0,
};
pub const Input = extern struct {
    dt: f32,
    x: f32,
    y: f32,
    keys: u32,
    down: c_int,
    pressed: c_int,
    released: c_int,
    cancel: c_int,
    pressX: f32 = 0,
    pressY: f32 = 0,
    touch: c_int = 0,
    stickHeld: c_int = 0,
    stickX: f32 = 0,
    stickY: f32 = 0,
    stickStartX: f32 = 0,
    stickStartY: f32 = 0,
    wheel: f32 = 0,
    turn: f32 = 0,
    lift: f32 = 0,
    lookX: f32 = 0,
    lookY: f32 = 0,
    samples: ?[*]const Point = null,
    sampleCount: usize = 0,
    viewWidth: f32 = viewport.width,
    viewHeight: f32 = viewport.height,
};
pub const Hit = extern struct {
    x: f32 = 0,
    y: f32 = 0,
    z: f32 = 0,
    speed: f32 = 0,
    a: c_int = 0,
    b: c_int = 0,
    nx: f32 = 0,
    ny: f32 = 0,
    nz: f32 = 0,
    pub fn pos(h: Hit) V {
        return v(h.x, h.y, h.z);
    }
};
pub const Point = PointerSample;
pub const PointerSample = extern struct { x: f32, y: f32 };
pub const Pose = extern struct {
    x: f32,
    y: f32,
    z: f32,
    qx: f32,
    qy: f32,
    qz: f32,
    qw: f32,
    speed: f32,
    vx: f32 = 0,
    vy: f32 = 0,
    vz: f32 = 0,
    pub fn pos(p: Pose) V {
        return v(p.x, p.y, p.z);
    }
};
pub fn fl(i: anytype) f32 {
    return @floatFromInt(i);
}
pub fn v(x: f32, y: f32, z: f32) V {
    return .{ x, y, z };
}
pub fn s(f: f32) V {
    return @splat(f);
}
pub fn dot(a: V, b: V) f32 {
    return @reduce(.Add, a * b);
}
pub fn norm(a: V) V {
    const len = @sqrt(dot(a, a));
    return if (len == 0) zero else a / s(len);
}
pub fn cross(a: V, b: V) V {
    return v(a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]);
}
pub fn clamp(t: f32) f32 {
    return @min(1, @max(0, t));
}
pub fn ease(t: f32) f32 {
    const f = clamp(t);
    return f * f * (3 - 2 * f);
}
pub fn mix(a: V, b: V, t: f32) V {
    return a + (b - a) * s(t);
}
pub fn rand(k: usize) f32 {
    var u: u32 = @truncate(k +% 21);
    u = (u ^ (u >> 16)) *% 0x7feb352d;
    u = (u ^ (u >> 15)) *% 0x846ca68b;
    return fl((u ^ (u >> 16)) & 65535) / 65536;
}
pub const T = struct {
    p: V = zero,
    x: V = X,
    y: V = Y,
    z: V = Z,
    pub fn dir(t: T, b: V) V {
        return t.x * s(b[0]) + t.y * s(b[1]) + t.z * s(b[2]);
    }
    pub fn at(t: T, b: V) V {
        return t.p + t.dir(b);
    }
    pub fn move(t: T, a: f32, b: f32, c: f32) T {
        var r = t;
        r.p = t.at(v(a, b, c));
        return r;
    }
    pub fn scale(t: T, k: f32) T {
        var r = t;
        r.x *= s(k);
        r.y *= s(k);
        r.z *= s(k);
        return r;
    }
    pub fn yaw(t: T, k: f32) T {
        var r = t;
        r.x = t.dir(v(@cos(k), 0, -@sin(k)));
        r.z = t.dir(v(@sin(k), 0, @cos(k)));
        return r;
    }
    pub fn pitch(t: T, k: f32) T {
        var r = t;
        r.y = t.dir(v(0, @cos(k), @sin(k)));
        r.z = t.dir(v(0, -@sin(k), @cos(k)));
        return r;
    }
    pub fn roll(t: T, k: f32) T {
        var r = t;
        r.x = t.dir(v(@cos(k), @sin(k), 0));
        r.y = t.dir(v(-@sin(k), @cos(k), 0));
        return r;
    }
};
pub fn tr(x: f32, y: f32, z: f32) T {
    return .{ .p = v(x, y, z) };
}
fn rotate(p: Pose, a: V) V {
    const q = v(p.qx, p.qy, p.qz);
    const u = cross(q, a) * s(2);
    return a + u * s(p.qw) + cross(q, u);
}
pub fn rigid(p: Pose) T {
    return .{ .p = p.pos(), .x = rotate(p, X), .y = rotate(p, Y), .z = rotate(p, Z) };
}
pub const Context = struct {
    out: *Frame = undefined,
    eye: V = zero,
    right: V = X,
    up: V = Y,
    front: V = Z,
    focal: f32 = 1,
    daylight: V = sun,
};
// Exactly one output stream is bound during this frame. It preserves the
// projection of the last presented image until input has been consumed.
pub var scene = Context{};
fn four(p: V, w: f32) [4]f32 {
    return .{ p[0], p[1], p[2], w };
}
pub fn cameraRoll(frame: *Frame, from: V, target: V, zoom: f32, time: f32, bar: f32, shade: f32, center: V, rightHint: V) void {
    scene.out = frame;
    scene.daylight = sun;
    scene.out.count = 0;
    scene.out.split = 0;
    scene.eye = from;
    scene.front = norm(target - from);
    scene.right = rightHint;
    scene.up = cross(scene.right, scene.front);
    scene.focal = zoom;
    scene.out.camera = .{
        .eye = four(scene.eye, time),
        .right = four(scene.right, zoom),
        .up = four(scene.up, shade),
        .front = four(scene.front, 36),
        .key = four(mix(center + layout.tableKey, layout.key, bar), 1.96),
        .fill = four(mix(center + layout.tableFill, layout.fill, bar), 1.52),
    };
}
pub fn enterRoom(t: T) [4]V {
    const boardCamera: [4]V = .{ scene.eye, scene.right, scene.up, scene.front };
    scene.eye = t.at(scene.eye);
    scene.right = norm(t.dir(scene.right));
    scene.up = norm(t.dir(scene.up));
    scene.front = norm(t.dir(scene.front));
    const c = &scene.out.camera;
    c.eye = four(scene.eye, c.eye[3]);
    c.right = four(scene.right, scene.focal);
    c.up = four(scene.up, c.up[3]);
    c.front = four(scene.front, c.front[3]);
    return boardCamera;
}
pub fn exitRoom(t: T, boardCamera: [4]V) void {
    scene.daylight = v(dot(sun, t.x), dot(sun, t.y), dot(sun, t.z));
    scene.eye, scene.right, scene.up, scene.front = boardCamera;
}
pub fn toRoom(start: u32, t: T) void {
    const inv = s(1 / @sqrt(dot(t.x, t.x)));
    for (scene.out.vertices[start..scene.out.count]) |*vert| {
        vert.p = t.at(vert.p);
        vert.n = t.dir(vert.n) * inv;
    }
}
pub fn ray(p: Point) V {
    return norm(scene.front * s(scene.focal * viewport.cy) + scene.right * s(p.x - viewport.cx) + scene.up * s(viewport.cy - p.y));
}
pub fn visible(p: V) bool {
    const delta = p - scene.eye;
    const depth = dot(delta, scene.front);
    if (depth <= layout.near) return false;
    const scale = scene.focal * viewport.cy;
    return @abs(dot(delta, scene.right)) * scale < (viewport.fullWidth / 2) * depth and
        @abs(dot(delta, scene.up)) * scale < (viewport.fullHeight / 2) * depth;
}
pub fn project(p: V) Point {
    const delta = p - scene.eye;
    const k = scene.focal * viewport.cy / @max(0.01, dot(scene.front, delta));
    return .{ .x = viewport.cx + dot(delta, scene.right) * k, .y = viewport.cy - dot(delta, scene.up) * k };
}
pub fn packedColor(c: u32, alpha: u32) u32 {
    return ((c & 255) << 16) | (c & 0xff00) | ((c >> 16) & 255) | (alpha << 24);
}
pub const Mat = enum(u8) { flat, wood, metal, lit, ink, beam, stone, leather, cloth, wax, silver, ember, oak, brass, foam, plaster, inlay, pane, bone, enamel };
pub fn put(p: V, n: V, c: u32, k: f32) void {
    if (scene.out.count == vertexLimit) {
        scene.out.failure = "Scene exceeds the vertex buffer";
        return;
    }
    scene.out.vertices[scene.out.count] = .{ .p = p, .n = n, .rgba = c, .kind = k };
    scene.out.count += 1;
}
fn quadN(a: V, b: V, c: V, d: V, n: V, color: u32, mat: Mat, alpha: u32) void {
    const col = packedColor(color, alpha);
    const k = fl(@backingInt(mat));
    put(a, n, col, k);
    put(b, n, col, k);
    put(c, n, col, k);
    put(a, n, col, k);
    put(c, n, col, k);
    put(d, n, col, k);
}
pub fn quad(a: V, b: V, c: V, d: V, color: u32, mat: Mat) void {
    quadN(a, b, c, d, norm(cross(b - a, d - a)), color, mat, 255);
}
// The scene.eye and the fixed light in shaders/scene.glsl share a vertex stream.
// Include both silhouettes so orbiting the camera never rotates a shadow.
const sun = layout.sun;

pub fn box(t: T, w: f32, h: f32, l: f32, c: u32, m: Mat) void {
    const a = t.x * s(w * 0.5);
    const b = t.y * s(h * 0.5);
    const d = t.z * s(l * 0.5);
    const p = t.p;
    const tx = norm(t.x);
    const ty = norm(t.y);
    const tz = norm(t.z);
    const q = scene.eye - p;
    if (dot(tx, q) > 0 or dot(tx, scene.daylight) > 0) quadN(p + a - b + d, p + a - b - d, p + a + b - d, p + a + b + d, tx, c, m, 255);
    if (dot(tx, q) < 0 or dot(tx, scene.daylight) < 0) quadN(p - a - b - d, p - a - b + d, p - a + b + d, p - a + b - d, -tx, c, m, 255);
    if (dot(ty, q) > 0 or dot(ty, scene.daylight) > 0) quadN(p - a + b + d, p + a + b + d, p + a + b - d, p - a + b - d, ty, c, m, 255);
    if (dot(ty, q) < 0 or dot(ty, scene.daylight) < 0) quadN(p - a - b - d, p + a - b - d, p + a - b + d, p - a - b + d, -ty, c, m, 255);
    if (dot(tz, q) > 0 or dot(tz, scene.daylight) > 0) quadN(p - a - b + d, p + a - b + d, p + a + b + d, p - a + b + d, tz, c, m, 255);
    if (dot(tz, q) < 0 or dot(tz, scene.daylight) < 0) quadN(p + a - b - d, p - a - b - d, p - a + b - d, p + a + b - d, -tz, c, m, 255);
}
pub fn rect(t: T, x: f32, y: f32, z: f32, w: f32, h: f32, l: f32, c: u32, m: Mat) void {
    box(t.move(x, y, z), w, h, l, c, m);
}
pub fn circle(angle: f32) V {
    return v(@cos(angle), 0, @sin(angle));
}
pub fn tube(t: T, rb: f32, rt: f32, h: f32, steps: usize, c: u32, m: Mat) void {
    const b = t.p - t.y * s(h * 0.5);
    const top = t.p + t.y * s(h * 0.5);
    var a = t.x;
    const yn = norm(t.y);
    const q = scene.eye - t.p;
    const above = dot(q, yn) > 0 or dot(scene.daylight, yn) > 0;
    const below = dot(q, yn) < 0 or dot(scene.daylight, yn) < 0;
    const col = packedColor(c, 255);
    const k = fl(@backingInt(m));
    for (0..steps) |i| {
        const d = t.dir(circle(tau * fl(i + 1) / fl(steps)));
        const normal = norm((a + d) * s(h * 0.5) + t.y * s(rb - rt));
        if (dot(q, normal) > 0 or dot(scene.daylight, normal) > 0) quadN(b + a * s(rb), b + d * s(rb), top + d * s(rt), top + a * s(rt), normal, c, m, 255);
        if (above) {
            put(top, yn, col, k);
            put(top + a * s(rt), yn, col, k);
            put(top + d * s(rt), yn, col, k);
        }
        if (below) {
            put(b, -yn, col, k);
            put(b + a * s(rb), -yn, col, k);
            put(b + d * s(rb), -yn, col, k);
        }
        a = d;
    }
}
pub fn cyl(t: T, r: f32, h: f32, steps: usize, c: u32, m: Mat) void {
    tube(t, r, r, h, steps, c, m);
}
pub fn arc(t: T, r: f32, width: f32, steps: usize, c: u32, m: Mat, alpha: u32, skip: usize) void {
    var a = t.x;
    for (0..steps) |i| {
        const b = t.dir(circle(tau * fl(i + 1) / fl(steps)));
        if (skip == 0 or i % skip != 0) quadN(t.p + a * s(r), t.p + b * s(r), t.p + b * s(r - width), t.p + a * s(r - width), norm(t.y), c, m, alpha);
        a = b;
    }
}
pub fn shadow(t: T, rx: f32, rz: f32, alpha: u32) void {
    var a = t.x * s(rx);
    for (0..16) |i| {
        const b = t.dir(circle(tau * fl(i + 1) / 16) * v(rx, 0, rz));
        const col = packedColor(0x190d20, alpha);
        put(t.p, Y, col, 4);
        put(t.p + a, Y, col, 4);
        put(t.p + b, Y, col, 4);
        a = b;
    }
}
pub fn plane(x: f32, y: f32, w: f32, h: f32, c: u32, alpha: u32, k: f32) void {
    const col = packedColor(c, alpha);
    const a = v(x, y, 0);
    const b = v(x + w, y, 0);
    const e = v(x + w, y + h, 0);
    const d = v(x, y + h, 0);
    put(a, zero, col, k);
    put(b, X, col, k);
    put(e, X + Y, col, k);
    put(a, zero, col, k);
    put(e, X + Y, col, k);
    put(d, Y, col, k);
}
pub fn ui() void {
    scene.out.split = scene.out.count;
    plane(0, 0, viewport.width, viewport.height, 0xffffff, 255, -1);
}
pub fn fill(x: f32, y: f32, w: f32, h: f32, c: u32, alpha: u32) void {
    plane(x, y, w, h, c, alpha, 0);
}
pub fn line(x: f32, y: f32, x2: f32, y2: f32, width: f32, c: u32, alpha: u32) void {
    const a = v(x, y, 0);
    const b = v(x2, y2, 0);
    const d = norm(v(y - y2, x2 - x, 0)) * s(width * 0.5);
    quadN(a - d, b - d, b + d, a + d, zero, c, .flat, alpha);
}

test "procedural and UI vertices clear model UVs and the next frame clears the UI split" {
    const std = @import("std");
    defer scene = .{};
    var vertices: [12]Vertex = undefined;
    for (&vertices) |*vert| vert.uv = .{ 123, 456 };
    var frame: Frame = .{ .vertices = &vertices, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    cameraRoll(&frame, zero, Z, 1, 0, 0, 0, zero, X);
    quad(zero, X, X + Y, Y, 0xffffff, .pane);
    ui();
    try std.testing.expect(frame.split == 6 and frame.count == 12);
    for (vertices) |vert| try std.testing.expect(vert.uv[0] == 0 and vert.uv[1] == 0);
    cameraRoll(&frame, zero, Z, 1, 0, 0, 0, zero, X);
    try std.testing.expect(frame.split == 0 and frame.count == 0);
}

test "boxes behind eye still supply light-facing geometry and overflow stops writes" {
    const std = @import("std");
    var vertices: [36]Vertex = undefined;
    var frame: Frame = .{ .vertices = &vertices, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    cameraRoll(&frame, zero, Z, 1, 0, 0, 0, zero, X);
    box(tr(0, 0, -8), 1, 1, 1, 0xffffff, .wood);
    try std.testing.expect(frame.count >= 18);
    var lightFaces: usize = 0;
    for (vertices[0..frame.count]) |vert| if (dot(vert.n, sun) > 0) {
        lightFaces += 1;
    };
    try std.testing.expectEqual(@as(usize, 18), lightFaces);
    frame.count = vertexLimit;
    put(zero, zero, 0, 0);
    try std.testing.expect(frame.failure != null and frame.count == vertexLimit);
    scene = .{};
}

test "camera picking and clipping agree at the logical center and overscan edges" {
    const expect = @import("std").testing.expect;
    defer scene = .{};
    scene = .{ .eye = v(1, 2, 3), .focal = 1.37 };
    const center = project(scene.eye + scene.front);
    try expect(center.x == viewport.cx and center.y == viewport.cy);
    for ([_]Point{
        .{ .x = viewport.left + 1, .y = viewport.top + 1 },
        .{ .x = viewport.width - viewport.left - 1, .y = viewport.height - viewport.top - 1 },
    }) |pixel| {
        const p = scene.eye + ray(pixel);
        const hit = project(p);
        try expect(visible(p));
        try expect(@abs(hit.x - pixel.x) < 0.001 and @abs(hit.y - pixel.y) < 0.001);
    }
    try expect(!visible(scene.eye + ray(.{ .x = viewport.left - 1, .y = viewport.cy })));
    try expect(!visible(scene.eye + ray(.{ .x = viewport.cx, .y = viewport.top - 1 })));
}
