const r = @import("rules.zig");
const d = @import("draw.zig");
const camera = @import("camera.zig");
extern fn printf([*:0]const u8, ...) c_int;
extern fn body_spin(id: c_int) f32;
extern fn body_read(id: c_int, out: *d.Pose) void;
extern fn body_contacts(id: c_int) u64;
extern fn body_added(id: c_int) c_int;

const idle = d.Input{ .dt = 1.0 / 60.0, .x = 0, .y = 0, .keys = 0, .down = 0, .pressed = 0, .released = 0, .cancel = 0 };
fn press(p: d.Point) d.Input {
    var in = idle;
    in.pressed = 1;
    in.down = 1;
    in.x = p.x;
    in.y = p.y;
    in.pressX = p.x;
    in.pressY = p.y;
    return in;
}
fn drag(p: d.Point, dx: f32, dy: f32) d.Input {
    var in = press(p);
    in.x += dx;
    in.y += dy;
    in.down = 0;
    in.released = 1;
    return in;
}
fn tap(x: f32, y: f32) d.Input {
    return drag(.{ .x = x, .y = y }, 0, 0);
}
fn step(g: *r.Game, in: d.Input) void {
    r.update(g, in);
    camera.update(g, d.out, in.dt);
}
fn rest(g: *r.Game, ticks: usize) void {
    for (0..ticks) |_| step(g, idle);
}
fn face(g: *const r.Game, offset: f32) d.Point {
    const b = g.bodies[0];
    return d.project(r.origin(g) + b.pos() + d.v(offset, b.dim[1] / 2, 0));
}
fn pullFrom(g: *const r.Game, target: d.V, pixels: f32) d.Input {
    // Project into the same plane as the pressed crest face.
    const p = face(g, 0);
    const q = d.project(r.origin(g) + d.v(target[0], g.bodies[0].pos()[1] + 0.1, target[2]));
    const pull = d.norm(d.v(p.x - q.x, p.y - q.y, 0)) * d.s(pixels);
    var in = drag(p, pull[0], pull[1]);
    in.touch = 1;
    return in;
}
fn bit(b: r.Body) u64 {
    return @as(u64, 1) << @intCast(b.id);
}

fn start(g: *r.Game, table: usize) !void {
    step(g, idle);
    step(g, tap(196, 614));
    if (g.phase != .buy) return error.PaymentNotStarted;
    rest(g, 220);
    if (g.phase != .choose) return error.MissingTransit;
    for (0..50) |_| {
        if (g.phase != .choose) break;
        step(g, idle);
    }
    if (g.phase != .walk or g.table != table) return error.MissingAutomaticWalk;
}

fn testCups() !void {
    const spacing = r.cupAnchor(0, 0).p - r.cupAnchor(1, 0).p;
    if (d.dot(spacing, spacing) < 0.01) return error.IdenticalCupPlacements;
    var g = r.Game{};
    for (0..2) |table| {
        try start(&g, table);
        var waited: usize = 0;
        var mask: u32 = 0;
        for ([_]f32{ 3.08, 2.92, 4.27 }, 0..) |landing, i| {
            const id = g.bodies[r.cupIndex(i)].id;
            if (g.placed != mask or body_added(id) != 0) return error.CupNotCarried;
            for (0..400) |_| {
                if (g.placed != mask) break;
                if (g.phase == .wait) waited += 1;
                step(&g, idle);
            }
            mask |= @as(u32, 1) << @intCast(i);
            if (g.placed != mask or body_added(id) == 0 or @abs(g.time - landing) > 0.02) return error.CupSequence;
            const at = r.cupAnchor(table, i);
            var pose: d.Pose = undefined;
            body_read(id, &pose);
            const offset = pose.pos() - at.p;
            if (d.dot(offset, offset) > 1e-6 or d.dot(d.rigid(pose).x, at.x) < 0.99999) return error.CupLanding;
            _ = printf("cup table=%d id=%d landed=(%.2f,%.2f) at=%.3f\n", @as(c_int, @intCast(table)), id, @as(f64, at.p[0]), @as(f64, at.p[2]), @as(f64, g.time));
        }
        rest(&g, 180);
        if (waited < 89 or waited > 92 or g.phase != .aim or g.player != 0 or g.totalShots != 0) return error.MatchBeforeArrival;

        const cup = &g.bodies[r.cupIndex(0)];
        const at = cup.pos();
        step(&g, pullFrom(&g, at, 95));
        for (0..750) |_| {
            if (g.phase != .rolling) break;
            step(&g, idle);
        }
        const delta = cup.pos() - at;
        if (body_contacts(g.bodies[0].id) & bit(cup.*) == 0 or d.dot(delta, delta) < 0.04) return error.CupDidNotMove;
        if (g.shots[0] != 1 or g.phase != .aim or g.scores[0] != 0) return error.CupPenalty;
        _ = printf("PASS cup table=%d id=%d landed=(%.2f,%.2f) first strike moved=%.3f\n", @as(c_int, @intCast(table)), cup.id, @as(f64, at[0]), @as(f64, at[2]), @as(f64, @sqrt(d.dot(delta, delta))));
        step(&g, tap(76, 54));
    }
}

