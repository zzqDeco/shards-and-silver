// Room-scale body for the local seat. Keep +Z forward and +X to the
// wearer's left, the same convention as the other knights.
const std = @import("std");
const d = @import("draw.zig");
const art = @import("art.zig");
const journey = @import("journey.zig");
const knights = @import("knights.zig");
const inn = @import("inn.zig");
const layout = @import("layout.zig");
const r = @import("rules.zig");
const rig = @import("rig.zig");
const v = d.v;
const s = d.s;
const T = d.T;
const V = d.V;

const Leg = struct { knee: V, ankle: V, boot: T };
const Gait = struct { stride: f32, phase: f32, axis: V };

fn motion(g: *const r.Game) Gait {
    if (g.phase == .opening) {
        const approach = d.ease(g.time / 1.36);
        const through = d.ease((g.time - 1.52) / 2.60);
        return .{
            .stride = @min(1, @sin(approach * d.pi) + @sin(through * d.pi)),
            .phase = g.time * (d.pi / 0.46),
            .axis = d.Z,
        };
    }
    return .{ .stride = g.inn.stride, .phase = g.inn.gait, .axis = g.inn.strideAxis };
}

fn local(base: T, p: V) V {
    const q = p - base.p;
    return v(d.dot(q, base.x), d.dot(q, base.y), d.dot(q, base.z));
}

fn leg(g: *const r.Game, base: T, side: f32, sit: f32, low: bool) Leg {
    // Counter-swing with the opposite glove. Swing the foot through on the
    // rising half of its arc, with a flat, planted sole on the other half.
    const walk = motion(g);
    const weight = walk.stride * (1 - sit);
    const forward = side * @sin(walk.phase) * weight;
    const lift = @max(0, side * @cos(walk.phase)) * weight;
    const delta = walk.axis * v(0.12, 0, 0.57) * s(forward);
    const stance = (1 - sit) * (1 - weight);
    // Tuck knees and ankles closer on high counter stools so boots clear the bar panel.
    const ankleZ: f32 = if (low) 0.479 else -0.261;
    const kneeZ: f32 = if (low) 0.685 else 0.14;
    const ankle = v(side * (0.414 + 0.154 * stance), 0.1855 + 0.21 * lift, 0.631 + ankleZ * sit + side * 0.085 * stance) + delta;
    const knee = v(side * (0.374 + 0.079 * stance), 1.28 + 0.24 * sit + 0.18 * lift, 0.47 + kneeZ * sit + 0.16 * lift) + delta * s(0.57);
    const boot = base.move(ankle[0], ankle[1], ankle[2]).yaw(side * (0.14 + 0.157 * stance)).pitch(lift * 0.22);
    return .{ .knee = knee, .ankle = ankle, .boot = boot };
}

fn part(t: T, mesh: art.Id, steel: u32, visible: bool) void {
    if (visible) art.tinted(t, mesh, steel) else art.cast(t, mesh);
}

fn anchorBase(g: *const r.Game, id: usize, sit: f32, visible: bool) T {
    if (g.phase == .returning) {
        const seatBase = @import("table.zig").seat(g, id);
        const stand = journey.returnStand(g);
        const seatYaw = std.math.atan2(seatBase.z[0], -seatBase.z[2]);
        const yaw = seatYaw + (@mod(g.inn.yaw - seatYaw + d.pi, d.tau) - d.pi) * stand;
        const right = v(@cos(yaw), 0, @sin(yaw));
        const facing = d.cross(d.Y, right);
        const eyeXZ = d.mix(seatBase.p, v(g.inn.pos[0], layout.floor, g.inn.pos[2]), stand);
        return .{
            .p = eyeXZ - facing * s(0.77 * stand),
            .x = -right,
            .z = facing,
        };
    }
    if (!visible) return @import("table.zig").seat(g, id);
    const facing = d.cross(d.Y, d.scene.right);
    const eye = d.scene.eye;
    const floorAnchor = if (g.phase != .opening and g.inn.seat == null and sit > 0)
        d.mix(v(g.inn.pos[0], layout.floor, g.inn.pos[2]), v(r.barSeat.p[0], layout.floor, r.barSeat.p[2]), sit)
    else
        v(eye[0], layout.floor, eye[2]);
    return .{
        .p = floorAnchor - facing * s(0.77 * (1 - sit)),
        .x = -d.scene.right,
        .z = facing,
    };
}

