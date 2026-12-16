// The table is dressed in canonical board space. Each path ends at the
// settled rigid body's pose, including the small tilt of stacked timbers.

const d = @import("draw.zig");
const r = @import("rules.zig");
const inn = @import("inn.zig");
const relic = @import("relic.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const fl = d.fl;
const ease = d.ease;

// The serving aisle runs down the left of the viewer's desk, between
// the near corner and the next stool. Rotate the whole path for each seat.
fn aisle(g: *const r.Game) T {
    return (T{}).yaw(r.bearings[g.localPlayer()]);
}
pub fn inRoom(g: *const r.Game, poseInBoard: T) T {
    const stage = r.stage(g);
    return .{ .p = stage.at(poseInBoard.p), .x = stage.dir(poseInBoard.x), .y = stage.dir(poseInBoard.y), .z = stage.dir(poseInBoard.z) };
}
pub fn serviceMark(g: *const r.Game) V {
    const mark = service(g, 0.70);
    return d.mix(mark.tray.p, mark.root.move(0, 4.8, 0).p, 0.5);
}
pub const flight = 0.72;
pub const trayScale = 0.62;
pub const Service = struct { root: T, tray: T, lean: f32, sweep: f32, step: f32 };
pub fn service(g: *const r.Game, time: f32) Service {
    const approach = ease(time / 0.69);
    const retreat = ease((time - 1.49) / 0.89);
    const travel = 1 - approach + retreat;
    const step = @sin(2 * d.tau * (approach - retreat)) * ease(travel * 3);
    const lean = ease((time - 0.29) / 0.45) * (1 - ease((time - 1.46) / 0.45));
    const sweep = ease((time - 0.61) / 0.82);
    const reach = @sin(sweep * d.pi);
    // Express room-sized strides in board space so the tray and the
    // departing coins can share their exact release frame.
    const root = aisle(g).scale(1.0 / inn.tableScale)
        .move(-inn.tableRadius - 1.04, @import("layout.zig").floor, inn.tableRadius - 0.08 + 2.84 * travel)
        .yaw(1.84 + 1.19 * (1 - approach) - 1.79 * retreat);
    const tray = root.move(-0.52, 3.39 + 0.16 * reach + 0.054 * step, 1.24 + 0.37 * lean)
        .pitch(0.055 + 0.15 * reach).roll(-0.08 * reach).scale(trayScale);
    return .{ .root = root, .tray = tray, .lean = lean, .sweep = sweep, .step = step };
}
pub fn trayCoin(tray: T, j: usize) T {
    const size = 0.78 * inn.tableScale / trayScale;
    return tray.move((fl(j % 2) - 0.5) * 0.68, 0.132 + size * r.coinHalf, (fl(j / 2) - 0.5) * 0.66).scale(size);
}

pub fn land(g: *const r.Game, index: usize) f32 {
    const b = g.bodies[index];
    return switch (b.kind) {
        .crest => 1.86 + fl(b.local) * 0.085,
        .coin => 1.45 + fl(b.local) * 0.13,
        .cup => 0,
        .shard => r.propTime + 0.033 * d.dot(b.pos(), aisle(g).x),
        .log => 1.08 + 0.031 * d.dot(b.pos(), aisle(g).x) + 0.38 * (b.pose.y + b.dim[1] * 0.5),
    };
}

fn hanging(at: T) T {
    const x = -at.x;
    var held = (T{ .x = x, .z = d.cross(x, d.Y) }).roll(-0.76).scale(inn.tableScale);
    held.p += at.p - relic.anchor(held);
    return held;
}

// During the spectral entrance these models fade with their owner.
pub fn wear(id: usize, pelvis: T, standing: f32) void {
    // Keep the belt behind the hip while passing the table edge.
    const hip = pelvis.yaw(-2.03 * standing);
    const waist = T{ .p = hip.at(v(-0.67, 0.24, 0.37)), .x = -hip.x, .z = hip.z };
    relic.draw(hanging(waist), id, false);
}

// A short fan out from the tray. Land exactly at the immutable board pose.
pub fn pose(g: *const r.Game, index: usize, time: f32) ?T {
    const b = g.bodies[index];
    const end = d.rigid(b.pose);
    const landing = land(g, index);
    const t = time - landing;
    if (t >= 0) return end;
    if (b.kind == .log or b.kind == .shard) {
        if (t <= -0.43) return null;
        // A wave fans out under the sweep. Keep the wood's proportions
        // while the upper courses settle onto the lower ones.
        const u = 1 + t / 0.43;
        const lift = @sin(u * d.pi);
        var part = end.yaw(0.12 * lift).scale(ease(u / 0.76));
        part.p[1] += (if (b.kind == .log) @as(f32, 0.34) else 0.61) * lift;
        return part;
    }
    // The tray stops drawing a coin at this exact instant, including if
    // departure freezes the scene on the release frame.
    const release = landing - flight;
    if (time < release) return null;
    const u = (time - release) / flight;
    const travel = ease(u);
    const arc = 4 * u * (1 - u);
    const tray = service(g, release).tray;
    const coin = b.kind == .coin;
    if (time == release) return if (coin) trayCoin(tray, b.local) else null;
    const start = if (coin) trayCoin(tray, b.local) else tray;
    const size = if (coin) 0.78 + 0.22 * travel else ease(u / 0.22);
    // Carry the tray's tilt through release, then unwind into the exact
    // settled orientation. The fan separates consecutive pieces in flight.
    const face = d.norm(d.mix(d.norm(start.y), end.y, travel));
    const twist = @import("std").math.atan2(d.dot(start.x, -end.z), d.dot(start.x, end.x));
    const axis = end.yaw((twist + d.tau) * (1 - travel)).x;
    const z = d.norm(d.cross(axis, face));
    const frame = T{ .x = d.cross(face, z), .y = face, .z = z };
    var piece = frame.pitch(0.52 * arc).scale(size);
    piece.p = d.mix(start.p, end.p, travel) + d.norm(tray.x) * s((fl(b.local) - 1.5) * arc * 0.44);
    piece.p[1] += arc * (1.42 + fl(b.local % 2) * 0.33);
    return piece;
}