fn testTracking() !void {
    var g = r.Game{};
    g.layout();
    g.enter(.arrive);
    rest(&g, 420);
    const target = g.bodies[0].pos() + d.v(0.856, 0, -1);
    var pull = pullFrom(&g, target, 158);
    pull.released = 0;
    pull.down = 1;
    step(&g, pull);
    pull.pressed = 0;
    for (0..75) |_| step(&g, pull);
    const low = d.eye;
    const point = face(&g, 0);
    pull.released = 1;
    pull.down = 0;
    step(&g, pull);
    const released = face(&g, 0);
    if (g.phase != .rolling or @abs(point.x - released.x) + @abs(point.y - released.y) > 0.01) return error.JumpAtRelease;
    var high: f32 = low[1];
    var widest = d.focal;
    var last = d.eye;
    var lastZoom = d.focal;
    var hits: usize = 0;
    for (0..600) |_| {
        if (g.phase != .rolling) break;
        if (!d.visible(g.bodies[0].pos())) return error.LostCrest;
        high = @max(high, d.eye[1]);
        widest = @min(widest, d.focal);
        hits += g.contactCount;
        last = d.eye;
        lastZoom = d.focal;
        step(&g, idle);
    }
    if (hits == 0 or high <= last[1] or high <= low[1] or widest >= lastZoom) return error.NoSpeedTracking;
    if (g.phase != .aim or g.player != 1) return error.MissingHandOff;
    rest(&g, 45);
    const transit = d.eye[1];
    rest(&g, 65);
    if (transit <= high or transit <= d.eye[1] or !d.visible(g.bodies[1].pos())) return error.MissingCameraTransfer;
    _ = printf("PASS tracking y=%.2f (aim) %.2f (fast) %.2f (slow) %.2f (transfer) %.2f (opponent), hits=%d\n", @as(f64, low[1]), @as(f64, high), @as(f64, last[1]), @as(f64, transit), @as(f64, d.eye[1]), @as(c_int, @intCast(hits)));
}

fn testReturnToSeat() !void {
    const controls = @import("controls.zig");
    var farthest: f32 = 0;
    var smallest: f32 = 1280;
    for (0..2) |table| for ([_]u8{ 0, 2 }) |role| {
        var g = r.Game{ .role = role, .table = table };
        g.layout();
        g.player = g.localPlayer();
        g.enter(.arrive);
        camera.update(&g, d.out, idle.dt);
        g.enter(.aim);
        const pawn = &g.bodies[g.player];
        const origin = r.origin(&g);
        for (0..100) |_| camera.update(&g, d.out, idle.dt);
        const seat = d.eye;
        for ([_]f32{ -5.3, 0, 5.3 }) |x| for ([_]f32{ -3.2, 0, 3.2 }) |z| {
            // Only move the displayed pose. We test the sight line and
            // screen pick after a slide, without advancing the physics.
            pawn.pose.x = x;
            pawn.pose.z = z;
            for (0..100) |_| camera.update(&g, d.out, idle.dt);
            const delta = d.eye - seat;
            farthest = @max(farthest, @sqrt(d.dot(delta, delta)));
            const center = origin + pawn.pos() + d.v(0, 0.10, 0);
            const p = d.project(center);
            if (p.x < 70 or p.x > 1210 or p.y < 100 or p.y > 650) return error.CrestNotInReach;
            const diameter = 2 * (d.project(center + d.right * d.s(r.radius)).x - p.x);
            smallest = @min(smallest, diameter);
            _ = controls.update(&g, press(p));
            if (!g.drag or d.dot(g.strike, g.strike) > 0.0001) return error.CrestMissAfterMove;
            controls.cancel(&g);
        };
    };
    _ = printf("Seat after 36 moves: eye shift max=%.3f, crest diameter min=%.1f px\n", @as(f64, farthest), @as(f64, smallest));
    if (farthest > 1.6 or smallest < 60) return error.CameraLeftSeat;
}

