// Fire from the player's actual opening position, with the same impulse and
// fixed physics step as a match. No probe bodies or repositioned pieces.
const r = @import("rules.zig");
const d = @import("draw.zig");
extern fn printf([*:0]const u8, ...) c_int;
extern fn physics_step() c_int;
extern fn body_read(id: c_int, out: *d.Pose) void;
extern fn body_wake(id: c_int) void;
extern fn body_added(id: c_int) c_int;
extern fn body_contacts(id: c_int) u64;

fn distance(a: d.V, b: d.V) f32 {
    const delta = a - b;
    return @sqrt(d.dot(delta, delta));
}

fn atRest(table: usize, players: usize) !void {
    var drift: f32 = 0;
    var slept: usize = 0;
    var clearance: f32 = r.halfW * 2;
    const map = r.maps[table];
    for (map.coins, 0..) |layout, round| {
        var g = r.Game{ .table = table, .round = round, .players = players };
        g.layout();
        for (0..r.maxPlayers) |seat| {
            for ([_]usize{ seat, r.cupIndex(seat) }) |i| {
                const b = g.bodies[i];
                if (b.alive != (seat < players) or (body_added(b.id) != 0) != b.alive) return error.WrongSeatOccupancy;
            }
        }
        // Every bumper stays on the board even with only two players.
        for (g.props(), map.shards) |b, p| {
            if (b.kind != .shard or b.dim[0] != @import("shapes.zig").width or body_added(b.id) == 0) return error.MissingBumper;
            if (distance(b.pos(), d.v(p[0], 0.095, p[2])) > 0.001) return error.MisplacedBumper;
        }
        // The host starts at the authored pose, with no warm-up simulation.
        for (g.timbers(), map.timbers) |b, wood| {
            if (!b.alive or distance(b.pos(), wood.p) != 0 or d.rigid(b.pose).y[1] < 0.999) return error.BridgeUnstable;
        }
        const coins = g.coins();
        for (coins, layout, [_]u8{ 1, 1, 3, 1 }, 0..) |b, p, value, i| {
            if (b.kind != .coin or r.coinValues[i] != value) return error.CoinValue;
            const radius: f32 = if (value == 3) 0.435 else 0.283;
            if (b.dim[0] != radius or b.dim[1] != 0.132 or b.dim[2] != radius) return error.CoinSize;
            if (!b.alive or distance(b.pos(), p) > 0.02 or impacts(b) != 0) return error.CoinDislodged;
            for (coins[0..i]) |other| {
                clearance = @min(clearance, distance(b.pos(), other.pos()) - radius - other.dim[0]);
            }
        }
        if (physics_step() != 0) return error.AwakeOpening;
        // Wake the entire set only in this test, including supports and coins.
        // Any unsupported or intersecting piece will shift under gravity.
        for (g.bodies) |b| if (b.alive and b.kind != .shard) body_wake(b.id);
        var lastActive: usize = 0;
        for (1..241) |tick| {
            if (physics_step() != 0) lastActive = tick;
            for (g.bodies) |b| {
                if (!b.alive) continue;
                var pose: d.Pose = undefined;
                body_read(b.id, &pose);
                drift = @max(drift, distance(b.pos(), pose.pos()));
            }
        }
        if (lastActive == 240 or drift > 0.002) return error.TableNotStill;
        slept = @max(slept, lastActive + 1);
    }
    if (clearance < 2 * r.radius) return error.CoinsTooClose;
    _ = printf("PASS layout %zu players %zu: 1/1/3/1, min coin gap %.3f, asleep by tick %zu, drift %.6f\n", table, players, @as(f64, clearance), slept, @as(f64, drift));
}

