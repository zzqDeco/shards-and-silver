// One native world per ranked table. Only the broker advances its clock.
const r = @import("rules.zig");
const d = @import("draw.zig");
const wire = @import("online.zig");
extern fn body_spin(id: c_int) f32;
var g: r.Game = undefined;

export fn referee_start(table: u32) c_int {
    if (table >= r.maps.len) return -1;
    g = .{ .table = table, .players = r.maxPlayers, .role = 1, .net = .{ .live = true, .locked = true, .links = r.fullMask, .waiting = r.fullMask } };
    g.layout();
    if (g.failure != null) return -1;
    g.enter(.aim);
    return 0;
}

export fn referee_tick(input: ?*const wire.Move, out: *wire.Snapshot) c_int {
    if (input == null and g.phase != .aim) return -1;
    const dt = 1.0 / 20.0;
    g.contactCount = 0;
    g.time += dt;
    g.hit = @max(0, g.hit - 3 * dt);
    g.drop = @max(0, g.drop - dt);
    switch (g.phase) {
        .aim => if (input) |move| {
            const m = move.*;
            if (m.role == g.player + 1 and m.phase == @backingInt(r.State.aim) and
                m.table == g.table and m.round == g.round and m.serial == g.totalShots and m.valid())
            {
                m.apply(&g);
                if (m.release == 1) {
                    g.aim = g.aim / d.s(@sqrt(d.dot(g.aim, g.aim)));
                    g.fire(g.aim * d.s(r.launchSpeed(g.power)));
                    g.net.launchSpin = body_spin(g.bodies[g.player].id);
                }
            }
        } else {
            // Consume the turn without launching a body. Advance the serial
            // so retries for this seat cannot fire on a later turn.
            g.shots[g.player] += 1;
            g.totalShots += 1;
            g.advance();
        },
        .rolling => g.move(dt),
        // Leave four full seconds to read the awards after the reveal.
        .settle => if (g.time >= r.resultsAt + 4) {
            if (g.round == 2) {
                g.enter(.finish);
            } else {
                g.round += 1;
                g.layout();
                if (g.failure != null) return -1;
                g.enter(.aim);
            }
        },
        .finish => {},
        else => unreachable,
    }
    if (g.failure != null) return -1;
    g.net.hitCount = g.contactCount;
    @memcpy(g.net.hits[0..g.contactCount], g.contacts[0..g.contactCount]);
    out.* = wire.snapshot(&g, null);
    return 0;
}