fn testObstruction() !void {
    var g = r.Game{};
    g.layout();
    g.enter(.arrive);
    rest(&g, 420);
    // Point away from the near mug so the low camera has to look through it.
    const mug = r.cupIndex(0);
    const target = g.bodies[0].pos() * d.s(2) - g.bodies[mug].pos();
    var pull = pullFrom(&g, target, 110);
    pull.down = 1;
    pull.released = 0;
    step(&g, pull);
    pull.pressed = 0;
    const direction = g.aim;
    const power = g.power;
    for (0..90) |_| step(&g, pull);
    if (!camera.obstructs(&g, mug)) return error.CupNotGhosted;
    pull.keys = 32;
    step(&g, pull);
    pull.keys = 0;
    for (0..60) |_| step(&g, pull);
    if (camera.obstructs(&g, mug)) return error.CupStillGhosted;
    pull.released = 1;
    pull.down = 0;
    step(&g, pull);
    const drift = g.shotVelocity - direction * d.s(r.launchSpeed(power));
    if (d.dot(drift, drift) > 1e-6) return error.DriftDuringViewChange;
    _ = printf("PASS low-view occlusion, overhead clearance, same release after mid-pull switch\n");
}

fn testMatch() !void {
    var g = r.Game{};
    try start(&g, 0);
    var rounds: usize = 0;
    var scores = [_]u8{ 0, 0, 0 };
    var lastTurn: usize = 99;
    var maxStep: f32 = 0;
    var contacts: usize = 0;
    var handovers: usize = 0;
    for (0..15000) |_| {
        const pos = d.eye;
        const prior = g.phase;
        var in = idle;
        if (g.phase == .aim) {
            if (lastTurn != g.round) {
                if (g.player != g.round) return error.StarterOrder;
                lastTurn = g.round;
            }
            if (g.player == 0 and g.time > 1.6) {
                in = drag(face(&g, 0), 0, 35);
            }
        }
        const earlyTap = prior == .settle and g.time == 0;
        if (earlyTap or (prior == .settle and g.time > 2)) in = tap(640, 541);
        step(&g, in);
        if (earlyTap and g.phase != .settle) return error.SkippedRoundSummary;
        // Transition into settlement is the only time money changes hands.
        if (g.phase == .settle and prior != .settle) {
            rounds += 1;
            const before = scores;
            for (g.awarded, 0..) |owner, i| {
                if (owner != g.nearest(i)) return error.AwardedToWrongCrest;
                if (owner >= 0) scores[@intCast(owner)] += @intCast(i + 1);
            }
            for (g.gains, 0..) |gain, i| if (scores[i] - before[i] != gain) return error.DisplayedGainMismatch;
        }
        if (prior == .rolling and g.phase == .aim) handovers += 1;
        if (g.phase == .rolling) contacts += g.contactCount;
        for (0..3) |i| {
            if (g.scores[i] != scores[i]) return error.PrematureOrRepeatedCredit;
            if (g.shots[i] > 3) return error.ExtraShot;
        }
        if (!(@abs(d.dot(d.front, d.front) - 1) < 0.001 and @abs(d.dot(d.right, d.right) - 1) < 0.001)) return error.InvalidCameraBasis;
        const delta = d.eye - pos;
        maxStep = @max(maxStep, @sqrt(d.dot(delta, delta)));
        if (g.phase == .finish) break;
    }
    if (g.phase != .finish or rounds != 3 or g.totalShots > 27 or handovers == 0 or contacts == 0) return error.IncompleteMatch;
    _ = printf("whole match PASS shots=%d, starters=0,1,2 handovers=%d contacts=%d cameraMaxStep=%.3f score=%d/%d/%d\n", @as(c_int, @intCast(g.totalShots)), @as(c_int, @intCast(handovers)), @as(c_int, @intCast(contacts)), @as(f64, maxStep), @as(c_int, scores[0]), @as(c_int, scores[1]), @as(c_int, scores[2]));
    step(&g, tap(640, 520));
    if (g.phase != .aim or g.placed != 7 or g.table != 0 or g.totalShots != 0 or g.scores[0] + g.scores[1] + g.scores[2] != 0) return error.ReplayNotReset;
    step(&g, tap(76, 54));
    if (g.phase != .welcome) return error.ReturnToInn;
}

