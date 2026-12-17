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
    pub fn extent(part: Part, axis: d.V) f32 {
        const t = part.frame;
        const q = @abs(v(d.dot(axis, t.x), d.dot(axis, t.y), d.dot(axis, t.z)));
        if (!part.cylinder) return d.dot(q, part.half);
        return part.half[0] * @sqrt(q[0] * q[0] + q[2] * q[2]) + part.half[1] * q[1];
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

pub const width: f32 = 1.52;
pub const height: f32 = 0.19;
pub const depth: f32 = 0.32;
pub const socket = 0.829;
pub const breachX = -width * 0.325;
const stretch: f32 = 0.85;
pub fn base(t: T) T {
    return t.yaw(d.pi).move(0, -height / 2, 0);
}
fn tilt(foot: T) T {
    return foot.move(breachX, 0, 0).roll(0.697).pitch(0.966);
}
pub fn ornament(foot: T) T {
    var axis = tilt(foot);
    axis.x *= d.s(stretch);
    return axis;
}
fn makeRelic() [9]Part {
    const axis = tilt(base(origin));
    const k = stretch;
    // Keep the low banking edge clear of the raised decorative relief.
    const h = (0.83 * k - 0.50) / 2;
    var parts: [9]Part = undefined;
    parts[0] = box(origin, v(width / 2, height / 2, depth / 2));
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
pub const relic = makeRelic();
