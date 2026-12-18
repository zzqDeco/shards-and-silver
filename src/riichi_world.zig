// The inn keeps its oak board. A fitted, brass-bound playing mat sits above
// the old number plate. All distances below are in the same local board space.
const d = @import("draw.zig");
const art = @import("art.zig");
const r = @import("rules.zig");
const game = @import("riichi.zig");
const tiles = @import("riichi_tiles.zig");
const View = @import("journey.zig").View;
const T = d.T;
const fl = d.fl;
const panel = tiles.panel;
const brass = 0xc68c49;
const gold = 0xffda87;
const lacquer = 0x252032;
const mat = tiles.mat;
const seat = tiles.seat;
pub fn view(g: *const r.Game) View {
    // Leave the full near rail in frame for direct tile picking.
    const home = seat(g.localPlayer());
    return View.toward(home.move(0, 9.6 - mat.p[1], 11.2).p, home.move(0, 0, 1.42).p, 1.936);
}

const Court = struct { field: u32, border: u32, inlay: u32, back: u32, thread: u32 };

// Four woven sprays echo the brass finials. Keep them in the open corners,
// away from the discards, and close in value to the felt under a long river.
fn brocade(t: T, c: Court) void {
    const stitch = t.move(3.21, 0.006, 3.21).yaw(d.pi / 4);
    panel(stitch, 0.05, 2.32, c.thread, .cloth);
    for ([_]f32{ -1, 1 }) |side| {
        for (0..3) |i| {
            const leaf = stitch.move(side * (0.396 - 0.065 * fl(i)), 0, 0.318 - 0.496 * fl(i));
            panel(leaf.yaw(side * 0.891), 0.17 - 0.032 * fl(i), 1.013 - 0.168 * fl(i), c.thread, .cloth);
        }
    }
    panel(stitch.move(0, 0, 1.09).yaw(d.pi / 4), 0.21, 0.21, c.thread, .cloth);
}

fn cloth(ember: bool, c: Court) void {
    d.rect(mat, 0, -0.044, 0, 15.02, 0.088, 15.02, c.border, .leather);
    panel(mat.move(0, 0.003, 0), 14.04, 14.04, c.field, .cloth);
    for (0..4) |id| {
        const p = seat(id);
        brocade(p, c);
        const clasp = p.move(7.218, 0.055, 7.218);
        d.box(clasp, 0.548, 0.108, 0.548, brass, .brass);
        panel(clasp.move(0, 0.06, 0).yaw(d.pi / 4), 0.274, 0.274, c.border, .leather);
        panel(clasp.move(0, 0.065, 0).yaw(d.pi / 4), 0.131, 0.131, brass, .brass);
        d.rect(p, 0, 0.039, 7.23, 14.08, 0.078, 0.42, 0x582a21, .oak);
        panel(p.move(0, 0.082, 7.392), 14.08, 0.047, brass, .brass);
        panel(p.move(0, 0.082, 7.091), 14.08, 0.026, brass, .inlay);
        panel(p.move(0, 0.006, 6.907), 13.84, 0.033, c.inlay, .cloth);
        for ([_]f32{ -1, 1 }) |s| {
            for (0..3) |i| panel(p.move(s * (6.41 + 0.215 * fl(i)), 0.084, 7.23).yaw(d.pi / 4), 0.112, 0.112, brass, .brass);
        }
        // Ember has pointed copper rays. Jade has a double rosette.
        const corner = p.move(6.142, 0.011, 6.142);
        const petals: usize = if (ember) 12 else 8;
        for (0..petals) |i| {
            const leaf = corner.yaw(d.tau * fl(i) / fl(petals));
            panel(leaf.move(0, 0, 0.518).yaw(if (ember) 0.42 else d.pi / 4), if (ember) 0.092 else 0.21, if (ember) 0.49 else 0.21, c.inlay, .cloth);
        }
        d.arc(corner, 0.332, 0.048, 16, brass, .inlay, 255, 0);
        panel(corner.yaw(d.pi / 4), 0.253, 0.253, c.inlay, .cloth);
    }
    // A shallow enamel compass shows winds, turn and declared riichi sticks.
    d.rect(mat, 0, 0.04, 0, 3.185, 0.08, 3.185, brass, .brass);
    panel(mat.move(0, 0.085, 0), 3.057, 3.057, lacquer, .leather);
    d.cyl(mat.move(0, 0.091, 0), 0.799, 0.03, 16, c.border, .leather);
    d.arc(mat.move(0, 0.112, 0), 0.716, 0.035, 16, brass, .brass, 255, 0);
    for (0..8) |i| {
        const ray = mat.yaw(d.pi * fl(i) / 4).move(0, 0.116, 0.421);
        panel(ray.yaw(d.pi / 4), 0.217, 0.217, if (i % 2 == 0) brass else c.inlay, .inlay);
    }
    panel(mat.move(0, 0.116, 0).yaw(d.pi / 4), 0.273, 0.273, gold, .brass);
}

