const r = @import("rules.zig");
const d = @import("draw.zig");
extern fn printf([*:0]const u8, ...) c_int;
fn send(g: *r.Game, input: d.Input) void {
    r.update(g, input);
}
fn click(g: *r.Game, x: f32, y: f32) void {
    send(g, .{ .dt = 0.02, .x = x, .y = y, .keys = 0, .down = 1, .pressX = x, .pressY = y, .pressed = 1, .released = 0, .cancel = 0 });
}
pub fn testMatch() c_int {
    var g = r.Game{};
    var f: d.Frame = undefined;
    d.out = &f;
    click(&g, 346, 488);
    click(&g, 882, 391);
    if (g.phase != .walk) return 1;
    const idle = d.Input{ .dt = 1.0 / 60.0, .x = 0, .y = 0, .keys = 0, .down = 0, .pressed = 0, .released = 0, .cancel = 0 };
    var starters = [_]usize{ 99, 99, 99 };
    var seen = [_]bool{ false, false, false };
    for (0..15000) |_| {
        if (g.phase == .aim and !seen[g.round]) {
            starters[g.round] = g.player;
            seen[g.round] = true;
        }
        if (g.phase == .aim and g.player == 0) {
            click(&g, 640, 401);
            var release = idle;
            release.released = 1;
            release.x = 610 + d.fl(g.shots[0]) * 23;
            release.y = 490;
            send(&g, release);
        } else if (g.phase == .settle and g.time > 0.6) click(&g, 640, 541) else if (g.phase == .finish) break else send(&g, idle);
    }
    if (g.phase != .finish or g.deals != 3 or g.totalShots > 27) return 2;
    for (starters, 0..) |starter, i| if (starter != i) return 3;
    _ = printf("whole match PASS shots=%d, starters=0,1,2\n", @as(c_int, @intCast(g.totalShots)));
    click(&g, 640, 520);
    if (g.phase != .arrive or g.totalShots != 0 or g.scores[0] + g.scores[1] + g.scores[2] != 0) return 4;
    // A strict draw does not assign the coin, and heights must not break the draw.
    g.bodies[0].pose.x = -1;
    g.bodies[1].pose.x = 1;
    g.bodies[3].pose.x = 0;
    g.bodies[0].pose.z = 0;
    g.bodies[1].pose.z = 0;
    g.bodies[3].pose.z = 0;
    g.bodies[0].pose.y = 1.4;
    if (g.nearest(0) != -1) return 5;
    g.bodies[0].alive = false;
    if (g.nearest(0) != 1) return 6;
    for (3..6) |i| g.bodies[i].alive = false;
    g.advance();
    if (g.phase != .settle or g.winner() != -1 or g.gains[0] + g.gains[1] + g.gains[2] != 0) return 7;
    g.layout();
    for (0..3) |i| g.bodies[i].alive = false;
    g.advance();
    if (g.phase != .settle or g.winner() != -1) return 8;
    g.layout();
    g.enter(.aim);
    g.fire(d.v(0, 0, 9));
    for (0..180) |_| {
        if (g.phase != .rolling) break;
        send(&g, idle);
    }
    if (g.bodies[0].alive or g.player != 1 or g.phase != .aim) return 9;
    g.layout();
    g.enter(.aim);
    const old = g.bodies[14].pos();
    g.fire(d.norm(d.v(-1.24, 0, -3.16)) * d.s(9.6));
    for (0..750) |_| {
        if (g.phase != .rolling) break;
        send(&g, idle);
    }
    const delta = old - g.bodies[14].pos();
    if (d.dot(delta, delta) < 0.02 or g.phase == .rolling) return 10;
    _ = printf("PASS restart, tie, out, empty table, tower displacement %0.3f\n", @as(f64, @sqrt(d.dot(delta, delta))));
    g.layout();
    g.enter(.aim);
    var quick = idle;
    quick.pressX = 780;
    quick.pressY = 300;
    quick.x = 741;
    quick.y = 387;
    quick.pressed = 1;
    quick.released = 1;
    send(&g, quick);
    if (g.phase != .rolling or g.shots[0] != 1) return 11;
    return 0;
}

extern fn body_contacts(id: c_int) u64;
pub fn stress() c_int {
    var g = r.Game{};
    var f: d.Frame = undefined;
    d.out = &f;
    var chain = false;
    var bounced = false;
    var knocked = false;
    var maxSteps: usize = 0;
    for (0..90) |index| {
        g.round = (index / 15) % 3;
        g.table = (index / 45) % 2;
        g.layout();
        g.player = 0;
        g.enter(.aim);
        const origin = g.bodies[0].pos();
        const target = g.bodies[if (index % 2 == 0) @as(usize, 10) else 16].pos();
        const offset = (d.rand(index * 17) - 0.5) * 1.9;
        const direction = d.norm((target - origin + d.v(offset, 0, 0)) * d.v(1, 0, 1));
        const before = [3]d.V{ g.bodies[3].pos(), g.bodies[4].pos(), g.bodies[5].pos() };
        g.fire(direction * d.s(7.3 + 3.2 * d.rand(index + 14)));
        var n: usize = 0;
        while (n < 1440 and g.phase == .rolling) : (n += 1) {
            g.time += 1.0 / 120.0;
            g.move(1.0 / 120.0);
        }
        if (g.phase == .rolling) {
            _ = printf("not asleep index=%d\n", @as(c_int, @intCast(index)));
            return 16;
        }
        maxSteps = @max(n, maxSteps);
        for (0..3) |i| {
            const coin = g.bodies[i + 3];
            const mask = body_contacts(coin.id);
            const delta = coin.pos() - before[i];
            // Table is id 0, crests 1..3, coins 4..6, mugs 7..8, shards
            // 9..10, blocks 11..22. Exclude direct hits by other moving pieces.
            if (mask >> 11 != 0 and (mask & 0x1fe) == 0 and d.dot(delta, delta) > 0.0025) chain = true;
        }
        if ((body_contacts(1) & 0x600) != 0) bounced = true;
        for (g.bodies[10..22]) |b| if (@abs(b.pose.qx) + @abs(b.pose.qz) > 0.4) {
            knocked = true;
        };
    }
    _ = printf("90 shots: settled, slowest=%d steps, tilted block=%d indirect coin=%d shard contact=%d\n", @as(c_int, @intCast(maxSteps)), @as(c_int, @intFromBool(knocked)), @as(c_int, @intFromBool(chain)), @as(c_int, @intFromBool(bounced)));
    if (!knocked or !chain or !bounced) return 17;
    return 0;
}
