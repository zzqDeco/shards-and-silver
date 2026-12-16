// Fire from the player's actual opening position, with the same impulse and
// fixed physics step as a match. No probe bodies or repositioned pieces.
const r = @import("rules.zig");
const d = @import("draw.zig");
extern fn printf([*:0]const u8, ...) c_int;
extern fn physics_step() c_int;
extern fn body_read(id: c_int, out: *d.Pose) void;
extern fn body_contacts(id: c_int) u64;

fn distance(a: d.V, b: d.V) f32 {
    const delta = a - b;
    return @sqrt(d.dot(delta, delta));
}

fn atRest(table: usize) !void {
    var drift: f32 = 0;
    var slept: usize = 0;
    const map = r.maps[table];
    for (0..3) |round| {
        var g = r.Game{ .table = table, .round = round };
        g.layout();
        // Check that pre-settling itself did not knock anything over.
        for (g.bodies[r.logStart..], map.timbers) |b, wood| {
            if (!b.alive or distance(b.pos(), wood.p) > 0.02 or d.rigid(b.pose).y[1] < 0.999) return error.BridgeUnstable;
        }
        for (g.bodies[3..6], map.coins[round]) |b, p| {
            if (!b.alive or distance(b.pos(), p) > 0.02) return error.CoinDislodged;
        }
        // Newly placed mugs start awake. Follow all bodies for two seconds.
        var lastActive: usize = 0;
        for (1..241) |tick| {
            if (physics_step() != 0) lastActive = tick;
            for (g.bodies) |b| {
                var pose: d.Pose = undefined;
                body_read(b.id, &pose);
                drift = @max(drift, distance(b.pos(), pose.pos()));
            }
        }
        if (lastActive == 240 or drift > 0.002) return error.TableNotStill;
        slept = @max(slept, lastActive + 1);
    }
    _ = printf("PASS table %zu: all rounds asleep by tick %zu, peak drift %.6f\n", table, slept, @as(f64, drift));
}

fn shoot(table: usize, slope: f32, power: f32) r.Game {
    var g = r.Game{ .table = table };
    g.layout();
    g.enter(.aim);
    g.fire(d.norm(d.v(slope, 0, -1)) * d.s(r.launchSpeed(power)));
    return g;
}

fn step(g: *r.Game) !void {
    const dt = 1.0 / 120.0;
    g.time += dt;
    if (g.time > 6) return error.RouteNeverSettled;
    g.contactCount = 0;
    g.move(dt);
}

fn bit(b: r.Body) u64 {
    return @as(u64, 1) << @intCast(b.id);
}

// Jolt body 0 is the fixed tabletop.
fn impacts(b: r.Body) u64 {
    return body_contacts(b.id) & ~@as(u64, 1);
}

fn through(table: usize, span: usize, slope: f32) !void {
    var g = shoot(table, slope, 0.65);
    const beam = g.bodies[r.logStart + span];
    const frame = d.rigid(beam.pose);
    const depth = beam.dim[2] / 2 + r.radius;
    if (d.dot(g.bodies[0].pos() - frame.p, frame.z) <= depth) return error.StartInsideGate;
    var tick: usize = 0;
    var center: usize = 0;
    var gap: f32 = beam.dim[1] + beam.pose.y;
    while (g.phase == .rolling) {
        try step(&g);
        tick += 1;
        const pawn = g.bodies[0];
        if (!pawn.alive or impacts(pawn) != 0) return error.BlockedGate;
        const delta = pawn.pos() - frame.p;
        const z = d.dot(delta, frame.z);
        if (z > depth) continue;
        if (@abs(d.dot(delta, frame.x)) + r.radius > beam.dim[0] / 2) return error.MissedSpan;
        gap = @min(gap, -delta[1] - (beam.dim[1] + pawn.dim[1]) / 2);
        if (gap <= 0) return error.NoVerticalClearance;
        if (center == 0 and z <= 0) center = tick;
        if (z < -depth) {
            _ = printf("PASS table %zu: through timber %zu, slope %.2f at 65%%, center/clear ticks %zu/%zu, headroom %.3f\n", table, span, @as(f64, slope), center, tick, @as(f64, gap));
            return;
        }
    }
    return error.ShortOfGate;
}

