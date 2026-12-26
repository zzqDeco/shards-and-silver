// Use the same bare oak board as the inn. The top of hart_board is Y = 0
// in local board space. Only loose game pieces belong in this pass.
const d = @import("draw.zig");
const art = @import("art.zig");
const r = @import("rules.zig");
const game = @import("riichi.zig");
const tiles = @import("riichi_tiles.zig");
const View = @import("journey.zig").View;
const T = d.T;
const v = d.v;
const fl = d.fl;
const hands = @import("hands.zig");
const panel = tiles.panel;
const gold = 0xffda87;

const motion = @import("riichi_motion.zig");
const seat = tiles.seat;
pub fn view(g: *const r.Game) View {
    // Keep the near edge of the table and the far river in view.
    const home = seat(g.localPlayer());
    return View.toward(home.move(0, 4.01, 9.65).p, home.move(0, 0.08, 2.34).p, 2.255);
}

fn riichiStick(t: T) void {
    d.rect(t, 0, 0.041, 0.93, 0.75, 0.082, 0.084, 0xffefd1, .wax);
    panel(t.move(0, 0.083, 0.93), 0.066, 0.066, 0xd12130, .ink);
}

fn wall(m: *const game.State) void {
    // Seven stacks are reserved. The upper indicators begin after the
    // replacement draws. Consume the far end of the live wall in pairs.
    for (0..14 + @min(@as(usize, m.remaining), 70)) |i| {
        const stack = i / 2;
        const p = tiles.wallPose(m.dealer, i);
        const exposed = i >= 5 and i < 14 and i % 2 == 1 and m.dora[stack - 2] < 34;
        if (i % 2 == 0) tiles.footprint(p, tiles.length);
        if (exposed) tiles.draw(p, m.dora[stack - 2], i) else tiles.draw(tiles.down(p), null, i);
    }
}

fn river(m: *const game.State, id: usize) void {
    for (m.rivers[id], m.called[id], 0..) |tile, taken, i| {
        if (taken or tile >= 34) continue;
        const p = tiles.discardPose(m, id, i);
        const offering = id == m.actor and m.phase == 'r' and (m.offer == 'r' or m.offer == 'd') and i + 1 == tiles.riverLength(m, id);
        const landing = if (m.motion.thrown) |b| b.who == id and b.index == i and b.age >= motion.discard_contact else false;
        if (landing or offering) {
            const pulse = if (landing) 0.075 * (1 - d.ease((m.motion.thrown.?.age - motion.discard_contact) / 0.46)) else 0;
            panel(p.move(0, 0.015, 0), tiles.width + 0.058 + pulse, tiles.length + 0.067 + pulse, gold, .lit);
        }
        if (p.p[1] <= 0.003) tiles.footprint(p, tiles.length);
        tiles.draw(p, tile, i);
    }
}

fn expose(m: *const game.State, id: usize, slot: usize, i: usize, sideways: usize, rest: T) T {
    const b = m.motion.call orelse return rest;
    if (b.who != id or b.index != slot or b.age >= 0.87) return rest;
    const added = b.kind == '+';
    const source = if (b.kind == 'c') m.melds[id][slot].tile + i == b.taken else i == sideways;
    const claimed = !added and b.kind != 'a' and source;
    const origin = if (claimed) b.start else rest.move(0, 0.21, 0.46);
    const delay: f32 = if (claimed) 0 else 0.073 + 0.038 * fl(i);
    const slide = (b.age - delay) / (motion.meld_contact - delay);
    const p = if (added and i != 3) rest else tiles.flight(origin, rest, slide, if (claimed) 1.24 else 0.39);
    if (slide >= 1) {
        const rim = 0.10 * (1 - d.ease((b.age - motion.meld_contact) / 0.56));
        panel(p.move(0, 0.014, 0), tiles.width + rim, tiles.length + rim, gold, .lit);
    }
    return p;
}

