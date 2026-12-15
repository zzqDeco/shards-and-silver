// Local frames for the collision solids, silhouettes and camera sight lines.
// The generator exports the same frames as Jolt shape tables.
const d = @import("draw.zig");
const v = d.v;
const T = d.T;
pub const Part = struct {
    frame: T,
    half: d.V,
    cylinder: bool = false,
    pub fn at(part: Part, body: T) T {
        const p = part.frame;
        return .{ .p = body.at(p.p), .x = body.dir(p.x), .y = body.dir(p.y), .z = body.dir(p.z) };
    }
};
fn box(frame: T, half: d.V) Part {
    return .{ .frame = frame, .half = half };
}
fn round(frame: T, r: f32, halfH: f32) Part {
    return .{ .frame = frame, .half = v(r, halfH, r), .cylinder = true };
}
const origin = d.tr(0, 0, 0);
pub const cupRadius = 0.392;
pub const cupBase = 0.485;
pub const grip = 0.552;
pub const cup = [_]Part{ round(origin, cupRadius, cupBase), box(d.tr(grip, 0, 0), v(0.045, 0.2, 0.047)), lug(-1), link(-1), lug(1), link(1) };
fn lug(side: f32) Part {
    return box(d.tr(0.426, side * 0.269, 0), v(0.055, 0.063, 0.062));
}
fn link(side: f32) Part {
    return box(d.tr(0.496, side * 0.22, 0).roll(-side * 0.75), v(0.088, 0.04, 0.041));
}

pub const shortWidth: f32 = 1.52;
pub const longWidth: f32 = 1.78;
pub const height: f32 = 0.19;
pub const depth: f32 = 0.32;
pub const socket = 0.829;
pub fn small(len: f32) bool {
    return len == shortWidth;
}
pub fn base(t: T, len: f32) T {
    return (if (small(len)) t.yaw(d.pi) else t).move(0, -height / 2, 0);
}
fn tilt(foot: T, len: f32) T {
    return foot.move(-len * 0.325, 0, 0).roll(0.697).pitch(if (small(len)) 0.966 else -0.966);
}
fn stretch(len: f32) f32 {
    return if (small(len)) 0.85 else 1.13;
}
pub fn ornament(foot: T, len: f32) T {
    var axis = tilt(foot, len);
    axis.x *= d.s(stretch(len));
    return axis;
}
fn makeRelic(len: f32) [9]Part {
    const axis = tilt(base(origin, len), len);
    const k = stretch(len);
    // Keep the low banking edge clear of the raised decorative relief.
    const h = (0.83 * k - 0.50) / 2;
    var parts: [9]Part = undefined;
    parts[0] = box(origin, v(len / 2, height / 2, depth / 2));
    parts[1] = box(axis.move(0.50 + h, 0, 0), v(h, 0.15, 0.05));
    parts[2] = box(axis.move(socket * k, 0, 0), v(0.068 * k, 0.181, 0.095));
    for ([_]f32{ -1, 1 }, 0..) |side, i| {
        parts[3 + 2 * i] = box(axis.move(0.855 * k, side * 0.248, 0).roll(-side * 0.388), v(0.064 * k, 0.195, 0.071));
        parts[4 + 2 * i] = box(axis.move(0.947 * k, side * 0.429, 0), v(0.072 * k, 0.059, 0.081));
    }
    parts[7] = round(axis.move(1.114 * k, 0, 0).roll(-d.pi / 2), 0.068, 0.226 * k);
    parts[8] = box(axis.move(1.35 * k, 0, 0).roll(d.pi / 4), v(0.097 * k, 0.097, 0.07));
    return parts;
}
pub const shortRelic = makeRelic(shortWidth);
pub const longRelic = makeRelic(longWidth);
pub fn relic(len: f32) []const Part {
    return if (small(len)) &shortRelic else &longRelic;
}
