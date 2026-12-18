const art = @import("art.zig");
const d = @import("draw.zig");
const r = @import("rules.zig");
const T = d.T;
const fl = d.fl;
const box = d.box;
const rect = d.rect;
pub const emblems = [r.maxPlayers][11]u16{
    .{ 0b10000000001, 0b10100000101, 0b01100100110, 0b00110101100, 0b00011111000, 0b11011111011, 0b01111111110, 0b00010101000, 0b00001110000, 0b00001110000, 0b00000100000 },
    .{ 0b10000000001, 0b11100000111, 0b11110101111, 0b01111111110, 0b00111111100, 0b11011111011, 0b01101110110, 0b00001110000, 0b00011011000, 0b00110001100, 0b00000100000 },
    .{ 0b00001110000, 0b00011111000, 0b00110111111, 0b00111110000, 0b01111110000, 0b01111111000, 0b11101111000, 0b11011110000, 0b10111100000, 0b00110110000, 0b01100011000 },
    .{ 0b10000000001, 0b11000000011, 0b11111111111, 0b01111111110, 0b01001110010, 0b00111111100, 0b00011011000, 0b00001110000, 0b00000100000, 0b00001110000, 0b00000100000 },
};

// The HUD keeps an eleven-pixel stamp. The same houses have reliefs on
// the physical dies, the door sign and the cloth inside the tavern.
const dieUnit = 0.037;
pub fn badge(t: T, id: usize, unit: f32, c: u32) void {
    const reliefs = [r.maxPlayers]art.Id{ .crest_stag, .crest_hawk, .crest_raven, .crest_wolf };
    art.tinted(t.scale(unit / dieUnit), reliefs[id], c);
}

pub fn crest(body: T, id: usize) void {
    art.tinted(body, .crest_die, r.colors[id]);
    // Each face is readable if the piece flips over.
    for ([_]T{ body, body.pitch(d.pi) }) |face|
        badge(face.move(0, 0.093, 0), id, dieUnit, 0xfff2bf);
}

pub fn coin(t: T, index: usize) void {
    switch (r.coinValues[index]) {
        1 => art.draw(t, .silver_one),
        3 => art.draw(t, .silver_three),
        else => unreachable,
    }
}

// Small open pixel rings swell from the head and pop into a pair of glints.
// They stay attached to the ale, and never float off a fallen tankard.
fn fizz(t: T) void {
    if (t.y[1] < 0.51) return;
    const time = d.scene.out.camera.eye[3];
    for (0..8) |i| {
        const k = d.rand(i + 191);
        const u = @mod(time * (0.78 + k * 0.61) + fl(i) * 0.377 + t.p[0] * 0.23, 1);
        if (u > 0.87) continue;
        const drift = 0.028 * @sin(fl(i) + u * 7);
        const origin = t.move(0.43 * (k - 0.5) + drift, 0.457 + u * (0.22 + d.rand(i + 9) * 0.24), 0.36 * (d.rand(i + 72) - 0.5)).p;
        const size = (0.008 + 0.007 * d.rand(i + 91)) * @min(1, 0.43 + u * 3);
        const puff = (T{ .p = origin, .x = d.scene.right, .y = d.scene.up, .z = -d.scene.front }).scale(size);
        if (u > 0.71) {
            for (r.sides) |s| rect(puff, s * (2.3 + (u - 0.71) * 14), s * 1.7, 0, 1.3, 1.3, 1, 0xffe2a1, .lit);
        } else {
            for (r.sides) |s| {
                const col: u32 = if (s > 0) 0xfffae2 else 0xffc35b;
                rect(puff, 0, 2 * s, 0, 3, 1, 1, col, .lit);
                rect(puff, -2 * s, 0, 0, 1, 3, 1, col, .lit);
            }
        }
    }
}

pub fn mug(t: T) void {
    art.draw(t, .tankard);
    fizz(t);
}

test "scene die footprints, silver values and tankard grip match the physical pieces" {
    const std = @import("std");
    const close = std.testing.expectApproxEqAbs;
    const shapes = @import("shapes.zig");
    const vertices = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(vertices);
    var frame = d.Frame{ .vertices = vertices.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    // Inspect both faces, including the one normally culled below the table.
    d.scene = .{ .out = &frame, .daylight = d.zero };
    defer d.scene = .{};
    for (0..r.tokenCount) |i| {
        const is_crest = i < r.coinStart;
        frame.count = 0;
        if (is_crest) crest(.{}, i) else coin(.{}, i - r.coinStart);
        var radius: f32 = 0;
        var high: f32 = 0;
        var low: f32 = 0;
        for (vertices[0..frame.count]) |vertex| {
            const x, const y, const z = vertex.p;
            radius = @max(radius, @sqrt(x * x + z * z));
            high = @max(high, y);
            low = @min(low, y);
        }
        const half: f32 = if (is_crest) r.crestHalf else r.coinHalf;
        try close(if (is_crest) r.radius else r.coinRadii[i - r.coinStart], radius, 1e-5);
        try close(half, high, 1e-5);
        try close(-half, low, 1e-5);
    }
    frame.count = 0;
    art.draw(.{}, .tankard);
    var base: f32 = 0;
    var back: f32 = 0;
    var inner: f32 = 1;
    var outer: f32 = 0;
    for (vertices[0..frame.count]) |vertex| {
        base = @min(base, vertex.p[1]);
        back = @min(back, vertex.p[0]);
        if (vertex.kind == d.fl(@backingInt(d.Mat.leather))) {
            inner = @min(inner, vertex.p[0]);
            outer = @max(outer, vertex.p[0]);
        }
    }
    try close(-shapes.cupBase, base, 1e-5);
    try close(-shapes.cupRadius, back, 1e-5);
    try close(shapes.grip, (inner + outer) * 0.5, 1e-5);
    try std.testing.expect(frame.failure == null);
}

pub const shard = @import("relic.zig").draw;

pub fn candle(t: T, time: f32, k: f32) void {
    art.draw(t, .wax_sconce);
    const flame = t.move(0.023 * @sin(9 * time + k), 0.625, 0).roll(0.07 * @sin(time * 5 + k));
    rect(flame, 0, -0.116, 0, 0.02, 0.08, 0.024, 0x55231c, .flat);
    box(flame, 0.117, 0.214, 0.126, 0xff9324, .ember);
    rect(flame, 0, 0.126, 0, 0.06, 0.09, 0.065, 0xffbc39, .lit);
    rect(flame, 0, -0.04, 0.044, 0.075, 0.134, 0.079, 0xfff6ab, .lit);
    if (@sin(3 * time + k) > 0) rect(flame, 0.05, 0.29 + 0.12 * @sin(3 * time + k), 0, 0.032, 0.04, 0.03, 0xffc245, .lit);
}
pub fn lamp(t: T, time: f32) void {
    art.draw(t, .house_chain);
    const phase = t.p[0] * 0.46 + t.p[2];
    const swing = t.move(0, 0.94, 0).roll(0.028 * @sin(time * 1.6 + phase)).move(0, -0.94, 0);
    const flicker = 0.043 * @sin(time * 4.1 + phase) + 0.021 * @sin(time * 7.4);
    const amber: u32 = @intFromFloat(220 + 245 * flicker);
    art.tinted(swing, .house_lantern, 0xff0077 | (amber << 8));
}

pub fn barrel(t: T) void {
    art.draw(t, .coopers_cask);
}