// Standing uses the yaw of the viewer, never its pitch. The eyes lead
// the sternum, leaving a sightline down the front of the tabard to the toes.
// The table camera can go behind the seat or over the board. In that case
// the body stays on its physical stool and only the light sees it.
pub fn draw(g: *const r.Game, sit: f32, elbows: ?[2]V) void {
    const id = g.localPlayer();
    const steel = knights.plates[id];
    const visible = elbows != null;
    const base = anchorBase(g, id, sit, visible);
    const low = g.phase == .returning or !visible or (if (g.inn.seat) |seat| seat.mode == .online or seat.mode == .lan else false);
    const cushion = @import("hall.zig").stoolHeight * (if (low) @as(f32, inn.stoolScale) else 1);
    const walk = motion(g);
    const gait = (1 - sit) * walk.stride * @sin(walk.phase);
    const hip = v(0, 2.39 + (cushion + 0.28 - 2.39) * sit - 0.047 * @abs(gait), -0.23 * (1 - sit));
    const hinge = base.move(0, hip[1], hip[2]).yaw(0.11 * gait).pitch(0.045 + 0.035 * sit);
    const tall = 1.23 - 0.23 * sit;
    const slim = 0.77 + 0.23 * sit;
    const torso = rig.compose(hinge, rig.motion(.knight_breath, g.clock));
    var cuirass = torso;
    cuirass.y *= s(tall);
    cuirass.z *= s(slim);
    if (visible) knights.cuirass(cuirass, id, sit) else art.cast(cuirass, .knight_cuirass);
    const head = torso.move(0, 2.106 * tall, (0.31 - 0.26 * sit) * slim).pitch(if (visible) 0.34 * g.inn.pitch else 0);
    art.cast(head, .knight_helm);
    const ornaments = [_]art.Id{ .hart_antlers, .falcon_crest, .raven_wings, .wolf_crown };
    art.cast(head, ornaments[id]);
    for (r.sides, 0..) |side, i| {
        const foot = leg(g, base, side, sit, low);
        const thigh = hip + v(side * 0.33, 0, 0);
        part(knights.limb(base, foot.knee, thigh), .knight_arm, 0xffffff, visible);
        part(knights.limb(base, foot.ankle, foot.knee), .knight_greave, steel, visible);
        const knee = base.move(foot.knee[0], foot.knee[1], foot.knee[2]);
        part(knee.scale(0.53).pitch(-0.36), .knight_pauldron, steel, visible);
        part(foot.boot, .knight_boot, steel, visible);
        const heel = base.move(foot.ankle[0], 0.009, foot.ankle[2] + 0.115);
        d.shadow(heel, 0.264, 0.429, @intFromFloat(108 - (foot.ankle[1] - 0.1855) * 268));

        const shoulder = torso.move(side * 0.944, 1.204 * tall, 0.016 * slim);
        part(shoulder.roll(side * 0.18), .knight_pauldron, steel, visible);
        // Swing uses screen left then screen right, opposite to actor space.
        // At tables, the animated first-person hands cast their own arm shadows.
        if (elbows) |arms| {
            art.draw(knights.limb(base, local(base, arms[1 - i]), local(base, shoulder.p)), .knight_arm);
        }
    }
}