fn collapse(table: usize, slope: f32) !void {
    var g = shoot(table, slope, 1);
    const support = g.bodies[r.logStart + 1];
    const coin = g.bodies[4];
    const beam = &g.bodies[r.logStart + 2];
    const height = beam.pose.y;
    var fall: f32 = 0;
    var closest = distance(coin.pos(), g.bodies[0].pos());
    var tick: usize = 0;
    var hit: usize = 0;
    var indirect: usize = 0;
    while (g.phase == .rolling) {
        try step(&g);
        tick += 1;
        const pawn = g.bodies[0];
        closest = @min(closest, distance(g.bodies[4].pos(), pawn.pos()));
        if (hit == 0 and impacts(pawn) != 0) {
            if (impacts(pawn) != bit(support)) return error.MissedPier;
            hit = tick;
        }
        if (indirect == 0 and impacts(coin) != 0) {
            if (hit == 0 or hit >= tick or impacts(coin) != bit(support)) return error.NoWoodChain;
            indirect = tick;
        }
        // An intact far support can keep the center up while one end drops.
        const end = beam.pose.y - @abs(d.rigid(beam.pose).x[1]) * beam.dim[0] / 2;
        fall = @max(fall, height - end);
    }
    const gap = closest - r.radius - coin.dim[0];
    if (indirect == 0) return error.NoWoodChain;
    if (gap <= 0 or impacts(coin) & bit(g.bodies[0]) != 0) return error.DirectCoinContact;
    const moved = distance(coin.pos(), g.bodies[4].pos());
    if (!g.bodies[4].alive or moved < 0.5 or fall < 0.28) return error.IncompleteCollapse;
    _ = printf("PASS table %zu: slope %.2f at 100%%, pier/coin ticks %zu/%zu, beam end fell %.3f, coin 2 moved %.3f, min crest gap %.3f\n", table, @as(f64, slope), hit, indirect, @as(f64, fall), @as(f64, moved), @as(f64, gap));
}

fn outside(table: usize, slope: f32, power: f32) !void {
    var g = shoot(table, slope, power);
    const coin = g.bodies[3];
    const beam = g.bodies[r.logStart + (if (table == 0) @as(usize, 2) else 4)];
    const side: f32 = if (table == 0) -1 else 1;
    const end = d.rigid(beam.pose).move(side * beam.dim[0] / 2, 0, 0);
    var tick: usize = 0;
    var hit: usize = 0;
    while (g.phase == .rolling) {
        try step(&g);
        tick += 1;
        const pawn = g.bodies[0];
        if (hit == 0 and impacts(pawn) != 0) {
            if (impacts(pawn) != bit(coin) or side * (pawn.pose.x - end.p[0]) <= r.radius) return error.BlockedOuterLane;
            hit = tick;
        }
    }
    const moved = distance(coin.pos(), g.bodies[3].pos());
    if (hit == 0 or moved < 0.4 or g.nearest(0) != 0) return error.OuterCoinNotWon;
    _ = printf("PASS table %zu: outside, slope %.2f power %.2f, hit tick %zu, coin 1 moved %.3f, player nearest\n", table, @as(f64, slope), @as(f64, power), hit, @as(f64, moved));
}

pub fn testRoutes() !void {
    try atRest(0);
    try atRest(1);
    try through(0, 2, 0);
    try through(1, 2, -0.53);
    try through(1, 4, 0.38);
    try collapse(0, 0.30);
    try collapse(1, 0.04);
    try outside(0, -1.20, 0.69);
    try outside(1, 1.60, 0.63);
}