fn shoot(table: usize, direction: d.V, power: f32) r.Game {
    return shootFrom(table, 0, 0, direction, power);
}
fn shootFrom(table: usize, round: usize, seat: usize, direction: d.V, power: f32) r.Game {
    var g = r.Game{ .table = table, .round = round };
    g.layout();
    g.player = seat;
    g.enter(.aim);
    g.fire(d.norm(direction) * d.s(r.launchSpeed(power)));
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

// Aim a known perpendicular distance from the coin centre. Return the speed
// transferred on first contact, normalised by the incoming crest's speed.
fn coinTransfer(table: usize, index: usize, offset: f32) !f32 {
    const seat: usize = if (index == 3) 1 else 0;
    const delta = (r.maps[table].coins[0][index] - r.spawn(table, seat)) * d.v(1, 0, 1);
    const along = @sqrt(d.dot(delta, delta) - offset * offset);
    const ray = delta * d.s(along) + d.v(-delta[2], 0, delta[0]) * d.s(offset);
    var g = shootFrom(table, 0, seat, ray, 0.73);
    const coin = &g.bodies[r.coinIndex(index)];
    const pawn = &g.bodies[seat];
    const start = coin.pos();
    while (g.phase == .rolling) {
        const incoming = pawn.pose.speed;
        try step(&g);
        if (impacts(pawn.*) != 0) {
            if (impacts(pawn.*) != bit(coin.*)) return error.CoinPathBlocked;
            if (coin.pose.speed == 0) return error.NoCoinImpulse;
            return coin.pose.speed / incoming;
        }
        if (d.dot(pawn.pos() - start, ray) >= 0) {
            if (distance(coin.pos(), start) > 0.001) return error.MovedOnMiss;
            return 0;
        }
    }
    return error.ShortOfCoin;
}

fn coinSizes() !void {
    const small = try coinTransfer(0, 0, 0);
    const large = try coinTransfer(0, 2, 0);
    if (large <= 0 or small <= large) return error.CoinMass;
    // Centre distances .643 and .795 are the two collision boundaries.
    if (try coinTransfer(0, 0, -0.72) != 0) return error.SmallCoinTooWide;
    if (try coinTransfer(1, 2, -0.72) == 0) return error.LargeCoinTooNarrow;
    if (try coinTransfer(1, 2, -0.88) != 0) return error.LargeCoinTooWide;
    for (0..r.maps.len) |table| {
        if (try coinTransfer(table, 3, 0) == 0) return error.FourthCoinUnreachable;
    }
    _ = printf("PASS coin transfer small %.3f large %.3f, offset .72 misses small / hits large, .88 clears large, fourth coin hit in both layouts\n", @as(f64, small), @as(f64, large));
}

// Clip the near diagonal silver on the last rack of a duel. The glancing
// blow should send it into the outer silver without a second crest contact.
fn carom() !void {
    var g = r.Game{ .table = 0, .round = 2, .players = 2 };
    g.layout();
    g.enter(.aim);
    const pawn = g.bodies[g.player];
    const front = g.bodies[r.coinIndex(3)];
    const back = g.bodies[r.coinIndex(1)];
    const ray = d.v(1, 0, -0.362);
    g.fire(d.norm(ray) * d.s(r.launchSpeed(0.80)));
    while (g.phase == .rolling) try step(&g);
    if (impacts(pawn) != bit(front) or impacts(back) & bit(front) == 0) return error.NoCoinChain;
    if (g.nearest(1) != 0 or g.nearest(3) != 0) return error.CaromDidNotContestBoth;
    _ = printf("PASS duel round three: fourth silver struck second, shooter nearest to both\n");
}

// Give each seat the same first-shot probe. Hit its matching prop and verify
// that the normal velocity reverses, independent of contact pair ordering.
fn bank(table: usize, seat: usize) !void {
    var g = r.Game{ .table = table, .round = seat % 3 };
    g.layout();
    g.player = seat;
    g.enter(.aim);
    const prop = &g.bodies[r.propIndex(seat)];
    const start = prop.pos();
    const pawn = g.bodies[g.player];
    const direction = d.norm((start - pawn.pos()) * d.v(1, 0, 1));
    g.fire(direction * d.s(r.launchSpeed(0.53)));
    while (g.phase == .rolling) {
        const incoming = g.velocity;
        try step(&g);
        if (impacts(pawn) == 0) continue;
        if (impacts(pawn) != bit(prop.*)) return error.BlockedBank;
        for (g.contacts[0..g.contactCount]) |hit| {
            if (hit.a != pawn.id and hit.b != pawn.id) continue;
            const normal = d.v(hit.nx, hit.ny, hit.nz);
            const before = d.dot(incoming, normal);
            const after = d.dot(g.velocity, normal);
            if (before * after >= 0 or @abs(after) < 0.8 * @abs(before)) return error.WeakRebound;
            if (distance(start, prop.pos()) > 0.001) return error.BumperMoved;
            _ = printf("PASS layout %zu seat %zu bank: normal speed %.3f -> %.3f\n", table, seat, @as(f64, before), @as(f64, after));
            return;
        }
        return error.NoBankContact;
    }
    return error.ShortOfBumper;
}

fn through(table: usize, span: usize, slope: f32) !void {
    var g = shoot(table, d.v(slope, 0, -1), 0.65);
    const beam = g.bodies[r.timberIndex(span)];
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
            _ = printf("PASS layout %zu: through timber %zu, slope %.2f at 65%%, center/clear ticks %zu/%zu, headroom %.3f\n", table, span, @as(f64, slope), center, tick, @as(f64, gap));
            return;
        }
    }
    return error.ShortOfGate;
}