fn testControl() !void {
    var g = r.Game{};
    g.layout();
    g.enter(.arrive);
    rest(&g, 420);
    const seated = d.eye;
    step(&g, tap(1070, 54));
    rest(&g, 70);
    if (!g.controls.top or d.front[1] > -0.99999) return error.NotOverhead;
    const map = face(&g, 0);
    // The bottom edge is closer than a normal full-length pull in this view.
    var toEdge = drag(map, 0, 708 - map.y);
    toEdge.down = 1;
    toEdge.released = 0;
    toEdge.touch = 1;
    step(&g, toEdge);
    if (g.power < 0.999 or !g.drag) return error.ShortEdgePull;
    var interrupted = idle;
    interrupted.cancel = 1;
    step(&g, interrupted);
    if (g.drag or g.power != 0 or g.totalShots != 0) return error.InterruptedPull;
    var toggle = idle;
    toggle.keys = 32;
    step(&g, toggle);
    rest(&g, 75);
    if (d.dot(d.eye - seated, d.eye - seated) > 0.002) return error.SeatChanged;
    const p = face(&g, 0.16);
    var down = press(p);
    down.touch = 1;
    step(&g, down);
    if (!g.drag or @abs(g.strike[0] - 0.16) > 0.005) return error.WrongContact;
    var held = down;
    held.pressed = 0;
    held.x -= 24;
    held.y += 28;
    step(&g, held);
    const weak = g.power;
    const direction = g.aim;
    held.x -= 24;
    held.y += 28;
    for (0..65) |_| step(&g, held);
    if (g.power <= weak or g.aim[0] <= 0 or g.aim[2] >= 0 or d.dot(g.aim, direction) < 0.99999) return error.PullChangedWithCamera;
    if (d.eye[1] >= seated[1] - 0.45) return error.NotLowEnough;
    var cancel = drag(p, 0, 0);
    cancel.pressed = 0;
    cancel.touch = 1;
    step(&g, cancel);
    if (g.drag or g.totalShots != 0 or g.controls.precision) return error.TouchCancel;
    rest(&g, 80);
    step(&g, drag(.{ .x = 240, .y = 185 }, 110, 65));
    if (g.drag or g.totalShots != 0 or g.controls.precision) return error.EmptySpaceShot;
    rest(&g, 80);
    if (d.dot(d.eye - seated, d.eye - seated) < 0.1) return error.DidNotOrbit;
    const center = face(&g, 0);
    step(&g, tap(center.x, center.y));
    if (!g.controls.precision or g.totalShots != 0) return error.MouseSelect;
    step(&g, tap(1146, 54));
    if (!g.help or g.controls.precision) return error.HelpDoesNotCancel;
    step(&g, tap(center.x, center.y));
    if (g.help or g.controls.precision) return error.HelpTapPropagated;
    step(&g, tap(1216, 54));
    if (!g.muted) return error.Mute;
    step(&g, tap(1216, 54));
    if (g.muted) return error.Unmute;
    rest(&g, 80);
    const restored = face(&g, 0);
    step(&g, tap(restored.x, restored.y));
    const before = g.power;
    var fine = idle;
    fine.wheel = 2;
    fine.turn = 1;
    const prevAim = g.aim;
    step(&g, fine);
    if (g.power <= before or d.dot(prevAim, g.aim) > 0.99999) return error.MouseTrim;
    fine.keys = 2;
    step(&g, fine);
    if (g.phase != .rolling or g.totalShots != 1) return error.MouseFire;
    _ = printf("PASS seat, vertical map, edge force, return, touch hit, anchored power, low camera, cancel, orbit, mouse select/trim/fire\n");
}