fn compass(t: T, m: *const game.State, id: usize, clock: f32) void {
    const wind = (id + 4 - m.dealer) % 4;
    const active = id == m.actor and m.phase != 'e';
    const color: u32 = if (active) gold else if (wind == 0) 0xee8a52 else 0xecd7af;
    tiles.wind(t.move(0, 0.093, 1.097), wind, color);
    if (active) {
        const pulse = 0.82 + 0.18 * @sin(4 * clock);
        panel(t.move(0, 0.092, 1.412), pulse, 0.083, gold, .lit);
    }
    if (m.ready[id]) {
        d.rect(t, 0, 0.095, 1.641, 1.228, 0.082, 0.127, 0xffefd1, .wax);
        panel(t.move(0, 0.141, 1.641), 0.126, 0.106, 0xd12130, .ink);
    }
}

fn wall(m: *const game.State, back: u32) void {
    // Seven stacks are reserved. The upper indicators begin after the
    // replacement draws. Consume the far end of the live wall in pairs.
    for (0..14 + @min(@as(usize, m.remaining), 70)) |i| {
        const stack = i / 2;
        const t = seat((m.dealer + stack / 17) % 4);
        const p = t.move((fl(stack % 17) - 8) * tiles.step, 0.008 + fl(i % 2) * tiles.depth, 5.254);
        const exposed = i >= 5 and i < 14 and i % 2 == 1 and m.dora[stack - 2] < 34;
        tiles.draw(p, if (exposed) m.dora[stack - 2] else null, back);
    }
}

fn river(t: T, m: *const game.State, id: usize, back: u32) void {
    var visible: usize = 0;
    for (m.rivers[id], m.called[id]) |tile, taken| {
        if (tile < 34 and !taken) visible += 1;
    }
    var count: usize = 0;
    var extra: f32 = 0;
    for (m.rivers[id], m.called[id], 0..) |tile, taken, i| {
        if (taken or tile >= 34) continue;
        const turn_tile = i == m.ready_at[id];
        // Keep the first three rows at six. Centre long final rows between walls.
        const row: usize = @min(count / 6, 3);
        const col = count - row * 6;
        if (col == 0) extra = 0;
        const columns = if (row == 3) @max(visible - 18, 6) else 6;
        const offset: f32 = if (turn_tile) tiles.length - tiles.width else 0;
        const x = (fl(col) + 0.5 - 0.5 * fl(columns)) * tiles.step + extra + offset / 2;
        const p = t.move(x, 0.008, 2.11 + fl(row) * 0.706).yaw(if (turn_tile) d.pi / 2 else 0);
        count += 1;
        if (count == visible and id == m.actor and m.phase == 'r' and (m.offer == 'r' or m.offer == 'd')) {
            panel(p.move(0, tiles.depth - 0.003, 0), tiles.width + 0.053, tiles.length + 0.067, gold, .lit);
        }
        tiles.draw(p, tile, back);
        extra += offset;
    }
}

