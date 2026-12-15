const shapes = @import("shapes.zig");
// The table is dressed in canonical board space. Each path ends at the
// settled rigid body's pose, including the small tilt of stacked timbers.

const d = @import("draw.zig");
const r = @import("rules.zig");
const relic = @import("relic.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const fl = d.fl;
const ease = d.ease;

// The unoccupied far corner is clear of the knights for every seat.
pub fn serviceMark(g: *const r.Game) V {
    const corner: f32 = if (g.localPlayer() == 1) r.halfL else -r.halfL;
    return v(-3.6, 0.73, corner);
}
pub const flight = 0.72;
pub const Service = struct { root: T, tray: T, lean: f32, sweep: f32 };
pub fn service(g: *const r.Game, time: f32) Service {
    const lean = d.ease((time - 0.03) / 0.61) * (1 - d.ease((time - 1.64) / 0.77));
    const sweep = d.ease((time - 0.58) / 0.85);
    const dir: f32 = if (g.localPlayer() == 1) -1 else 1;
    const root = T{ .p = serviceMark(g) + v(-1.78 * (1 - lean), -3.19 - 1.49 * (1 - lean), -dir * (0.89 + 0.66 * (1 - lean))), .x = d.X * s(dir), .z = d.Z * s(dir) };
    return .{ .root = root, .tray = root.move(-0.41, 3.17, 1.54).pitch(0.17 * @sin(sweep * d.pi)), .lean = lean, .sweep = sweep };
}
pub fn trayCoin(tray: T, j: usize) T {
    return tray.move((fl(j % 2) - 0.5) * 0.62, 0.16, (fl(j / 2) - 0.5) * 0.54).scale(0.69);
}
pub fn land(g: *const r.Game, index: usize) f32 {
    const b = g.bodies[index];
    return switch (b.kind) {
        .crest => 1.86 + fl(b.local) * 0.085,
        .coin => 1.45 + fl(b.local) * 0.13,
        .cup => 0,
        .shard => r.propTime + 0.033 * b.pose.x,
        .log => 1.08 + 0.031 * b.pose.x + 0.38 * (b.pose.y + b.dim[1] * 0.5),
    };
}

fn attach(frame: T, width: f32, at: V) T {
    var held = frame;
    held.p += at - relic.anchor(frame, width);
    return held;
}

fn hanging(at: T, width: f32) T {
    const side: f32 = if (shapes.small(width)) -1 else 1;
    const x = at.x * s(side);
    const t = T{ .x = x, .z = d.cross(x, d.Y) };
    return attach(t.roll(side * 0.76), width, at.p);
}

// During the spectral entrance these models fade with their owner.
pub fn wear(id: usize, base: T, standing: f32) void {
    // Keep the belt behind the hip while passing the table edge.
    const hip = base.yaw(-2.03 * standing);
    const waist = T{ .p = hip.at(v(-0.78, 1.90 + 0.459 * standing, 0.55)), .x = -hip.x, .z = hip.z };
    const width = r.shardWidths[id];
    relic.draw(hanging(waist, width), id, false);
}

pub const Hand = struct { wrist: T, reach: f32, grip: f32 };
// A short fan out from the tray. Land exactly at the immutable board pose.
pub fn pose(g: *const r.Game, index: usize, time: f32) ?T {
    const b = g.bodies[index];
    const end = d.rigid(b.pose);
    const t = time - land(g, index);
    if (t >= 0) return end;
    if (b.kind == .log or b.kind == .shard) {
        if (t <= -0.43) return null;
        const amount = ease(1 + t / 0.43);
        var part = end;
        part.y *= s(amount);
        part.p[1] *= amount;
        return part;
    }
    if (t <= -flight) return null;
    const u = ease(1 + t / flight);
    const tray = service(g, land(g, index) - flight).tray;
    const start = if (b.kind == .coin) trayCoin(tray, b.local) else tray;
    const size = if (b.kind == .coin) 0.69 + 0.31 * u else ease((t + flight) / 0.14);
    var piece = end.yaw((u - 1) * 2.6).scale(size);
    piece.p = d.mix(start.p, end.p, u);
    piece.p[1] += @sin(u * d.pi) * 1.39;
    return piece;
}
