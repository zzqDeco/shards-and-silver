// Finite paths through the current poses, in table coordinates. A zero
// radius casts a sight line. A positive radius slides a flat crest at y=0.10.
const d = @import("draw.zig");
const r = @import("rules.zig");

pub fn blocks(b: r.Body, from: d.V, to: d.V, radius: f32) bool {
    return first(b, from, to, radius) != null;
}

pub fn first(b: r.Body, from: d.V, to: d.V, radius: f32) ?f32 {
    const t = d.rigid(b.pose);
    const round = b.kind == .coin or b.kind == .crest or b.kind == .cup;
    const start = if (radius == 0) from else d.v(from[0], 0.1, from[2]);
    const end = if (radius == 0) to else d.v(to[0], 0.1, to[2]);
    const travel = end - start;
    const half = if (round) d.v(0, b.dim[1] / 2, 0) else b.dim * d.s(0.5);
    const reach = if (round) b.dim[0] + radius else radius;
    const height = if (radius == 0) 0 else 0.1 * @abs(t.y[1]) + radius * @sqrt(t.y[0] * t.y[0] + t.y[2] * t.y[2]);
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