fn collapse(table: usize, slope: f32) !void {
    var g = shoot(table, d.v(slope, 0, -1), 1);
    const support = g.bodies[r.timberIndex(1)];
    const target = r.coinIndex(1);
    const coin = g.bodies[target];
    const beam = &g.bodies[r.timberIndex(2)];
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
        closest = @min(closest, distance(g.bodies[target].pos(), pawn.pos()));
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
    const moved = distance(coin.pos(), g.bodies[target].pos());
    if (!g.bodies[target].alive or moved < 0.5 or fall < 0.28) return error.IncompleteCollapse;
    _ = printf("PASS layout %zu: slope %.2f at 100%%, pier/coin ticks %zu/%zu, beam end fell %.3f, second silver moved %.3f, min crest gap %.3f\n", table, @as(f64, slope), hit, indirect, @as(f64, fall), @as(f64, moved), @as(f64, gap));
}

fn outside(table: usize, slope: f32, power: f32) !void {
    var g = shoot(table, d.v(slope, 0, -1), power);
    const coin = g.coins()[0];
    const beam = g.bodies[r.timberIndex(2)];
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
    const moved = distance(coin.pos(), g.coins()[0].pos());
    if (hit == 0 or moved < 0.4 or g.nearest(0) != 0) return error.OuterCoinNotWon;
    _ = printf("PASS layout %zu: outside, slope %.2f power %.2f, hit tick %zu, first silver moved %.3f, player nearest\n", table, @as(f64, slope), @as(f64, power), hit, @as(f64, moved));
}

// Exercise every possible opening pairing, including modest aiming errors.
// The real map must break the line of play without granting invulnerability.
fn openings() !void {
    var attempts: usize = 0;
    for (0..r.maps.len) |table| {
        for (2..r.maxPlayers + 1) |count| {
            for (0..3) |round| {
                for (0..count) |shooter| {
                    for (0..count) |other| {
                        if (shooter == other) continue;
                        for ([_]f32{ -0.71, -0.55, -0.30, -0.10, 0, 0.10, 0.30, 0.55, 0.71 }) |offset| {
                            var g = r.Game{ .table = table, .round = round, .players = count };
                            g.layout();
                            g.player = shooter;
                            g.enter(.aim);
                            const pawn = g.bodies[shooter];
                            const target = g.bodies[other];
                            const ray = (target.pos() - pawn.pos()) * d.v(1, 0, 1);
                            const direction = d.norm(ray + d.norm(d.cross(ray, d.Y)) * d.s(offset));
                            g.fire(direction * d.s(r.launchSpeed(1)));
                            var first: u64 = 0;
                            while (g.phase == .rolling) {
                                try step(&g);
                                if (first == 0) first = impacts(pawn);
                            }
                            if (first & bit(target) != 0 or !g.bodies[other].alive) {
                                _ = printf("layout %zu round %zu seats %zu shot %zu->%zu offset %.2f\n", table, round, count, shooter, other, @as(f64, offset));
                                return error.UnprotectedOpening;
                            }
                            attempts += 1;
                        }
                    }
                }
            }
        }
    }
    _ = printf("PASS %zu full-power openings, no direct first contact or target elimination\n", attempts);
}