test "scene heel strike keeps a sole on the floor and the boots apart" {
    const expect = std.testing.expect;
    const bank = @import("collection");
    const shoe = bank.catalog[@backingInt(art.Id.knight_boot)];
    var g = r.Game{ .phase = .welcome };
    const a = leg(&g, .{}, -1, 0, true);
    const b = leg(&g, .{}, 1, 0, true);
    try expect(b.ankle[0] - a.ankle[0] > 1.1 and b.ankle[2] - a.ankle[2] > 0.15);
    try expect(a.boot.z[0] < 0 and b.boot.z[0] > 0);
    g.inn.stride = 1;
    for ([_]V{ d.Z, -d.Z, d.X, -d.X }) |axis| {
        g.inn.strideAxis = axis;
        for (0..32) |k| {
            g.inn.gait = d.tau * d.fl(k) / 32;
            var grounded = false;
            var gap: f32 = 0;
            for (r.sides) |side| {
                const foot = leg(&g, .{}, side, 0, true);
                const t = foot.boot;
                const low = t.at(shoe.center)[1] - d.dot(@abs(v(t.x[1], t.y[1], t.z[1])), shoe.half);
                try expect(low >= -0.00001);
                grounded = grounded or low < 0.00001;
                gap += side * foot.ankle[0];
            }
            try expect(grounded and gap > 0.55);
        }
    }
    // High counter stool keeps boots and knees clear of the bar panel (bar.z = 1.079).
    g.inn.stride = 0;
    const barFoot = leg(&g, .{}, 1, 1, false);
    const toeZ = barFoot.boot.at(shoe.center)[2] + d.dot(@abs(v(barFoot.boot.x[2], barFoot.boot.y[2], barFoot.boot.z[2])), shoe.half);
    try expect(2.1 - toeZ > 1.12);
    const cap = bank.catalog[@backingInt(art.Id.knight_pauldron)];
    const kneeT = (T{ .p = barFoot.knee }).scale(0.53).pitch(-0.36);
    const kneeZ = kneeT.at(cap.center)[2] + d.dot(@abs(v(kneeT.x[2], kneeT.y[2], kneeT.z[2])), cap.half);
    try expect(2.1 - kneeZ > 1.12);

    // Opening walk drives gentle stride instead of gliding rigidly.
    var intro = r.Game{ .phase = .opening, .time = 2.82 };
    const stepL = leg(&intro, .{}, -1, 0, true);
    const stepR = leg(&intro, .{}, 1, 0, true);
    try expect(@abs(stepL.ankle[2] - stepR.ankle[2]) > 0.2 or @abs(stepL.ankle[1] - stepR.ankle[1]) > 0.05);

    // Bar seat anchors base XZ to the stool across breath sway, and returning
    // stands smoothly across the returnSeated handoff without snapping.
    var frame = d.Frame{ .vertices = undefined, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    defer d.scene = .{};
    var barGame = r.Game{ .phase = .welcome };
    barGame.inn.sit = 1;
    barGame.clock = 0;
    journey.enter(&barGame).show(&barGame, &frame);
    const bar0 = anchorBase(&barGame, 0, 1, true);
    barGame.clock = 2.7;
    journey.enter(&barGame).show(&barGame, &frame);
    const bar1 = anchorBase(&barGame, 0, 1, true);
    try expect(d.dot(bar0.p - bar1.p, bar0.p - bar1.p) < 1e-10);
    const seat = inn.desks[0].chairs()[2];
    var ret = r.Game{ .phase = .returning, .role = 2, .inn = .{ .mode = seat.mode, .seat = seat, .sit = 1 } };
    ret.time = 0.58 * r.returnSeconds;
    const before = anchorBase(&ret, ret.localPlayer(), 1 - journey.returnStand(&ret), false);
    ret.time = 0.582 * r.returnSeconds;
    const after = anchorBase(&ret, ret.localPlayer(), 1 - journey.returnStand(&ret), true);
    try expect(d.dot(before.p - after.p, before.p - after.p) < 0.01 and d.dot(before.z, after.z) > 0.999);
}

test "scene local knight casts head to boot without hiding the table camera" {
    const bank = @import("collection");
    // Contact ovals are immediate geometry, armor goes to batched meshes.
    const vertices = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(vertices);
    var frame = d.Frame{ .vertices = vertices.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    defer d.scene = .{};
    var g = r.Game{ .phase = .welcome };
    g.inn.pitch = inn.lookDown;
    g.inn.yaw = 0.96;
    for ([_]bool{ false, true }) |detached| {
        journey.enter(&g).show(&g, &frame);
        art.begin();
        if (detached) draw(&g, 1, null) else @import("player.zig").draw(&g);
        art.finish(&frame);
        try std.testing.expect(frame.failure == null);
        for ([_]art.Id{ .knight_helm, .hart_antlers, .knight_cuirass, .knight_greave, .knight_boot }) |mesh| {
            const bounds = bank.catalog[@backingInt(mesh)];
            var n: u32 = 0;
            for (frame.batches.?[0..frame.batchCount]) |batch| {
                if (batch.firstIndex < bounds.start or batch.firstIndex >= bounds.far) continue;
                const hidden = detached or mesh == .knight_helm or mesh == .hart_antlers;
                try std.testing.expect(batch.passes == (if (hidden) @as(u32, 2) else 3));
                n += batch.instanceCount;
            }
            try std.testing.expectEqual(if (mesh == .knight_greave or mesh == .knight_boot) @as(u32, 2) else 1, n);
        }
        // Seated table shadow pass omits static arms/bracers/gloves so animated hands own arm shadows.
        if (detached) {
            for ([_]art.Id{ .knight_bracer, .knight_glove }) |mesh| {
                const bounds = bank.catalog[@backingInt(mesh)];
                for (frame.batches.?[0..frame.batchCount]) |batch| {
                    try std.testing.expect(batch.firstIndex < bounds.start or batch.firstIndex >= bounds.far);
                }
            }
        }
    }
}