fn hand(t: T, m: *const game.State, id: usize, own: bool) void {
    var right = tiles.meldRight(m, id);
    for (m.melds[id], 0..) |meld, slot| {
        if (meld.kind == 0) break;
        const closed = meld.kind == 'a';
        const n: usize = if (closed or meld.kind == 'k') 4 else 3;
        // The public meld carries its source seat and the low tile of a chi.
        const source = (meld.from + 4 - id) % 4;
        const sideways = if (source == 3) 0 else if (source == 2) 1 else n - 1;
        right -= tiles.meldWidth(meld);
        var x = right;
        for (0..n) |i| {
            const turn = !closed and i == sideways;
            const w = if (turn) tiles.length else tiles.width;
            const p = t.move(x + w / 2, 0, tiles.meld_row).yaw(if (turn) d.pi / 2 else 0);
            const tile = if (meld.kind == 'c') meld.tile + @as(u8, @intCast(i)) else meld.tile;
            const pose = expose(m, id, slot, i, sideways, p);
            if (pose.p[1] <= 0.003) tiles.footprint(pose, tiles.length);
            if (closed and (i == 0 or i == 3)) tiles.draw(tiles.down(pose), null, i) else tiles.draw(pose, tile, i);
            x += w + tiles.step - tiles.width;
        }
        right -= tiles.break_between;
    }
    const n = m.counts[id];
    for (0..n) |i| {
        const p = tiles.handPose(m, id, i, own);
        const heel = p.move(0, tiles.depth / 2, tiles.length / 2).p;
        if (heel[1] < 0.02) {
            var base = t;
            base.p = d.v(heel[0], 0, heel[2]);
            tiles.footprint(base, tiles.depth);
            if (own and m.selected == i) panel(base.move(0, 0.008, tiles.depth / 2 + 0.03), tiles.width, 0.03, gold, .lit);
        }
        tiles.draw(p, if (own) m.tiles[i] else null, i);
    }
}

// The grip is in the tile's frame, with Z pointing out of the enamel.
// Both pads stay on the same faces as the tile turns upright.
pub fn drawGrip(centre: T, home: T, amount: f32) void {
    const glove = T{
        .x = v(0.621795, 0.663467, -0.416153),
        .y = v(-0.644868, 0.735255, 0.208676),
        .z = v(-0.444428, -0.138610, -0.885026),
        .p = v(0.543965, 0.668294, 0.393799),
    };
    var wrist = @import("rig.zig").compose(centre, glove.scale(2.58));
    wrist.p = d.mix(home.move(4.32, 0.62, 8.85).p, wrist.p, amount);
    hands.grasp(wrist, home.move(4.46, 1.31, 9.78).p, 1, .{ .point = 1, .load = 0, .extension = 0.26071448 }, .{ .curl = 0.61 });
}

fn localHand(g: *const r.Game) void {
    const id = g.localPlayer();
    const grip = tiles.reach(&g.mahjong, id, id) orelse return;
    if (grip.amount <= 0 or g.net.paused) return;
    const home = seat(id);
    if (g.mahjong.motion.drawn) |b| {
        if (b.who == id and !grip.left) {
            // Catch at the near rail, after the tile flips clear of the wall.
            const close = d.ease((b.age - 0.20) / 0.085);
            if (close > 0) {
                const tile = tiles.handPose(&g.mahjong, id, b.index, true);
                const centre = tile.move(0, tiles.depth / 2, 0).pitch(-d.pi / 2);
                drawGrip(centre, home, close * grip.amount);
            }
            return;
        }
    }
    const side: f32 = if (grip.left) -1 else 1;
    const rest = home.move(3.26 * side, 0.62, 9.12).p;
    const pose = hands.Pose{ .curl = 0.19 * grip.amount };
    var palm = home;
    palm.z = -home.z;
    var wrist = palm.yaw(-side * 0.32).pitch(0.14).roll(-side * 0.16).scale(2.58);
    var tip = pose.fingertip();
    tip[0] *= side;
    const point = grip.point + home.z * d.s(@max(0, 4.84 - d.dot(grip.point - home.p, home.z)));
    const contact = point + home.dir(d.v(0, 0.055, 0.04)) - wrist.dir(tip);
    wrist.p = d.mix(rest, contact, grip.amount);
    hands.hand(wrist, home.move(side * 3.91, 0.4, 10.7).p, side, pose);
}

// A warm key over the near rail and a cooler bounce across the table.
pub fn lamps(g: *const r.Game, camera: *d.Camera) void {
    const stage = r.stage(g);
    const home = seat(g.localPlayer());
    const lamp = stage.at(home.at(d.v(-5.2, 5.5, 10.7)));
    const bounce = stage.at(home.at(d.v(7, 7, -2)));
    camera.key = .{ lamp[0], lamp[1], lamp[2], 3.15 };
    camera.fill = .{ bounce[0], bounce[1], bounce[2], 2.15 };
}

pub fn draw(g: *const r.Game) void {
    const m = &g.mahjong;
    if (m.phase == 0) return;
    wall(m);
    for (0..4) |i| {
        const t = seat(i);
        if (m.ready[i]) riichiStick(t);
        river(m, i);
        hand(t, m, i, i == g.localPlayer());
    }
    localHand(g);
}