// The same one-frame touch flick at three different world-space contacts
// must preserve the centre of mass velocity while reversing angular velocity.
fn testSpin() !void {
    var spins: [3]f32 = undefined;
    var speed: f32 = 0;
    for ([_]f32{ 0, -0.21, 0.21 }, 0..) |offset, i| {
        var g = r.Game{};
        g.layout();
        g.enter(.aim);
        g.controls.top = true;
        rest(&g, 100);
        var quick = drag(face(&g, offset), 0, 88);
        quick.touch = 1;
        step(&g, quick);
        if (g.phase != .rolling or g.shots[0] != 1) return error.MissedQuickTouch;
        const id = g.bodies[0].id;
        spins[i] = body_spin(id);
        var pose: d.Pose = undefined;
        body_read(id, &pose);
        if (i == 0) speed = pose.vz;
        if (speed >= 0 or @abs(pose.vz - speed) > 0.002 or @abs(pose.vx) > 0.002) return error.LinearVelocity;
    }
    _ = printf("centre / left / right spin=%.3f %.3f %.3f rad/s, linear z=%.3f\n", @as(f64, spins[0]), @as(f64, spins[1]), @as(f64, spins[2]), @as(f64, speed));
    if (@abs(spins[0]) > 0.01 or spins[1] * spins[2] > -1 or @abs(spins[1] + spins[2]) > 0.02) return error.OffsetTorque;
}

fn testEdges() !void {
    var g = r.Game{};
    g.layout();
    // A strict draw does not assign the coin, and heights must not break the draw.
    g.bodies[0].pose.x = -1;
    g.bodies[1].pose.x = 1;
    g.bodies[3].pose.x = 0;
    g.bodies[0].pose.z = 0;
    g.bodies[1].pose.z = 0;
    g.bodies[3].pose.z = 0;
    g.bodies[0].pose.y = 1.4;
    if (g.nearest(0) != -1) return error.Tie;
    g.bodies[0].pose.x += 1e-6;
    if (g.nearest(0) != 0) return error.NearestPlanarCrest;
    g.bodies[0].alive = false;
    if (g.nearest(0) != 1) return error.OffTableCrest;
    for (3..6) |i| g.bodies[i].alive = false;
    g.advance();
    if (g.phase != .settle or g.winner() != -1 or g.gains[0] + g.gains[1] + g.gains[2] != 0) return error.EmptyTable;
    g.layout();
    for (0..3) |i| g.bodies[i].alive = false;
    g.advance();
    if (g.phase != .settle or g.winner() != -1) return error.NoPlayers;
    g.layout();
    g.enter(.arrive);
    rest(&g, 420);
    step(&g, pullFrom(&g, g.bodies[0].pos() + d.v(0.19, 0, 1), 158));
    if (g.shotVelocity[2] <= 0) return error.ReverseDirection;
    for (0..180) |_| {
        if (g.phase != .rolling) break;
        step(&g, idle);
        if (d.eye[1] <= 0) return error.FellWithCrest;
    }
    if (g.bodies[0].alive or g.player != 1 or g.phase != .aim or g.drop <= 0 or g.lost != 0) return error.KnockedOut;
    _ = printf("PASS restart, strict tie, reverse flick, off-table elimination, empty table\n");
}

fn stress() !void {
    var g = r.Game{};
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
        const target = r.maps[g.table].stacks[index % 2];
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
            return error.NeverSlept;
        }
        maxSteps = @max(n, maxSteps);
        var logs: u64 = 0;
        var other: u64 = 0;
        const crestHits = body_contacts(g.bodies[0].id);
        for (g.bodies[0..g.n]) |b| switch (b.kind) {
            .log => {
                logs |= bit(b);
                if (@abs(b.pose.qx) + @abs(b.pose.qz) > 0.4) knocked = true;
            },
            .shard => if (crestHits & bit(b) != 0) {
                bounced = true;
            },
            else => other |= bit(b),
        };
        for (0..3) |i| {
            const coin = g.bodies[i + 3];
            const mask = body_contacts(coin.id);
            const delta = coin.pos() - before[i];
            // Require movement from a block alone, not a direct hit by a
            // crest, cup or another coin.
            if ((mask & logs) != 0 and (mask & other) == 0 and d.dot(delta, delta) > 0.0025) chain = true;
        }
    }
    _ = printf("90 shots: settled, slowest=%d steps, tilted block=%d indirect coin=%d shard contact=%d\n", @as(c_int, @intCast(maxSteps)), @as(c_int, @intFromBool(knocked)), @as(c_int, @intFromBool(chain)), @as(c_int, @intFromBool(bounced)));
    if (!knocked or !chain or !bounced) return error.ContactCoverage;
}

pub fn run() !void {
    var f: d.Frame = undefined;
    d.out = &f;
    try testMatch();
    try testCups();
    try testControl();
    try testTracking();
    try testReturnToSeat();
    try testObstruction();
    try testSpin();
    try testEdges();
    try stress();
}
