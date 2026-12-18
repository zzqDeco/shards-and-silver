// Use the same bare oak board as the inn. The top of hart_board is Y = 0
// in local board space. Only loose game pieces belong in this pass.
const d = @import("draw.zig");
const art = @import("art.zig");
const r = @import("rules.zig");
const game = @import("riichi.zig");
const tiles = @import("riichi_tiles.zig");
const View = @import("journey.zig").View;
const T = d.T;
const fl = d.fl;
const panel = tiles.panel;
const gold = 0xffda87;
const lacquer = 0x0e736c;
const motion = @import("riichi_motion.zig");
const seat = tiles.seat;
pub fn view(g: *const r.Game) View {
    // Keep the near edge of the table and the far river in view.
    const home = seat(g.localPlayer());
    return View.toward(home.move(0, 7.58, 11.13).p, home.move(0, 0, 0.84).p, 1.74);
}

fn riichiStick(t: T) void {
    d.rect(t, 0, 0.041, 1.59, 1.228, 0.082, 0.127, 0xffefd1, .wax);
    panel(t.move(0, 0.083, 1.59), 0.106, 0.106, 0xd12130, .ink);
}

fn wall(m: *const game.State) void {
    // Seven stacks are reserved. The upper indicators begin after the
    // replacement draws. Consume the far end of the live wall in pairs.
    for (0..14 + @min(@as(usize, m.remaining), 70)) |i| {
        const stack = i / 2;
        const p = tiles.wallPose(m.dealer, i);
        const exposed = i >= 5 and i < 14 and i % 2 == 1 and m.dora[stack - 2] < 34;
        tiles.draw(p, if (exposed) m.dora[stack - 2] else null, lacquer);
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
        tiles.draw(p, tile, lacquer);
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
    var right = tiles.row(m, id).right;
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
            tiles.draw(expose(m, id, slot, i, sideways, p), if (closed and (i == 0 or i == 3)) null else tile, lacquer);
            x += w + tiles.step - tiles.width;
        }
        right -= 0.17;
    }
    const n = m.counts[id];
    for (0..n) |i| {
        const p = tiles.handPose(m, id, i, own);
        const heel = p.move(0, tiles.depth / 2, tiles.length / 2).p;
        const planted = d.clamp(1 - heel[1] * 2);
        if (planted > 0) {
            var base = t;
            base.p = d.v(heel[0], 0.006, heel[2]);
            d.shadow(base.move(0, 0, -0.04), 0.37, 0.255, @intFromFloat(52 * planted));
            d.shadow(base.move(0, 0.002, -0.06), 0.32, 0.217, @intFromFloat(111 * planted));
            if (own and m.selected == i) {
                panel(base.move(0, 0.003, 0.241), tiles.width, 0.045, gold, .lit);
            }
        }
        if (own) tiles.draw(p, m.tiles[i], lacquer) else art.tinted(p, .riichi_bone, lacquer);
    }
}

fn localHand(g: *const r.Game) void {
    const id = g.localPlayer();
    const grip = tiles.reach(&g.mahjong, id, id) orelse return;
    if (grip.amount <= 0 or g.net.paused) return;
    const hands = @import("hands.zig");
    const home = seat(id);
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
        const eye = r.stage(&g).at(view(&g).eye);
        const facing = d.norm((home.p - eye) * d.v(1, 0, 1));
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
        for (frame.batches.?[0..frame.batchCount]) |batch| {
            if (batch.firstIndex == shell.start) continue;
            const first = batch.firstInstance;
            for (frame.instances.?[first..][0..batch.instanceCount]) |item| {
                const pose = T{ .p = item.p, .x = item.x, .y = item.y, .z = item.z };
                for (r.sides) |sx| for (r.sides) |sz| {
                    const q = d.project(pose.move(sx * 0.21, tiles.depth, sz * 0.29).p);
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
    // All fourteen are shell instances. No private face mesh enters a batch.
    try std.testing.expect(frame.instanceCount == 14);
    const shell = @import("collection").catalog[@backingInt(art.Id.riichi_bone)];
    for (frame.batches.?[0..frame.batchCount]) |batch| try std.testing.expectEqual(shell.start, batch.firstIndex);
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
