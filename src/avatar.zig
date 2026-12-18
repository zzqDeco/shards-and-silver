// Room-scale body for the local seat. Keep +Z forward and +X to the
// wearer's left, the same convention as the other knights.
const d = @import("draw.zig");
const art = @import("art.zig");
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

fn leg(g: *const r.Game, base: T, side: f32, sit: f32) Leg {
    // Counter-swing with the opposite glove. Swing the foot through on the
    // rising half of its arc, with a flat, planted sole on the other half.
    const weight = g.inn.stride * (1 - sit);
    const forward = side * @sin(g.inn.gait) * weight;
    const lift = @max(0, side * @cos(g.inn.gait)) * weight;
    const delta = g.inn.strideAxis * v(0.12, 0, 0.57) * s(forward);
    const stance = (1 - sit) * (1 - weight);
    const ankle = v(side * (0.414 + 0.154 * stance), 0.1855 + 0.21 * lift, 0.631 + 0.479 * sit + side * 0.085 * stance) + delta;
    const knee = v(side * (0.374 + 0.079 * stance), 1.28 + 0.24 * sit + 0.18 * lift, 0.47 + 0.685 * sit + 0.16 * lift) + delta * s(0.57);
    const boot = base.move(ankle[0], ankle[1], ankle[2]).yaw(side * (0.14 + 0.157 * stance)).pitch(lift * 0.22);
    return .{ .knee = knee, .ankle = ankle, .boot = boot };
}

fn part(t: T, mesh: art.Id, steel: u32, visible: bool) void {
    if (visible) art.tinted(t, mesh, steel) else art.cast(t, mesh);
}

// Standing uses the yaw of the viewer, never its pitch. The eyes lead
// the sternum, leaving a sightline down the front of the tabard to the toes.
// The table camera can go behind the seat or over the board. In that case
// the body stays on its physical stool and only the light sees it.
pub fn draw(g: *const r.Game, sit: f32, elbows: ?[2]V) void {
    const id = g.localPlayer();
    const steel = knights.plates[id];
    const visible = elbows != null;
    const facing = d.cross(d.Y, d.scene.right);
    const eye = d.scene.eye;
    const base = if (visible) T{
        .p = v(eye[0], layout.floor, eye[2]) - facing * s(0.77 * (1 - sit)),
        .x = -d.scene.right,
        .z = facing,
    } else @import("table.zig").seat(g, id);
    const low = if (g.inn.seat) |seat| seat.mode == .online or seat.mode == .lan else false;
    const cushion = @import("hall.zig").stoolHeight * (if (low) @as(f32, inn.stoolScale) else 1);
    const gait = (1 - sit) * g.inn.stride * @sin(g.inn.gait);
    const hip = v(0, 2.39 + (cushion + 0.28 - 2.39) * sit - 0.047 * @abs(gait), -0.23 * (1 - sit));
    const hinge = base.move(0, hip[1], hip[2]).yaw(0.11 * gait).pitch(0.045 + 0.035 * sit);
    var torso = rig.compose(hinge, rig.motion(.knight_breath, g.clock));
    torso.y *= s(1.23 - 0.23 * sit);
    torso.z *= s(0.77 + 0.23 * sit);
    if (visible) knights.cuirass(torso, id, sit) else art.cast(torso, .knight_cuirass);
    const head = torso.move(0, 2.106, 0.31 - 0.26 * sit).pitch(0.34 * g.inn.pitch);
    art.cast(head, .knight_helm);
    const ornaments = [_]art.Id{ .hart_antlers, .falcon_crest, .raven_wings, .wolf_crown };
    art.cast(head, ornaments[id]);
    for (r.sides, 0..) |side, i| {
        const foot = leg(g, base, side, sit);
        const thigh = hip + v(side * 0.33, 0, 0);
        part(knights.limb(base, foot.knee, thigh), .knight_arm, 0xffffff, visible);
        part(knights.limb(base, foot.ankle, foot.knee), .knight_greave, steel, visible);
        const knee = base.move(foot.knee[0], foot.knee[1], foot.knee[2]);
        part(knee.scale(0.53).pitch(-0.36), .knight_pauldron, steel, visible);
        part(foot.boot, .knight_boot, steel, visible);
        const heel = base.move(foot.ankle[0], 0.009, foot.ankle[2] + 0.115);
        d.shadow(heel, 0.264, 0.429, @intFromFloat(108 - (foot.ankle[1] - 0.1855) * 268));

        const shoulder = torso.move(side * 0.944, 1.204, 0.016);
        part(shoulder.roll(side * 0.18), .knight_pauldron, steel, visible);
        // Swing uses screen left then screen right, opposite to actor space.
        const elbow = if (elbows) |arms| arms[1 - i] else base.move(side * 1.084, 2.32, 0.452).p;
        part(knights.limb(.{}, elbow, shoulder.p), .knight_arm, 0xffffff, visible);
        if (!visible) {
            const wrist = base.move(side * 0.813, 2.649, inn.stoolGap - 0.148);
            art.cast(knights.limb(.{}, wrist.p, elbow), .knight_bracer);
            art.cast(wrist, .knight_glove);
        }
    }
}

test "scene heel strike keeps a sole on the floor and the boots apart" {
    const expect = @import("std").testing.expect;
    const bank = @import("collection");
    const shoe = bank.catalog[@backingInt(art.Id.knight_boot)];
    var g = r.Game{ .phase = .welcome };
    const a = leg(&g, .{}, -1, 0);
    const b = leg(&g, .{}, 1, 0);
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
                const foot = leg(&g, .{}, side, 0);
                const t = foot.boot;
                const low = t.at(shoe.center)[1] - d.dot(@abs(v(t.x[1], t.y[1], t.z[1])), shoe.half);
                try expect(low >= -0.00001);
                grounded = grounded or low < 0.00001;
                gap += side * foot.ankle[0];
            }
            try expect(grounded and gap > 0.55);
        }
    }
}

test "scene local knight casts head to boot without hiding the table camera" {
    const std = @import("std");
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
        @import("journey.zig").enter(&g).show(&g, &frame);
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
    }
}