// Compare the actual colliders and landed pieces after each client's room
// rotation. The order south/north/east/west is deliberately not cyclical.
fn sameFrame(a: d.T, b: d.T, lhs: r.Body, rhs: r.Body) !void {
    if (lhs.kind != rhs.kind or distance(lhs.dim, rhs.dim) > 0.0001) return error.DifferentShape;
    const l = d.rigid(lhs.pose);
    const h = d.rigid(rhs.pose);
    if (distance(a.at(l.p), b.at(h.p)) > 0.0001 or
        distance(a.dir(l.x), b.dir(h.x)) > 0.0001 or
        distance(a.dir(l.y), b.dir(h.y)) > 0.0001) return error.DifferentLanding;
}

fn approaches(table: usize) !void {
    if (r.halfW != r.halfL) return error.RectangularBoard;
    for (0..3) |round| {
        var board = r.Game{ .table = table, .round = round };
        board.layout();
        var closest = [_]f32{ 100, 100, 100, 100 };
        var lanes = [_]usize{ 0, 0, 0, 0 };
        for (0..r.maxPlayers) |seat| {
            for ([_]@import("inn.zig").Mode{ .lan, .online }) |mode| {
                board.inn.mode = mode;
                board.role = 1;
                const home = r.stage(&board);
                board.role = @intCast(seat + 1);
                const view = r.stage(&board);
                if (distance(view.at(r.seats[seat]), home.at(r.seats[0])) > 0.0001 or
                    distance(view.at(board.bodies[seat].pos()), home.at(board.bodies[0].pos())) > 0.0001) return error.UnequalSpawn;
                try sameFrame(view, home, board.bodies[r.cupIndex(seat)], board.bodies[r.cupIndex(0)]);
                try sameFrame(view, home, board.bodies[r.propIndex(seat)], board.bodies[r.propIndex(0)]);
                for (0..3) |part| try sameFrame(view, home, board.timbers()[3 * seat + part], board.timbers()[part]);
            }
            // Compare the nearest single and the crown. Also count direct
            // single-coin opportunities, including the asymmetric extra coin.
            const start = board.bodies[seat].pos();
            for (board.coins(), r.coinValues, 0..) |coin, value, j| {
                const delta = (coin.pos() - start) * d.v(1, 0, 1);
                var g = shootFrom(table, round, seat, delta, 0.60);
                const pawn = g.bodies[seat];
                while (g.phase == .rolling and impacts(pawn) == 0) try step(&g);
                const direct = impacts(pawn) == bit(g.bodies[r.coinIndex(j)]);
                if (value == 1) {
                    const gap = distance(start, coin.pos());
                    closest[seat] = @min(closest[seat], gap);
                    if (direct) lanes[seat] += 1;
                } else {
                    if (!direct) return error.CrownBlocked;
                }
            }
        }
        _ = printf("Map %zu round %zu: nearest singles %.2f/%.2f/%.2f/%.2f, direct singles %zu/%zu/%zu/%zu\n", table, round + 1, @as(f64, closest[0]), @as(f64, closest[1]), @as(f64, closest[2]), @as(f64, closest[3]), lanes[0], lanes[1], lanes[2], lanes[3]);
    }
}

pub fn testRoutes() !void {
    try openings();
    for (0..r.maps.len) |table| {
        try approaches(table);
        try atRest(table, 2);
        try atRest(table, 3);
        try atRest(table, 4);
        for (0..r.seats.len) |seat| try bank(table, seat);
    }
    try coinSizes();
    try carom();
    try through(0, 2, 0);
    try through(1, 2, -0.07);
    try through(1, 2, 0.07);
    try collapse(0, 0.30);
    try collapse(1, 0.35);
    try outside(0, -3.63, 0.57);
    try outside(1, 3.28, 0.57);
}