fn rack(t: T, m: *const game.State, id: usize, own: bool, back: u32) void {
    var right: f32 = if (own) tiles.halfTray(m, id) else 4.785;
    for (m.melds[id]) |meld| {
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
            const p = t.move(x + w / 2, if (own) 0.104 else 0.008, if (own) 6.62 else 6.284).yaw(if (turn) d.pi / 2 else 0);
            const tile = if (meld.kind == 'c') meld.tile + @as(u8, @intCast(i)) else meld.tile;
            tiles.draw(p, if (closed and (i == 0 or i == 3)) null else tile, back);
            x += w + tiles.step - tiles.width;
        }
        right -= 0.17;
    }
    const n = m.counts[id];
    if (own) {
        // Dark oak, inset felt and a low brass lip, all inside the table.
        d.rect(t, 0, 0.047, 6.67, 13.96, 0.087, 0.87, 0x452725, .oak);
        panel(t.move(0, 0.096, 6.64), 13.77, 0.776, 0x252132, .cloth);
        d.rect(t, 0, 0.112, 7.087, 13.88, 0.044, 0.049, brass, .brass);
        for (m.tiles[0..n], 0..) |tile, i| {
            const raised = m.selected == i;
            const p = tiles.standing(m, id, i, raised);
            if (raised) panel(p.move(0, tiles.depth - 0.042, 0), tiles.width + 0.029, tiles.length + 0.026, gold, .lit);
            tiles.draw(p, tile, back);
        }
        return;
    }
    const left = @min(-fl(n) * tiles.step / 2, right - fl(n) * tiles.step - 0.17);
    for (0..n) |i| {
        const split: f32 = if (i + 1 == n and n % 3 == 2) 0.116 else 0;
        const p = t.move(left + (fl(i) + 0.5) * tiles.step + split, 0.008 + tiles.length / 2, 6.49);
        tiles.draw(p.pitch(-d.pi / 2), null, back);
    }
}

pub fn draw(g: *const r.Game) void {
    const ember = @import("table_catalog.zig").builtinKey(g.tableKey()).? == 3;
    const c = if (ember)
        Court{ .field = 0x81283b, .border = 0x411b28, .inlay = 0xdf7b43, .back = 0xbf3321, .thread = 0x91374b }
    else
        Court{ .field = 0x195959, .border = 0x10373c, .inlay = 0x58ad90, .back = 0x0e736c, .thread = 0x266b67 };
    cloth(ember, c);
    const m = &g.mahjong;
    if (m.phase == 0) return;
    wall(m, c.back);
    for (0..4) |i| {
        const t = seat(i);
        compass(t, m, i, g.clock);
        river(t, m, i, c.back);
        rack(t, m, i, i == g.localPlayer(), c.back);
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
    m.* = .{ .phase = 'r', .offer = 'd', .remaining = 70, .counts = @splat(1), .dora = .{ 0, 9, 18, 27, 33 }, .ready_at = .{ 31, 0, 10, 17 } };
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
        // projected corners in addition to the immediate wind markings.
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
            const p = d.project(vertex.p);
            try expect(p.x > 246 and p.x < 1012 and p.y > 81 and p.y < 556);
        }
    }
}

test "scene riichi concealed racks expose no faces or hand glyphs" {
    const std = @import("std");
    var buffer: [12000]d.Vertex = undefined;
    var frame = d.Frame{ .vertices = &buffer, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    d.scene = .{ .out = &frame, .eye = d.v(0, 13, 13) };
    defer d.scene = .{};
    const m = game.State{ .counts = @splat(14) };
    var g = r.Game{ .role = 1 };
    view(&g).show(&g, &frame);
    art.begin();
    rack(seat(1), &m, 1, false, 0x128874);
    art.finish(&frame);
    // All fourteen are shell instances. No private face mesh enters a batch.
    try std.testing.expect(frame.instanceCount == 14);
    const shell = @import("collection").catalog[@backingInt(art.Id.riichi_bone)];
    for (frame.batches.?[0..frame.batchCount]) |batch| try std.testing.expectEqual(shell.start, batch.firstIndex);
}