test "scene riichi leaves the tavern board bare before the deal" {
    var buffer: [12000]d.Vertex = undefined;
    var frame = d.Frame{ .vertices = &buffer, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    defer d.scene = .{};
    for ([_]usize{ 2, 3 }) |key| {
        const g = r.Game{ .phase = .wait, .variant = key, .role = 1 };
        view(&g).show(&g, &frame);
        art.begin();
        draw(&g);
        art.finish(&frame);
        try @import("std").testing.expect(frame.count == 0 and frame.instanceCount == 0);
    }
}

test "scene riichi public faces stay clear of the HUD from all four seats" {
    const std = @import("std");
    const expect = std.testing.expect;
    const buffer = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(buffer);
    defer d.scene = .{};
    var frame = d.Frame{ .vertices = buffer.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    var g = r.Game{};
    // Fill all public slots, even combinations that exceed a physical deck.
    const m = &g.mahjong;
    m.* = .{ .phase = 'r', .offer = 'd', .remaining = 70, .counts = @splat(1), .dora = .{ 0, 9, 18, 27, 33 }, .ready = @splat(true), .ready_at = .{ 31, 0, 10, 17 } };
    m.tiles[0] = 2;
    for (0..4) |i| {
        for (&m.rivers[i], 0..) |*tile, j| tile.* = @intCast((i * 9 + j) % 34);
        m.called[i][1] = true;
        for (&m.melds[i], "cpka") |*meld, kind| meld.* = .{ .kind = kind, .tile = 2, .from = @intCast((i + 3) % 4) };
    }
    for (0..4) |i| {
        g.role = @intCast(i + 1);
        g.variant = 2 + i % 2;
        g.inn.seat = @import("inn.zig").desks[0].chairs()[i];
        const home = @import("table.zig").seat(&g, i);
        // Lean forward from the chair. Check the actual sightline and side
        // of the board independently of the distance to the stool.
        const lens = view(&g);
        const stage = r.stage(&g);
        const facing = d.norm(stage.dir(d.v(@sin(lens.yaw), 0, -@cos(lens.yaw))));
        try expect(d.dot(stage.p - stage.at(lens.eye), home.z) > @import("inn.zig").tableRadius);
        try expect(d.dot(facing, home.z) > 0.999);
        view(&g).show(&g, &frame);
        art.begin();
        draw(&g);
        art.finish(&frame);
        try expect(frame.instanceCount > 250 and frame.instanceCount < d.instanceLimit);
        try expect(frame.failure == null and frame.count < 60000);
        // The inlays now use the indexed asset bank. Check their actual
        // projected corners alongside the riichi sticks.
        const shell = @import("collection").catalog[@backingInt(art.Id.riichi_bone)];
        const blank = @import("collection").catalog[@backingInt(art.Id.riichi_blank)];
        for (frame.batches.?[0..frame.batchCount]) |batch| {
            if ((batch.firstIndex >= shell.start and batch.firstIndex < shell.far) or
                (batch.firstIndex >= blank.start and batch.firstIndex < blank.far)) continue;
            // Face inlays render color-only so the shell alone casts shadows.
            try expect(batch.passes & 2 == 0);
            const first = batch.firstInstance;
            for (frame.instances.?[first..][0..batch.instanceCount]) |item| {
                const pose = T{ .p = item.p, .x = item.x, .y = item.y, .z = item.z };
                for (r.sides) |sx| for (r.sides) |sz| {
                    const q = d.project(pose.move(sx * tiles.width / 2, tiles.depth, sz * tiles.length / 2).p);
                    try expect(q.y > 81 and q.y < 699 and q.x > 0 and q.x < 1280);
                    if (q.y < 545) try expect(q.x > 216 and q.x < 1059);
                };
            }
        }
        for (buffer[0..frame.count]) |vertex| {
            if (vertex.kind != fl(@backingInt(d.Mat.ink)) and vertex.kind != fl(@backingInt(d.Mat.lit))) continue;
            // Translucent contact shadows belong under each tile.
            if (vertex.rgba >> 24 < 255) {
                try expect(@abs(vertex.p[0]) < 7 and @abs(vertex.p[2]) < 7);
                try expect(@abs(vertex.p[1]) < 0.01);
                continue;
            }
            const p = d.project(vertex.p);
            try expect(p.x > 246 and p.x < 1012 and p.y > 81 and p.y < 556);
        }
    }
}

test "scene riichi concealed hands expose no faces or hand glyphs" {
    const std = @import("std");
    var buffer: [12000]d.Vertex = undefined;
    var frame = d.Frame{ .vertices = &buffer, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    d.scene = .{ .out = &frame, .eye = d.v(0, 13, 13) };
    defer d.scene = .{};
    const m = game.State{ .counts = @splat(14) };
    var g = r.Game{ .role = 1 };
    view(&g).show(&g, &frame);
    art.begin();
    hand(seat(1), &m, 1, false);
    art.finish(&frame);
    // Fourteen shells with blank caps. No private face mesh enters a batch.
    try std.testing.expect(frame.instanceCount == 28);
    const shell = @import("collection").catalog[@backingInt(art.Id.riichi_bone)];
    const blank = @import("collection").catalog[@backingInt(art.Id.riichi_blank)];
    var shells: u32 = 0;
    var blanks: u32 = 0;
    for (frame.batches.?[0..frame.batchCount]) |batch| {
        if (batch.firstIndex >= shell.start and batch.firstIndex < shell.far) {
            shells += batch.instanceCount;
        } else if (batch.firstIndex >= blank.start and batch.firstIndex < blank.far) {
            try std.testing.expectEqual(@as(u32, 1), batch.passes);
            blanks += batch.instanceCount;
        } else {
            return error.UnexpectedBatch;
        }
    }
    try std.testing.expectEqual(@as(u32, 14), shells);
    try std.testing.expectEqual(@as(u32, 14), blanks);
}

test "scene riichi hands stay centered on hand_row even with three melds" {
    var m = game.State{ .actor = 0, .draw = 12, .counts = .{ 5, 13, 13, 13 } };
    m.melds[0][0] = .{ .kind = 'c', .tile = 0, .from = 3 };
    m.melds[0][1] = .{ .kind = 'p', .tile = 10, .from = 1 };
    m.melds[0][2] = .{ .kind = 'k', .tile = 20, .from = 2 };
    const r0 = tiles.row(&m, 0);
    try @import("std").testing.expectApproxEqAbs(@as(f32, 0), (r0.left + r0.right) * 0.5, 0.0001);
    const drawn = tiles.standing(&m, 0, 4, false);
    try @import("std").testing.expect(@abs(drawn.p[0]) < 1.0);
}

test "scene riichi hands share wall dimensions and rest on the oak through selection" {
    const check = @import("std").testing.expectApproxEqAbs;
    const shell = @import("collection").catalog[@backingInt(art.Id.riichi_bone)];
    try check(tiles.width, 2 * shell.half[0], 0.0002);
    try check(tiles.depth, 2 * shell.half[1], 0.0002);
    try check(tiles.length, 2 * shell.half[2], 0.0002);
    var m = game.State{ .counts = @splat(14) };
    const bottom: f32 = 0;
    for (0..4) |id| {
        const first_stack = tiles.wallPose(id, 0);
        try check(bottom, first_stack.p[1], 0.00001);
        try check(bottom + tiles.depth, tiles.wallPose(id, 1).p[1], 0.00001);
        for (0..14) |i| for ([_]bool{ false, true }) |selected| {
            m.selected = if (selected) i else null;
            const p = tiles.handPose(&m, id, i, true);
            try check(bottom, p.move(0, tiles.back_bevel, tiles.length / 2).p[1], 0.00001);
            for ([_]d.V{ p.x, p.y, p.z }) |axis| try check(@as(f32, 1), d.dot(axis, axis), 0.00001);
            const to_wall = d.dot(p.move(0, 0, -tiles.length / 2).p - first_stack.p, seat(id).z);
            try @import("std").testing.expect(to_wall > tiles.length / 2 and d.dot(p.y, seat(id).z) > 0.95);
        };
    }
}

test "scene riichi the closest call clears the double wall in the seated view" {
    const eye = view(&r.Game{}).eye;
    const stack = tiles.wallPose(0, 1).p;
    const face = tiles.meld_row + tiles.length / 2;
    const slope = (eye[1] - tiles.depth) / (eye[2] - face);
    const edge = stack[2] - tiles.length / 2;
    try @import("std").testing.expect((edge - face) * slope > tiles.depth);
}

test "scene riichi enamel follows sloped cuts with distinct depths and corner normals" {
    const std = @import("std");
    const bank = @import("collection");
    const vertices = std.mem.bytesAsSlice(d.Vertex, &bank.vertices);
    const indices = std.mem.bytesAsSlice(u32, &bank.indices);
    var faces: usize = 0;
    for (@typeInfo(art.Id).@"enum".field_names, bank.catalog) |name, mesh| {
        if (!std.mem.startsWith(u8, name, "riichi_face_")) continue;
        faces += 1;
        var lip = false;
        var floor = false;
        var curved = false;
        var i = mesh.start;
        while (i < mesh.end) : (i += 3) {
            const a = vertices[indices[i]];
            if (a.kind != fl(@backingInt(d.Mat.enamel))) continue;
            const p: d.V = a.p;
            const q: d.V = vertices[indices[i + 1]].p;
            const r0: d.V = vertices[indices[i + 2]].p;
            const outward = d.cross(q - p, r0 - p);
            for (indices[i..][0..3]) |j| {
                const b = vertices[j];
                try std.testing.expect(d.dot(outward, b.n) > 0);
                const cut = (tiles.depth - b.p[1]) / tiles.mm;
                try std.testing.expect(cut > 0 and cut < 0.6);
                lip = lip or cut < 0.15;
                floor = floor or cut > 0.4;
                curved = curved or d.dot(a.n, b.n) < 0.95;
            }
        }
        try std.testing.expect(lip and floor and curved);
    }
    try std.testing.expectEqual(34, faces);
}
