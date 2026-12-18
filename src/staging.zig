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

// The seated knight carries the same sword from belt to board. Keep its
// orientation and grip in board space so all four views share the impact.
pub const drawStart = 0.12;
pub const letGo = 0.98;

fn handle(at: T) V {
    return @import("shapes.zig").ornament(@import("shapes.zig").base(at)).at(v(1.114, 0, 0));
}

fn sword(id: usize, end: T, landing: f32, time: f32) T {
    const seat = (T{ .p = r.seats[id] }).yaw(r.bearings[id]);
    const raise = ease((time - drawStart) / 0.58);
    const reach = ease((time - 0.47) / 0.48);
    const strike = d.clamp((time - 0.77) / (landing - 0.77));
    const k = strike * strike;
    const palm = seat.move(1.96 + 0.46 * reach, 4.52 + 5.35 * raise, -1.22 - 2.30 * reach);
    var blade = end.yaw((-1.05 - 0.89 * raise) * (1 - ease(strike)))
        .roll((0.43 - 0.45 * raise) * (1 - k)).pitch(0.19 * (1 - k));
    blade.p += d.mix(palm.p, handle(end), k) - handle(blade);
    return blade;
}

// Express the right gauntlet in room coordinates for the observing seats.
pub fn swordHand(g: *const r.Game, id: usize, time: f32) ?T {
    if (time < drawStart or time > letGo) return null;
    const index = r.propIndex(id);
    const at = sword(id, d.rigid(g.bodies[index].pose), land(g, index), time);
    const shapes = @import("shapes.zig");
    const shaft = shapes.ornament(shapes.base(at));
    const stage = r.stage(g);
    const x = d.norm(stage.dir(shaft.x));
    const along = stage.dir(@import("journey.zig").inward(id));
    const y = d.norm(d.cross(along, x));
    return .{ .p = stage.at(handle(at)), .x = x, .y = y, .z = d.cross(x, y) };
}

// A short fan out from the tray. Land exactly at the immutable board pose.
pub fn pose(g: *const r.Game, index: usize, time: f32) ?T {
    const b = g.bodies[index];
    const end = d.rigid(b.pose);
    const landing = land(g, index);
    const t = time - landing;
    if (t >= 0) return end;
    if (b.kind == .shard and b.local < g.players and (!g.training or b.local == g.localPlayer())) {
        // At the transition the scabbard is still below the rail. Start
        // emitting the blade when the fingers actually pull the hilt free.
        if (time < drawStart) return null;
        return sword(b.local, end, landing, time);
    }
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

test "scene all sword grips track a carried blade and finish at the original rigid pose" {
    const std = @import("std");
    for (r.maps, 0..) |map, index| {
        for (0..r.maxPlayers) |viewer| {
            var g = r.Game{ .table = index, .players = 4, .role = @intCast(viewer + 1) };
            for (map.shards, 0..) |point, id| {
                const i = r.propIndex(id);
                const end = d.Pose{ .x = point[0], .y = @import("shapes.zig").height / 2, .z = point[2], .qw = @cos(point[1] / 2), .qx = 0, .qy = @sin(point[1] / 2), .qz = 0, .speed = 0 };
                g.bodies[i] = .{ .id = @intCast(i), .kind = .shard, .local = id, .dim = d.Y, .pose = end };
                for ([_]f32{ drawStart, 0.46, 0.74, letGo }) |time| {
                    const hand = swordHand(&g, id, time).?;
                    const delta = hand.p - r.stage(&g).at(handle(pose(&g, i, time).?));
                    try std.testing.expect(d.dot(delta, delta) < 1e-8);
                    try std.testing.expectApproxEqAbs(@as(f32, 1), d.dot(d.cross(hand.x, hand.y), hand.z), 1e-5);
                }
                const planted = land(&g, i);
                try std.testing.expectEqualDeep(d.rigid(end), pose(&g, i, planted).?);
                const last = pose(&g, i, planted - 0.00001).?.p - end.pos();
                try std.testing.expect(d.dot(last, last) < 1e-6);
            }
        }
    }
}
