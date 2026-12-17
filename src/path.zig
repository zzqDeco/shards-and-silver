// Finite paths through the current poses, in table coordinates. A zero
// radius casts a sight line. A positive radius slides a flat crest at y=0.10.
const d = @import("draw.zig");
const r = @import("rules.zig");

pub fn first(b: r.Body, from: d.V, to: d.V, radius: f32) ?f32 {
    var parts = b.solids();
    var closest: ?f32 = null;
    while (parts.next()) |part| {
        const hit = intersect(part, from, to, radius) orelse continue;
        if (closest == null or hit < closest.?) closest = hit;
    }
    return closest;
}

pub fn intersect(part: @import("shapes.zig").Part, from: d.V, to: d.V, radius: f32) ?f32 {
    const t = part.frame;
    // A raised guard may obscure the view while leaving the shot clear underneath.
    if (radius > 0 and @abs(t.p[1] - r.crestHalf) > r.crestHalf + part.extent(d.Y)) return null;
    const start = if (radius == 0) from else d.v(from[0], r.crestHalf, from[2]);
    const end = if (radius == 0) to else d.v(to[0], r.crestHalf, to[2]);
    const travel = end - start;
    const half = if (part.cylinder) d.v(0, part.half[1], 0) else part.half;
    const reach = if (part.cylinder) part.half[0] + radius else radius;
    const height = if (radius == 0) 0 else r.crestHalf * @abs(t.y[1]) + radius * @sqrt(t.y[0] * t.y[0] + t.y[2] * t.y[2]);
    const bounds: [3]f32 = half + d.v(reach, height, reach);

    // Each beam has its own local axes. A gap under a lintel stays open
    // even if it projects directly across the shot in the overhead view.
    var enter: f32 = 0;
    var leave: f32 = 1;
    for ([_]d.V{ t.x, t.y, t.z }, 0..) |axis, i| {
        const a = d.dot(start - t.p, axis);
        const speed = d.dot(travel, axis);
        if (speed == 0) {
            if (@abs(a) > bounds[i]) return null;
            continue;
        }
        const u = (-bounds[i] - a) / speed;
        const w = (bounds[i] - a) / speed;
        enter = @max(enter, @min(u, w));
        leave = @min(leave, @max(u, w));
        if (enter > leave) return null;
    }
    if (reach == 0) return enter;

    // Round off the corners of the expanded rectangle. For cylinders the
    // rectangle shrinks to a point, giving the usual line-circle equation.
    const p = start + travel * d.s(enter) - t.p;
    const local = d.v(d.dot(p, t.x), 0, d.dot(p, t.z));
    const delta = local - @min(half, @max(-half, local));
    const direction = d.v(d.dot(travel, t.x), 0, d.dot(travel, t.z));
    const gap = d.dot(delta, delta) - reach * reach;
    const approach = -d.dot(delta, direction);
    if (gap <= 0) {
        // A crest resting against a piece can still travel away from it.
        if (radius > 0 and enter == 0 and approach <= 0) return null;
        return enter;
    }
    if (approach <= 0) return null;
    const speed2 = d.dot(direction, direction);
    const discriminant = approach * approach - speed2 * gap;
    if (discriminant < 0) return null;
    const time = enter + gap / (approach + @sqrt(discriminant));
    return if (time <= leave) time else null;
}
