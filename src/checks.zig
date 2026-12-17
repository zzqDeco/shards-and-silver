const ui = @import("ui.zig");
const inn = @import("inn.zig");
const r = @import("rules.zig");
const d = @import("draw.zig");
const camera = @import("camera.zig");
const controls = @import("controls.zig");
const staging = @import("staging.zig");
extern fn printf([*:0]const u8, ...) c_int;
extern fn body_spin(id: c_int) f32;
extern fn body_read(id: c_int, out: *d.Pose) void;
extern fn body_contacts(id: c_int) u64;
extern fn body_added(id: c_int) c_int;
extern fn body_fail_once(id: c_int) void;
extern fn body_launch(id: c_int, x: f32, z: f32, ox: f32, oz: f32) void;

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
fn release(held: d.Input) d.Input {
    var up = held;
    up.pressed = 0;
    up.down = 0;
    up.released = 1;
    return up;
}
fn click(area: ui.Rect) d.Input {
    return tap(area.x, area.y);
}
fn tap(x: f32, y: f32) d.Input {
    return drag(.{ .x = x, .y = y }, 0, 0);
}
fn step(g: *r.Game, in: d.Input) void {
    r.update(g, in);
    camera.update(g, d.scene.out, in.dt);
}
fn rest(g: *r.Game, ticks: usize) void {
    for (0..ticks) |_| step(g, idle);
}
fn seatedGame(players: usize) r.Game {
    var g = r.Game{ .players = players };
    g.layout();
    g.enter(.setting);
    const ticks: usize = @intFromFloat(r.setSeconds / idle.dt);
    rest(&g, ticks + 100);
    return g;
}
fn face(g: *const r.Game, offset: f32) d.Point {
    const b = g.bodies[g.player];
    return d.project(b.pos() + d.v(offset, b.dim[1] / 2, 0));
}
fn pullFrom(g: *const r.Game, target: d.V, pixels: f32) d.Input {
    // Project into the same plane as the pressed crest face.
    const p = face(g, 0);
    const q = d.project(d.v(target[0], g.bodies[g.player].pos()[1] + 0.1, target[2]));
    const pull = d.norm(d.v(p.x - q.x, p.y - q.y, 0)) * d.s(pixels);
    var in = drag(p, pull[0], pull[1]);
    in.touch = 1;
    return in;
}
fn bit(b: r.Body) u64 {
    return @as(u64, 1) << @intCast(b.id);
}

// The hall camera is in world units. At the table it works in the same
// unscaled coordinates as pointer picking and physics.
fn checkView(eye: d.V, forward: d.V) !void {
    const delta = eye - d.scene.eye;
    if (d.dot(delta, delta) > 0.01 or d.dot(forward, d.scene.front) < 0.99) return error.SceneCameraCut;
}

// Check either side of the transition, allowing one frame for float rounding.
fn finishPhase(g: *r.Game, from: r.State, seconds: f32, to: r.State) !void {
    if (g.phase != from) return error.UnexpectedPhase;
    const ticks: usize = @intFromFloat(@round((seconds - g.time) / idle.dt));
    rest(g, ticks - 1);
    if (g.phase != from) return error.EarlyTransition;
    const eye = if (from == .returning) r.stage(g).at(d.scene.eye) else d.scene.eye;
    const forward = if (from == .returning) d.norm(r.stage(g).dir(d.scene.front)) else d.scene.front;
    step(g, idle);
    if (g.phase == from) step(g, idle);
    if (g.phase != to) return error.MissingTransition;
    try checkView(eye, forward);
}

fn returnToInn(g: *r.Game) !void {
    const exit = g.inn.standing();
    const from = d.scene.eye;
    const facing = d.scene.front;
    const phase = g.phase;
    const age = g.time;
    step(g, if (g.phase == .finish) click(ui.leave) else click(ui.back));
    if (g.leftFrom != phase or g.leftAt < age or g.leftAt > age + idle.dt) return error.LostDeparture;
    const jump = from - d.scene.eye;
    if (d.dot(jump, jump) > 1e-6 or d.dot(facing, d.scene.front) < 0.99999) return error.JumpLeavingTable;
    try finishPhase(g, .returning, r.returnSeconds, .welcome);
    if (g.inn.mode != .floor or g.inn.seat != null or g.inn.sit != 0 or
        @reduce(.Or, exit.pos != g.inn.pos) or exit.yaw != g.inn.yaw or exit.pitch != g.inn.pitch) return error.WrongAisle;
    if (g.role != 0 or g.n != 0 or g.totalShots != 0 or g.joining or g.placed != 0) return error.StaleSeat;
}

fn keyboard(keys: u32) d.Input {
    var in = idle;
    in.keys = keys;
    return in;
}

// Approach along the open bar aisle and then walk across the room.
// Go through normal collision and E/tap handling, even in the match tests.
fn approach(g: *r.Game, x: f32, z: f32) !void {
    var alignView = idle;
    alignView.lookX = -g.inn.yaw / 0.0032;
    step(g, alignView);
    inline for (.{ 2, 0 }, .{ z, x }) |axis, goal| {
        for (0..260) |_| {
            const diff = goal - g.inn.pos[axis];
            if (@abs(diff) < 0.06) break;
            const positive: u32 = if (axis == 0) 512 else 256;
            step(g, keyboard(if (diff > 0) positive else positive >> 2));
        } else return error.BlockedAisle;
    }
}

fn sitAt(g: *r.Game, desk: usize, side: usize, touch: bool) !void {
    const seat = inn.desks[desk].chairs()[side];
    // Approach from either cross-aisle, then pass beside the stool.
    const aisle: f32 = if (side == 1) -1.48 else 9.72;
    try approach(g, inn.entrance[0], g.inn.pos[2]);
    if (side < 2) {
        try approach(g, seat.pos[0] + 1.48, aisle);
        try approach(g, seat.pos[0] + 1.48, seat.pos[2]);
    } else {
        const x = seat.pos[0] + @as(f32, if (side == 2) 1.48 else -1.48);
        try approach(g, x, aisle);
        try approach(g, x, seat.pos[2]);
    }
    var use = if (touch) click(ui.interact) else keyboard(16);
    use.touch = @intFromBool(touch);
    step(g, use);
    rest(g, 41);
    if (g.inn.mode != seat.mode or g.inn.seat == null or g.inn.seat.?.yaw != seat.yaw) return error.WrongLobbySeat;
    const gap = d.scene.eye - seat.pos;
    if (@abs(gap[0]) + @abs(gap[2]) > 0.01 or gap[1] >= inn.entrance[1] - seat.pos[1]) return error.NotSitting;
    if (d.dot(d.scene.front, d.norm(inn.desks[desk].stage.p - d.scene.eye)) < 0.93) return error.FacingAway;
}

fn puzzleShot(g: *r.Game, power: f32, degrees: f32) !void {
    const phase = g.phase;
    g.puzzle();
    if (g.failure != null or g.phase != phase or !g.training or g.player != 0 or g.players != 2) return error.BadPuzzleSetup;
    g.enter(.aim);
    const angle = degrees * d.pi / 180;
    const dir = d.v(@sin(angle), 0, -@cos(angle));
    g.strike = -dir * d.s(r.radius);
    g.fire(dir * d.s(r.launchSpeed(power)));
    for (0..800) |_| {
        if (g.phase != .rolling) break;
        if (g.puzzleWon()) return error.EarlyPuzzleResult;
        r.update(g, idle);
    }
    if (g.failure != null or g.phase != .settle or g.totalShots != 0 or g.round != 0) return error.PuzzleDidNotSettle;
    for (g.scores, g.gains) |score, gain| if (score != 0 or gain != 0) return error.PuzzleScoredMatch;
    for (g.awarded, 0..) |owner, i| if (owner != g.nearest(i)) return error.PuzzleAward;
}

fn testPuzzles() !void {
    var g = r.Game{ .lesson = .{ .step = .entrance } };
    g.enter(.welcome);
    if (g.lesson.step != .entrance or g.resetPreserving().lesson.step != .off) return error.LostLesson;
    const levels = [_]@import("lesson.zig").Step{ .silver, .duel, .shards };
    for (levels, [_]usize{ 3, 3, 9 }, [_]f32{ 0.35, 0.60, 0.55 }) |level, count, power| {
        g.lesson.step = level;
        g.puzzle();
        var alive: usize = 0;
        for (g.bodies) |b| {
            if (!b.alive) continue;
            if (body_added(b.id) == 0) return error.MissingPuzzlePiece;
            alive += 1;
            if (b.kind == .coin and g.nearest(b.local) != 1) return error.UncontestedPuzzle;
        }
        if (alive != count or !g.anyCoin() or g.puzzleWon()) return error.BadPuzzleSetup;
        try puzzleShot(&g, 0.10, 0);
        if (g.puzzleWon()) return error.WeakPuzzleWin;
        for ([_]f32{ -5, 0, 5 }) |angle| {
            try puzzleShot(&g, power, angle);
            if (!g.puzzleWon()) return error.UnsolvedPuzzle;
        }
    }
    g.lesson.step = .duel;
    try puzzleShot(&g, 0.95, 0);
    if (g.bodies[1].alive or !g.puzzleWon() or g.awarded[2] != 0) return error.LastCrestLost;
    try puzzleShot(&g, 1, 20);
    if (g.anyCoin() or !g.bodies[0].alive or g.puzzleWon()) return error.EmptyPuzzleWin;
    try puzzleShot(&g, 1, -40);
    if (g.bodies[0].alive or g.puzzleWon()) return error.FallenPuzzleWin;
    // The player can win the three-point coin via either side of the arch.
    g.lesson.step = .shards;
    for ([_]f32{ -32, 30 }, [_]usize{ r.cupIndex(0), r.propIndex(0) }) |angle, index| {
        try puzzleShot(&g, 0.65, angle);
        if (!g.puzzleWon() or g.awarded[0] != 1 or g.awarded[2] != 0) return error.PuzzleCoinValue;
        if (body_contacts(g.bodies[0].id) & bit(g.bodies[index]) == 0) return error.MissedPuzzleProp;
    }
    _ = printf("PASS three one-shot puzzles, keeper knockout, off-table misses, cup and shard routes\n");
}

fn testCreationFailure() !void {
    // Fail once at each native slot. Any attempt to continue populating
    // the board would now succeed and shift the remaining body indices.
    for (0..r.bodyCount + 1) |slot| {
        var g = r.Game{ .players = 2 };
        body_fail_once(@intCast(slot));
        if (slot % 2 == 0) g.layout() else g.beginMatch(2);
        if (g.failure == null or g.n != slot -| 1 or g.placed != 0 or g.phase != .opening) return error.IgnoredBodyFailure;
        for (g.bodies[0..g.n], 0..) |b, i| if (b.id != i + 1) return error.InvalidBody;
        g.fire(d.X);
        g.move(idle.dt);
        if (g.phase != .opening or g.totalShots != 0) return error.PlayedIncompleteBoard;
    }
    var range = @import("warmup.zig").Range{};
    const lobby = r.Game{ .phase = .wait };
    body_fail_once(1);
    range.start(&lobby);
    if (range.board.failure == null or range.board.phase == .setting) return error.PlayedIncompletePractice;
    _ = printf("PASS failed table and every piece slot stop setup before seating, launching or stepping\n");
}

fn testFrameBoundaries() !void {
    var g = r.Game{ .role = 1, .net = .{ .mode = .host } };
    g.beginMatch(r.maxPlayers);
    // At seat 2's 1.99 s landing, reconstructing the previous float by
    // subtracting dt skips at 60 Hz and doubles the cue at 90 Hz.
    const t = r.arriveTime(&g, 2);
    g.time = @bitCast(@as(u32, @bitCast(t)) - 1);
    r.update(&g, idle);
    if (!g.seated(2)) return error.SkippedLanding;
    g.time = t;
    g.placed = 0;
    var tick = idle;
    tick.dt = 1.0 / 90.0;
    r.update(&g, tick);
    if (g.seated(2)) return error.DoubledLanding;
    g.layout();
    g.net.live = true;
    g.fire(d.X * d.s(3));
    const before = g.bodies[g.player].pos();
    r.update(&g, click(ui.help));
    r.update(&g, idle);
    if (!g.help or g.time < 2 * idle.dt or g.bodies[g.player].pos()[0] <= before[0]) return error.HostPausedPhysics;
    r.update(&g, click(ui.back));
    if (g.help or g.phase != .rolling) return error.DismissedThroughHelp;
    _ = printf("PASS one cup landing across float boundaries and host help keeps physics live\n");
}

fn testFloorInput() !void {
    const seat = inn.desks[0].chairs()[0];
    var g = r.Game{ .phase = .welcome, .inn = .{ .pos = seat.pos + d.X * d.s(1.48) } };
    var finger = tap(640, 300);
    finger.touch = 1;
    inn.tick(&g, finger);
    if (g.inn.mode != .floor) return error.StrayTapSatDown;
    finger = click(ui.interact);
    finger.touch = 1;
    inn.tick(&g, finger);
    var zero = idle;
    zero.dt = 0;
    inn.tick(&g, zero);
    if (g.inn.mode != .sitting or g.inn.sit != 0) return error.SatWithoutTime;
    g.inn.mode = .rising;
    g.inn.sit = 1;
    inn.tick(&g, zero);
    if (g.inn.mode != .rising or g.inn.sit != 1) return error.StoodWithoutTime;

    g.inn = .{ .pos = d.v(9.11, inn.entrance[1], 13.6), .yaw = 0, .stride = 1 };
    for (0..60) |_| inn.tick(&g, keyboard(512));
    if (g.inn.gait != 0 or g.inn.stride > 0.001) return error.WalkingThroughWall;
    g.inn = .{ .yaw = 0 };
    var walking = keyboard(64);
    walking.dt = 1.0 / 30.0;
    inn.tick(&g, walking);
    const stride = g.inn.stride;
    g.inn = .{ .yaw = 0 };
    for (0..2) |_| inn.tick(&g, keyboard(64));
    if (@abs(stride - g.inn.stride) > 1e-5) return error.StrideDependsOnFps;
    _ = printf("PASS explicit seat tap, zero-dt sit/stand, blocked steps and 30/60 Hz stride\n");
}

fn testFreeSeats() !void {
    // Walk each route from the entrance through the real collision checks.
    // The east aisle meets both cross aisles and the rear dining area.
    for (inn.freeSeats, 0..) |seat, i| {
        var g = r.Game{ .phase = .welcome };
        const x = seat.pos[0];
        const z = seat.pos[2];
        if (i < 8) {
            try sitAt(&g, i / 4, i % 4, true);
            // Every queue seat must map back to this exact stool, including
            // the change from local practice to a server-assigned seat.
            for (0..r.maxPlayers) |id| {
                g.role = @intCast(id + 1);
                const t = r.stage(&g);
                const gap = (t.at(r.seats[id]) - seat.pos) * d.v(1, 0, 1);
                if (d.dot(gap, gap) > 1e-6 or @reduce(.Or, t.p != inn.desks[i / 4].stage.p)) return error.TableMoved;
                const front = d.norm(t.dir(@import("journey.zig").inward(id)));
                if (d.dot(front, d.v(@sin(seat.yaw), 0, -@cos(seat.yaw))) < 0.99999) return error.SeatRotated;
                for ([_]d.V{ t.x, t.y, t.z }) |axis| {
                    if (@abs(d.dot(axis, axis) - inn.tableScale * inn.tableScale) > 1e-5) return error.ScaleChanged;
                }
            }
            g.role = 0;
        } else {
            if (seat.mode == .gift or x > 9) {
                try approach(&g, 8.7, z);
            } else {
                if (x < 0) try approach(&g, x + 1.52, -1.48);
                try approach(&g, x + 1.52, z);
            }
            var use = click(ui.interact);
            use.touch = 1;
            step(&g, use);
            rest(&g, 41);
        }
        if (g.inn.mode != seat.mode or @abs(d.scene.eye[0] - x) > 0.06 or @abs(d.scene.eye[2] - z) > 0.06) return error.WrongFreeSeat;
        const forward = d.v(@sin(seat.yaw), 0, -@cos(seat.yaw));
        if (d.dot(d.scene.front, forward) < 0.76) return error.SeatFacing;
        const standing = g.inn.pos;
        step(&g, click(if (i < 8) ui.closeTable else ui.stand));
        rest(&g, 41);
        if (g.inn.mode != .floor or !inn.clear(g.inn.pos) or @reduce(.Or, standing != g.inn.pos)) return error.ExitBlocked;
        _ = printf("PASS seat %u walked in, tapped, faced and stood at %.2f %.2f\n", @as(c_uint, @intCast(i + 1)), @as(f64, standing[0]), @as(f64, standing[2]));
    }
}

fn testTwoThumbs() !void {
    for ([_]f32{ -35, 35 }) |dx| for ([_]f32{ -25, 25 }) |dy| {
        var g = r.Game{ .phase = .welcome };
        var in = press(.{ .x = 890, .y = 300 });
        in.touch = 1;
        in.stickHeld = 1;
        in.stickY = 442;
        in.stickStartY = 522;
        step(&g, in);
        in.pressed = 0;
        const yaw = g.inn.yaw;
        const pitch = g.inn.pitch;
        const originPos = g.inn.pos;
        in.x += dx;
        in.y += dy;
        step(&g, in);
        if ((g.inn.yaw - yaw) * dx <= 0 or (g.inn.pitch - pitch) * dy <= 0 or g.inn.pos[2] >= originPos[2]) return error.WalkAndLook;
        const here = g.inn.pos;
        const facing = g.inn.yaw;
        if (dx > 0) {
            step(&g, release(in));
            if (g.inn.pos[2] >= here[2] or g.inn.yaw != facing) return error.WalkLost;
        } else {
            in.stickHeld = 0;
            in.x += dx;
            step(&g, in);
            if (g.inn.yaw >= facing or @reduce(.Or, here != g.inn.pos)) return error.LookLost;
        }
        const last = g.inn.pos;
        in.cancel = 1;
        in.stickHeld = 1;
        in.x += dx;
        step(&g, in);
        if (g.inn.gesture != .idle or @reduce(.Or, last != g.inn.pos)) return error.LostCancel;
    };
    _ = printf("PASS independent walking, FPS yaw and pitch, both releases and cancel\n");
}

fn testFloor() !void {
    // Check the swept leaf throughout the walk, including the moment
    // the lens starts to move to the left of the hinge.
    var arrival = r.Game{ .phase = .opening };
    for (0..600) |i| {
        arrival.time = d.fl(i) / 120;
        const journey = @import("journey.zig");
        const leaf = journey.door(&arrival);
        const delta = journey.enter(&arrival).eye - leaf.p;
        const along = @max(0, @min(3.3, d.dot(delta, leaf.x)));
        const gap = (delta - leaf.x * d.s(along)) * d.v(1, 0, 1);
        if (d.dot(gap, gap) < 0.76 * 0.76) return error.CrossedDoor;
    }
    for (inn.desks, 0..) |table, desk| for (table.chairs(), 0..) |chair, side| {
        if (inn.clear(chair.pos) or inn.clear(table.stage.p)) return error.FurnitureCollision;
        var g = r.Game{ .phase = .welcome };
        for ([_]f32{ 395, 640, 885 }) |x| step(&g, tap(x, 632));
        step(&g, tap(640, 525));
        step(&g, keyboard(16));
        rest(&g, 120);
        if (g.inn.mode != .floor or @reduce(.Or, g.inn.pos != inn.entrance)) return error.GhostButton;
        try sitAt(&g, desk, side, side >= 2);
        var look = idle;
        look.lookX = 125;
        look.lookY = -100;
        const standing = g.inn.pos;
        const before = d.scene.front;
        step(&g, look);
        if (d.dot(before, d.scene.front) < 0.9999) return error.LookInMenu;
        if (desk == 0) {
            step(&g, click(ui.join));
            step(&g, click(ui.closeTable));
            if (g.inn.mode != .online) return error.RankBack;
        }
        step(&g, if (side == 0) click(ui.closeTable) else keyboard(1));
        rest(&g, 41);
        if (g.inn.mode != .floor or g.inn.seat != null or @reduce(.Or, standing != g.inn.pos)) return error.StuckAtTable;
        const pitch = g.inn.pitch;
        step(&g, look);
        if (@abs(g.inn.yaw - 0.4) > 0.001 or @abs(g.inn.pitch - (pitch - 0.32)) > 0.001) return error.RelativeLook;
        var pause = if (side >= 2) click(ui.pause) else keyboard(1);
        pause.touch = @intFromBool(side >= 2);
        step(&g, pause);
        step(&g, look);
        if (g.inn.mode != .menu or @abs(g.inn.yaw - 0.4) > 0.001) return error.FloorMenu;
        step(&g, click(ui.resumeWalk));
        if (g.inn.mode != .floor) return error.Resume;
    };
    _ = printf("PASS entrance clearance, eight walkable lobby stools, facing, E, close/back, pause, relative look and retired controls\n");
}

fn testMenu() !void {
    var g = r.Game{};
    step(&g, click(ui.host));
    const outside = d.scene.eye;
    try finishPhase(&g, .opening, r.openSeconds, .welcome);
    if (g.locale() != .en) return error.DefaultLanguage;
    step(&g, click(ui.language));
    if (g.phase != .welcome or g.locale() != .zh) return error.LanguageControl;
    const doorway = d.scene.eye;
    if (outside[2] - doorway[2] < 6) return error.MissingEntranceWalk;
    step(&g, click(ui.help));
    if (!g.help) return error.MissingHelp;
    step(&g, click(ui.host));
    if (g.help or g.phase != .welcome) return error.StartThroughHelp;
    var held = idle;
    held.keys = 64;
    for (0..20) |_| step(&g, held);
    if (g.inn.pos[2] > doorway[2] - 1) return error.NoMovement;
    const yaw = g.inn.yaw;
    var finger = press(.{ .x = 890, .y = 317 });
    finger.touch = 1;
    finger.x = 731;
    step(&g, finger);
    step(&g, release(finger));
    if (@abs(g.inn.yaw - yaw) < 0.55) return error.NoLook;
    try approach(&g, inn.entrance[0], g.inn.pos[2]);
    try approach(&g, 8.5, 9.15);
    step(&g, keyboard(16));
    rest(&g, 41);
    if (g.inn.mode != .gift or !g.inn.profile.loading()) return error.NoDaily;
    step(&g, click(ui.stand));
    rest(&g, 45);
    if (g.inn.mode != .floor) return error.NoStand;
    try sitAt(&g, 1, 0, false);
    if (g.inn.mode != .lan) return error.NoLocalTable;
    step(&g, click(ui.join));
    if (g.phase != .choose or !g.joining) return error.JoinRoute;
    var back = idle;
    back.keys = 1;
    step(&g, back);
    if (g.phase != .welcome or g.joining) return error.CancelJoin;
    step(&g, click(ui.layout));
    if (g.phase != .welcome or g.nextTable != 1) return error.LayoutButton;
    step(&g, click(ui.host));
    if (g.phase != .choose or g.joining) return error.NoHost;
    g.role = 1;
    g.reset(g.nextTable);
    rest(&g, 146);
    try returnToInn(&g);
    if (g.locale() != .zh) return error.LanguageReset;
    step(&g, click(ui.language));
    if (g.locale() != .en or g.phase != .welcome) return error.LanguageControl;
    g.role = 1;
    g.reset(0);
    rest(&g, 8);
    try returnToInn(&g);
    _ = printf("PASS walk, look, sit, check-in, stand, LAN join, layout, return to the same aisle\n");
}

fn landing(g: *r.Game, i: usize, seconds: f32) !void {
    const cup = &g.bodies[r.cupIndex(i)];
    const host = g.role == 1;
    const mask = g.placed;
    if (g.seated(i) or (host and body_added(cup.id) != 0)) return error.CupNotCarried;
    for (0..400) |_| {
        if (g.placed != mask) break;
        step(g, idle);
    }
    const expected = mask | (@as(u32, 1) << @intCast(i));
    if (g.placed != expected or @abs(g.time - seconds) > 0.02) return error.CupSequence;
    const at = r.cupAnchor(g.table, i);
    var pose = cup.pose;
    if (host) {
        if (body_added(cup.id) == 0) return error.CupNotAdded;
        body_read(cup.id, &pose);
    }
    const offset = pose.pos() - at.p;
    if (d.dot(offset, offset) > 1e-6 or d.dot(d.rigid(pose).x, at.x) < 0.99999) return error.CupLanding;
}

fn start(g: *r.Game, role: u8, table: usize, players: usize) !void {
    if (g.phase == .opening) try finishPhase(g, .opening, r.openSeconds, .welcome);
    if (g.inn.nearby()) |near| {
        // After a match the same stool is still within reach.
        if (@reduce(.Or, near.pos != inn.desks[1].chairs()[0].pos)) return error.WrongReturnSeat;
        step(g, keyboard(16));
        rest(g, 41);
        if (g.inn.mode != .lan) return error.Reseat;
    } else try sitAt(g, 1, 0, false);
    step(g, click(if (role == 1) ui.host else ui.join));
    rest(g, 60);
    if (g.phase != .choose or g.joining != (role != 1)) return error.RoomNotRequested;
    if (role == 1 and g.nextTable != table) return error.WrongTable;
    // Seat assignment and the ready signal normally come from the room.
    g.role = role;
    g.reset(table);
    const eye = r.boardPoint(g, d.scene.eye);
    const ahead = r.boardPoint(g, d.scene.eye + d.scene.front);
    camera.update(g, d.scene.out, idle.dt);
    try checkView(eye, d.norm(ahead - eye));
    const seat = g.localPlayer();
    try landing(g, seat, r.placeTime);
    try finishPhase(g, .walk, r.walkSeconds, .wait);
    rest(g, 30 * 60);
    if (g.phase != .wait or g.totalShots != 0 or g.placed != @as(u32, 1) << @intCast(seat)) return error.StartedWithoutPeer;
    g.beginMatch(players);
    for (0..players) |i| {
        if (i == seat) continue;
        try landing(g, i, r.arriveTime(g, i));
    }
    try finishPhase(g, .arrive, r.arriveSeconds, .setting);
    try setup(g, role, table, players);
}

fn testCups() !void {
    const spacing = r.cupAnchor(0, 0).p - r.cupAnchor(1, 0).p;
    if (d.dot(spacing, spacing) < 0.01) return error.IdenticalCupPlacements;
    var g = r.Game{};
    for (0..2) |table| {
        try start(&g, 1, table, 3);
        rest(&g, 120);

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
        rest(&g, 30 * 60);
        if (g.player != 1 or g.totalShots != 1 or g.phase != .aim) return error.GuestFiredWithoutInput;
        _ = printf("PASS cup layout=%zu id=%d landed=(%.2f,%.2f) first strike moved=%.3f\n", table, cup.id, @as(f64, at[0]), @as(f64, at[2]), @as(f64, @sqrt(d.dot(delta, delta))));
        try returnToInn(&g);
    }
}

fn testTracking() !void {
    var g = seatedGame(3);
    const target = r.maps[g.table].timbers[1].p;
    var pull = pullFrom(&g, target, 158);
    pull.released = 0;
    pull.down = 1;
    step(&g, pull);
    pull.pressed = 0;
    for (0..75) |_| step(&g, pull);
    const low = d.scene.eye;
    const point = face(&g, 0);
    step(&g, release(pull));
    const released = face(&g, 0);
    if (g.phase != .rolling or @abs(point.x - released.x) + @abs(point.y - released.y) > 0.01) return error.JumpAtRelease;
    var high: f32 = low[1];
    var widest = d.scene.focal;
    var last = d.scene.eye;
    var lastZoom = d.scene.focal;
    var hits: usize = 0;
    for (0..600) |_| {
        if (g.phase != .rolling) break;
        if (!d.visible(g.bodies[0].pos())) return error.LostCrest;
        high = @max(high, d.scene.eye[1]);
        widest = @min(widest, d.scene.focal);
        hits += g.contactCount;
        last = d.scene.eye;
        lastZoom = d.scene.focal;
        step(&g, idle);
    }
    if (hits == 0 or high <= last[1] or high <= low[1] or widest >= lastZoom) return error.NoSpeedTracking;
    if (g.phase != .aim or g.player != 1) return error.MissingHandOff;
    rest(&g, 45);
    const transit = d.scene.eye[1];
    rest(&g, 65);
    if (transit <= high or transit <= d.scene.eye[1] or !d.visible(g.bodies[1].pos())) return error.MissingCameraTransfer;
    _ = printf("PASS tracking y=%.2f (aim) %.2f (fast) %.2f (slow) %.2f (transfer) %.2f (opponent), hits=%d\n", @as(f64, low[1]), @as(f64, high), @as(f64, last[1]), @as(f64, transit), @as(f64, d.scene.eye[1]), @as(c_int, @intCast(hits)));
}

fn testReturnToSeat() !void {
    const edgeX = r.halfW - r.radius;
    const edgeZ = r.halfL - r.radius;
    var farthest: f32 = 0;
    var smallest: f32 = 1280;
    for (0..2) |table| for ([_]u8{ 1, 2, 3, 4 }) |role| {
        var g = r.Game{ .role = role, .table = table };
        g.layout();
        g.player = g.localPlayer();
        g.enter(.setting);
        camera.update(&g, d.scene.out, idle.dt);
        g.enter(.aim);
        const pawn = &g.bodies[g.player];
        for (0..100) |_| camera.update(&g, d.scene.out, idle.dt);
        const seat = d.scene.eye;
        for ([_]f32{ -edgeX, 0, edgeX }) |x| for ([_]f32{ -edgeZ, 0, edgeZ }) |z| {
            // Only move the displayed pose. We test the sight line and
            // screen pick after a slide, without advancing the physics.
            pawn.pose.x = x;
            pawn.pose.z = z;
            for (0..100) |_| camera.update(&g, d.scene.out, idle.dt);
            const delta = d.scene.eye - seat;
            farthest = @max(farthest, @sqrt(d.dot(delta, delta)));
            const center = pawn.pos() + d.v(0, 0.10, 0);
            const p = d.project(center);
            if (p.x < 70 or p.x > 1210 or p.y < 100 or p.y > 650) return error.CrestNotInReach;
            const diameter = 2 * (d.project(center + d.scene.right * d.s(r.radius)).x - p.x);
            smallest = @min(smallest, diameter);
            _ = controls.update(&g, press(p));
            if (!g.drag or @abs(d.dot(g.strike, g.strike) - r.radius * r.radius) > 0.00001) return error.CrestMissAfterMove;
            const pad = controls.cancelZone(&g);
            if (@abs(pad.x - p.x) <= controls.cancelWidth / 2 + 170) return error.CancelPadInNormalPull;
            var slide = press(pad);
            slide.pressed = 0;
            if (controls.update(&g, slide) or !g.controls.cancelled) return error.EdgePadMiss;
            if (controls.update(&g, release(slide)) or g.drag or g.controls.cancelled) return error.EdgePadFire;
        };
    };
    _ = printf("Seat after 54 moves: eye shift max=%.3f, crest diameter min=%.1f px\n", @as(f64, farthest), @as(f64, smallest));
    if (farthest > 1.6 or smallest < 60) return error.CameraLeftSeat;
}

fn testObstruction() !void {
    var g = seatedGame(3);
    // Simulate the near mug after a slide into the camera's line of sight.
    // Only the displayed pose changes; the crest and its release stay live.
    const mug = r.cupIndex(0);
    g.bodies[mug].pose.x = g.bodies[0].pose.x + 1.25;
    g.bodies[mug].pose.z = g.bodies[0].pose.z;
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
    if (!camera.obstructs(&g, mug)) return error.CupLostOcclusion;
    step(&g, release(pull));
    const drift = g.shotVelocity - direction * d.s(r.launchSpeed(power));
    if (d.dot(drift, drift) > 1e-6) return error.DriftDuringViewChange;
    _ = printf("PASS low-view occlusion and stable aim through a legacy view key\n");
}

fn testGuests() !void {
    var g = r.Game{};
    for ([_]u8{ 2, 2, 3, 2, 3, 4 }, [_]usize{ 2, 3, 3, 4, 4, 4 }) |role, players| {
        try start(&g, role, 1, players);
        rest(&g, 30 * 60);
        if (g.phase != .aim or g.player != 0 or g.totalShots != 0) return error.AutonomousShot;
        // Neither the active host's crest nor the guest's own is playable.
        for ([_]usize{ 0, g.localPlayer() }) |i| {
            const p = d.project(g.bodies[i].pos() + d.v(0, 0.1, 0));
            step(&g, drag(p, 10, 82));
            if (g.drag or g.controls.precision or g.phase != .aim or g.totalShots != 0) return error.FiredOutOfTurn;
        }
        // A new layout is signalled by the host. The guest only has static
        // poses during setup and must not access any Jolt body handles.
        g.enter(.finish);
        rest(&g, 65);
        const eye = d.scene.eye;
        const forward = d.scene.front;
        g.restart();
        camera.update(&g, d.scene.out, idle.dt);
        try checkView(eye, forward);
        try setup(&g, role, 0, players);
        try returnToInn(&g);
    }
    _ = printf("PASS guest roles 2/3/4, walk and return, 30s idle in waiting room and on another seat's turn, out-of-turn input ignored\n");
}

fn checkSeats(g: *const r.Game, players: usize) !void {
    if (g.players != players or g.player >= players) return error.GhostTurn;
    for (players..r.maxPlayers) |i| {
        if (g.seated(i) or g.bodies[i].alive or g.bodies[r.cupIndex(i)].alive or
            g.shots[i] != 0 or g.scores[i] != 0 or g.gains[i] != 0) return error.GhostSeat;
    }
}

fn setup(g: *r.Game, role: u8, table: usize, players: usize) !void {
    try checkSeats(g, players);
    if (g.phase != .setting or g.table != table or g.role != role) return error.WrongSetup;
    if (g.round != 0 or g.player != 0 or g.totalShots != 0) return error.MatchNotReset;
    for (0..players) |i| {
        if (!g.seated(i) or !g.bodies[i].alive or !g.bodies[r.cupIndex(i)].alive) return error.MissingSeat;
        if (g.scores[i] != 0 or g.shots[i] != 0 or g.gains[i] != 0) return error.StaleMatch;
    }
    for (g.awarded, g.coins(), r.maps[table].coins[0]) |owner, coin, at| {
        const offset = (coin.pos() - at) * d.v(1, 0, 1);
        if (owner != -1 or !coin.alive or d.dot(offset, offset) > 0.0004) return error.StaleCoinLayout;
    }

    // A pointer release and the confirm shortcut cannot interrupt setup.
    step(g, pullFrom(g, d.zero, 95));
    var confirm = idle;
    confirm.keys = 2;
    step(g, confirm);
    if (g.phase != .setting or g.totalShots != 0) return error.InterruptedSetup;
    rest(g, 18);
    for (g.bodies, 0..) |body, i| {
        if (!body.alive or body.kind == .cup) continue;
        const placedTime = staging.land(g, i);
        if (staging.pose(g, i, 0) != null or placedTime >= r.setSeconds) return error.IncorrectTiming;
        const forming = staging.pose(g, i, placedTime - 0.16) orelse return error.NoTransition;
        if (d.dot(forming.y, forming.y) >= 1 and forming.p[1] <= body.pos()[1]) return error.NoServerMotion;
    }
    // A touch that starts just before control passes to the player must
    // not be inherited by the first turn.
    const remaining: usize = @intFromFloat(@round((r.setSeconds - g.time) / idle.dt));
    rest(g, remaining - 2);
    var held = press(face(g, 0));
    held.touch = 1;
    step(g, held);
    for (g.bodies, 0..) |body, i| {
        if (!body.alive) continue;
        const visual = staging.pose(g, i, g.time) orelse return error.UnfinishedSetup;
        const actual = d.rigid(body.pose);
        const delta = visual.p - actual.p;
        if (d.dot(delta, delta) > 1e-6 or d.dot(visual.x, actual.x) < 0.99999 or d.dot(visual.y, actual.y) < 0.99999) return error.UnfinishedSetup;
    }
    try finishPhase(g, .setting, r.setSeconds, .aim);
    held.y += 80;
    step(g, release(held));
    if (g.phase != .aim or g.totalShots != 0 or g.drag or g.controls.precision or g.power != 0) return error.FiredDuringSetup;
}

// Route each seat's scripted pointer through the game, including the hit
// test and the release frame. No player acts without these input samples.
fn play(g: *r.Game) !void {
    const table = g.table;
    const players = g.players;
    var scores = [_]u8{ 0, 0, 0, 0 };
    var maxStep: f32 = 0;
    var contacts: usize = 0;
    var handovers: usize = 0;
    var launches: usize = 0;
    for (0..3) |round| {
        var shots = [_]u8{ 0, 0, 0, 0 };
        for (0..3 * players) |turn| {
            const player = (round + turn) % players;
            if (g.phase != .aim or g.round != round or g.player != player or g.localPlayer() != player) return error.TurnOrder;
            try checkSeats(g, players);
            rest(g, 135);
            if (g.phase != .aim or g.totalShots != launches) return error.AutonomousShot;

            // Small inward flicks leave every seat in play. The final shot
            // aims at the player's tankard for a contact during settlement.
            const final = turn + 1 == 3 * players;
            const target = if (final) g.bodies[r.cupIndex(player)].pos() else d.zero;
            var pull = pullFrom(g, target, if (final) 105 else 26);
            pull.touch = @intFromBool(player != 0);
            var down = press(.{ .x = pull.pressX, .y = pull.pressY });
            down.touch = pull.touch;
            step(g, down);
            if (!g.drag or g.totalShots != launches) return error.SeatCannotGrab;
            pull.pressed = 0;
            pull.down = 1;
            pull.released = 0;
            for (0..36) |_| step(g, pull);
            if (!g.drag or g.power <= 0 or g.totalShots != launches) return error.SeatCannotPull;
            step(g, release(pull));
            shots[player] += 1;
            launches += 1;
            if (g.phase != .rolling or g.totalShots != launches) return error.LaunchCountMismatch;
            for (g.shots, shots) |actual, expected| if (actual != expected or actual > 3) return error.PlayerCountMismatch;

            // Resolve movement as host, then switch to the receiving seat.
            g.role = 1;
            for (0..720) |_| {
                const eye = d.scene.eye;
                r.update(g, idle);
                if (g.phase == .aim) g.role = @intCast((player + 1) % players + 1);
                camera.update(g, d.scene.out, idle.dt);
                contacts += g.contactCount;
                try checkSeats(g, players);
                if (!(@abs(d.dot(d.scene.front, d.scene.front) - 1) < 0.001 and @abs(d.dot(d.scene.right, d.scene.right) - 1) < 0.001)) return error.InvalidCameraBasis;
                const delta = d.scene.eye - eye;
                maxStep = @max(maxStep, @sqrt(d.dot(delta, delta)));
                if (g.phase == .settle) break;
                for (g.scores, scores) |actual, expected| if (actual != expected) return error.PrematureCredit;
                if (g.phase == .aim) break;
            }
            if (g.phase != (if (final) r.State.settle else r.State.aim)) return error.MissingHandOff;
            if (!final) handovers += 1;
        }
        const before = scores;
        for (g.awarded, r.coinValues, 0..) |owner, value, i| {
            if (owner != g.nearest(i)) return error.AwardedToWrongCrest;
            if (owner >= 0) scores[@intCast(owner)] += value;
        }
        step(g, click(ui.next));
        if (g.phase != .settle) return error.SkippedRoundSummary;
        rest(g, 120);
        for (g.gains, 0..) |gain, i| {
            if (g.scores[i] != scores[i]) return error.RepeatedCredit;
            if (scores[i] - before[i] != gain) return error.DisplayedGainMismatch;
        }
        step(g, click(ui.next));
        if (round < 2) g.role = @intCast((round + 1) % players + 1);
    }
    if (g.phase != .finish or g.totalShots != 9 * players or handovers != 9 * players - 3 or contacts == 0) return error.IncompleteMatch;
    _ = printf("PASS layout %zu: %zu seats, shots=%zu handovers=%zu contacts=%zu cameraMaxStep=%.3f score=%d/%d/%d/%d\n", table, players, g.totalShots, handovers, contacts, @as(f64, maxStep), @as(c_int, scores[0]), @as(c_int, scores[1]), @as(c_int, scores[2]), @as(c_int, scores[3]));
}

fn testMatch(players: usize) !void {
    var g = r.Game{};
    try start(&g, 1, 0, players);
    for ([_]usize{ 1, 0 }) |next| {
        try play(&g);
        const seated = g.placed;
        const eye = d.scene.eye;
        const forward = d.scene.front;
        const right = d.scene.right;
        step(&g, click(ui.rematch));
        try checkView(eye, forward);
        if (d.dot(right, d.scene.right) < 0.9999) return error.SpinOnRematch;
        if (g.placed != seated) return error.ReplayLostSeats;
        try setup(&g, 1, next, players);
    }
    try returnToInn(&g);
    _ = printf("PASS %zu seats held across rematches, layouts 0/1/0, no shot during setup\n", players);
}

fn expectCancelled(g: *const r.Game) !void {
    if (g.phase != .aim or g.player != 0 or g.totalShots != 0 or g.shots[0] != 0) return error.CancelSpentTurn;
    if (g.drag or g.controls.precision or g.controls.cancelled or g.controls.orbit) return error.CancelStillActive;
    if (g.power != 0 or d.dot(g.strike, g.strike) != 0 or d.dot(g.aim, g.aim) != 0) return error.CancelKeptShot;
}

fn testGuestClock() !void {
    var g = seatedGame(3);
    g.role = 2;
    g.player = 1;
    g.drag = true;
    var separate = g;
    for ([_]f32{ 0, 237.2, 2.5, 99.8, 0 }, 1..) |clock, frame| {
        g.clock = clock;
        camera.update(&g, d.scene.out, 0.012);
        const expected = d.fl(frame) * 0.05;
        if (@abs(g.camera.gesture.reach - expected) > 1e-5) return error.ClockDiscontinuity;
    }
    if (separate.camera.gesture.reach != 0) return error.SharedGesture;
    g.controls.cancelled = true;
    g.clock = 600;
    camera.update(&g, d.scene.out, 0.012);
    if (@abs(g.camera.gesture.reach - 0.20) > 1e-5) return error.CancelClockJump;
    separate.enter(.rolling);
    g.enter(.rolling);
    g.enter(.aim);
    if (g.camera.gesture.reach != 0 or separate.camera.exchange != 0) return error.StaleGesture;
    _ = printf("PASS two game contexts, host clock jumps, guest cancel and phase reset at fixed 12 ms\n");
}

fn testControl() !void {
    var g = seatedGame(3);
    const seated = d.scene.eye;
    step(&g, tap(1070, 54));
    rest(&g, 70);
    if (d.scene.front[1] < -0.98) return error.UnexpectedOverhead;
    const map = face(&g, 0);
    // A pull all the way to the near edge must always reach full power.
    var toEdge = drag(map, 0, 708 - map.y);
    toEdge.down = 1;
    toEdge.released = 0;
    toEdge.touch = 1;
    step(&g, toEdge);
    if (g.power < 0.999 or !g.drag) return error.ShortEdgePull;
    var interrupted = release(toEdge);
    interrupted.cancel = 1;
    step(&g, interrupted);
    try expectCancelled(&g);
    step(&g, release(toEdge));
    try expectCancelled(&g);
    var toggle = idle;
    toggle.keys = 32;
    step(&g, toggle);
    rest(&g, 75);
    if (d.dot(d.scene.eye - seated, d.scene.eye - seated) > 0.002) return error.SeatChanged;
    const p = face(&g, 0.16);
    var down = press(p);
    down.touch = 1;
    step(&g, down);
    if (!g.drag or @abs(g.controls.contact[0] - 0.16) > 0.005) return error.WrongContact;
    var held = down;
    held.pressed = 0;
    for (0..15) |_| step(&g, held);
    if (d.dot(d.scene.eye - seated, d.scene.eye - seated) > 0.002) return error.MovedBeforePull;
    held.x -= 24;
    held.y += 28;
    step(&g, held);
    const weak = g.power;
    const direction = g.aim;
    held.x -= 24;
    held.y += 28;
    var drift: f32 = 0;
    const contact = g.bodies[0].pos() + g.controls.contact;
    for (0..65) |_| {
        step(&g, held);
        const point = d.project(contact);
        const dx = point.x - p.x;
        const dy = point.y - p.y;
        drift = @max(drift, @sqrt(dx * dx + dy * dy));
    }
    _ = printf("Selected contact: worst drift during lean %.3f px\n", @as(f64, drift));
    if (drift > 1) return error.ContactDrift;
    if (g.power <= weak or g.aim[0] <= 0 or g.aim[2] >= 0 or d.dot(g.aim, direction) < 0.99999) return error.PullChangedWithCamera;
    if (d.scene.eye[1] >= seated[1] - 0.45) return error.NotLowEnough;
    // Return to the original touch with a little jitter after leaning in.
    held.x = p.x + 3;
    held.y = p.y - 2;
    step(&g, release(held));
    try expectCancelled(&g);
    // Reacquire on the very next frame before the camera has settled.
    var reacquire = press(face(&g, -0.16));
    reacquire.touch = 1;
    step(&g, reacquire);
    if (!g.drag or @abs(g.controls.contact[0] + 0.16) > 0.005) return error.CannotReaim;
    reacquire.pressed = 0;
    reacquire.y += 80;
    step(&g, reacquire);
    const aimed = g.aim;
    const pad = controls.cancelZone(&g);
    var over = reacquire;
    over.x = pad.x;
    over.y = pad.y;
    step(&g, over);
    if (!g.controls.cancelled or !g.drag or g.power != 0 or d.dot(aimed, g.aim) < 0.99999) return error.CancelPadNotLatched;
    step(&g, reacquire);
    if (!g.controls.cancelled or g.power != 0) return error.CancelRearmed;
    step(&g, release(reacquire));
    try expectCancelled(&g);
    rest(&g, 80);
    if (d.dot(d.scene.eye - seated, d.scene.eye - seated) > 0.002) return error.CancelLostSeat;
    _ = printf("PASS edge power, simultaneous cancel + release, jitter return, low-view reacquisition, latched cancel\n");
}

fn testMouse() !void {
    var g = seatedGame(3);
    const seated = d.scene.eye;
    step(&g, drag(.{ .x = 240, .y = 185 }, 110, 65));
    if (g.drag or g.totalShots != 0 or g.controls.precision) return error.EmptySpaceShot;
    rest(&g, 80);
    if (d.dot(d.scene.eye - seated, d.scene.eye - seated) < 0.1) return error.DidNotOrbit;
    const center = face(&g, 0);
    step(&g, drag(center, 3, 2));
    if (!g.controls.precision or g.totalShots != 0) return error.MouseSelect;
    const directionBefore = g.aim;
    const blank = d.Point{ .x = 280, .y = 211 };
    step(&g, drag(blank, 65, 0));
    if (!g.controls.precision or d.dot(g.aim, directionBefore) > 0.99) return error.MousePrecisionDrag;
    step(&g, drag(blank, -1, 2));
    try expectCancelled(&g);
    const again = face(&g, 0);
    step(&g, tap(again.x, again.y));
    if (!g.controls.precision) return error.MouseReaim;
    const button = controls.cancelZone(&g);
    step(&g, tap(button.x, button.y));
    try expectCancelled(&g);
    const afterPad = face(&g, 0);
    step(&g, tap(afterPad.x, afterPad.y));
    if (!g.controls.precision) return error.MouseReaim;
    step(&g, click(ui.help));
    if (!g.help or g.controls.precision) return error.HelpDoesNotCancel;
    step(&g, tap(center.x, center.y));
    if (g.help or g.controls.precision) return error.HelpTapPropagated;
    step(&g, click(ui.mute));
    if (!g.muted) return error.Mute;
    step(&g, click(ui.mute));
    if (g.muted) return error.Unmute;
    rest(&g, 80);
    const restored = face(&g, 0);
    step(&g, tap(restored.x, restored.y));
    var escape = idle;
    escape.keys = 1 | 2;
    step(&g, escape);
    try expectCancelled(&g);
    const final = face(&g, 0);
    step(&g, tap(final.x, final.y));
    const before = g.power;
    var fine = idle;
    fine.wheel = 2;
    fine.turn = 1;
    const prevAim = g.aim;
    step(&g, fine);
    if (g.power <= before or d.dot(prevAim, g.aim) > 0.99999) return error.MouseTrim;
    fine = idle;
    fine.wheel = 0.35;
    fine.keys = 2;
    const shown = @round(g.power * 100 + 0.35) / 100;
    step(&g, fine);
    if (@abs(@sqrt(d.dot(g.shotVelocity, g.shotVelocity)) - r.launchSpeed(shown)) > 0.001) return error.PowerReadout;
    if (g.phase != .rolling or g.totalShots != 1) return error.MouseFire;
    _ = printf("PASS mouse orbit, precision click/drag, cancel by pad or blank click, help, mute, trim, fire\n");
}

fn testQuickGestures() !void {
    var g = seatedGame(3);
    var held = press(face(&g, 0));
    step(&g, held);
    held.pressed = 0;
    for (0..24) |_| step(&g, held);
    step(&g, release(held));
    try expectCancelled(&g);
    if (!controls.crossesPad(570, 265, 542, 45, 542) or controls.crossesPad(570, 268, 575, 237, 610)) return error.CancelSwipe;
    // Motion can cross the cancel pad or return to the starting point
    // between two rendered frames. Check the input accumulated for that frame.
    var returned = drag(face(&g, 0), 3, 0);
    const excursion = [_]d.Point{ .{ .x = returned.pressX, .y = returned.pressY }, .{ .x = returned.pressX, .y = returned.pressY + 80 }, .{ .x = returned.x, .y = returned.y } };
    returned.samples = &excursion;
    returned.sampleCount = excursion.len;
    step(&g, returned);
    try expectCancelled(&g);
    step(&g, drag(face(&g, 0), 12, 0));
    try expectCancelled(&g);
    const p = face(&g, 0);
    // A normalised touch may land just beyond the exact pixel centre.
    var soft = drag(p, 0, controls.returnRadius + 0.00006);
    soft.touch = 1;
    step(&g, soft);
    try expectCancelled(&g);

    // Cancel the final turn's first attempt. Existing counts must survive.
    g.totalShots = 6;
    g.shots = .{ 2, 2, 2, 0 };
    var crossed = drag(face(&g, 0), 0, 87);
    crossed.touch = 1;
    const swipe = [_]d.Point{ .{ .x = crossed.pressX, .y = crossed.pressY }, .{ .x = 265, .y = 542 }, .{ .x = 45, .y = 542 }, .{ .x = crossed.x, .y = crossed.y } };
    crossed.samples = &swipe;
    crossed.sampleCount = swipe.len;
    step(&g, crossed);
    if (g.phase != .aim or g.totalShots != 6 or g.shots[0] != 2) return error.CancelChangedCounts;
    var shot = drag(face(&g, 0), 0, controls.returnRadius + 2);
    shot.touch = 1;
    step(&g, shot);
    if (g.phase != .rolling or g.shotVelocity[2] >= 0) return error.ShortShotMissed;
    step(&g, release(shot));
    if (g.totalShots != 7 or g.shots[0] != 3 or g.shots[1] != 2 or g.shots[2] != 2) return error.DuplicateRelease;
    _ = printf("PASS coalesced cancel, mouse dead zone, touch threshold, third shot counted once on reaim\n");
}

// The same one-frame touch flick at three different world-space contacts
// must preserve the centre of mass velocity while reversing angular velocity.
fn testRimAim() !void {
    if (@abs(r.launchSpeed(0.75) - 8.95) > 0.0001 or @abs(r.launchSpeed(1) - 12.15) > 0.0001) return error.StrengthCurve;
    for (0..2) |touch| {
        var g = seatedGame(3);
        const p = face(&g, 0);
        var select = tap(p.x, p.y);
        select.touch = @intCast(touch);
        step(&g, select);
        if (!g.controls.precision or g.totalShots != 0) return error.TapDidNotSelect;
        const direction = g.aim;
        step(&g, tap(ui.rim.x + ui.dialRadius, ui.rim.y));
        const picked = g.strike;
        if (@abs(d.dot(picked, picked) - r.radius * r.radius) > 1e-6 or d.dot(picked, controls.dialRight()) < r.radius - 0.001) return error.RimDirection;
        step(&g, click(ui.rim));
        const bar = d.Point{ .x = ui.powerBar.x, .y = ui.powerBar.y };
        step(&g, drag(bar, -240, 0));
        step(&g, click(ui.less));
        if (g.power != 0.04) return error.MinStrength;
        step(&g, drag(bar, 240, 0));
        step(&g, click(ui.more));
        if (g.power != 1) return error.MaxStrength;
        step(&g, click(ui.powerBar));
        step(&g, click(ui.less));
        if (g.power != 0.51) return error.FineStep;
        step(&g, click(ui.more));
        step(&g, click(ui.more));
        if (g.power != 0.53 or d.dot(g.aim, direction) < 0.99999 or d.dot(picked - g.strike, picked - g.strike) > 1e-6) return error.StrengthMovedMark;
        const button = d.Point{ .x = ui.flick.x, .y = ui.flick.y };
        step(&g, drag(button, 0, 98));
        if (!g.controls.precision or g.totalShots != 0) return error.FiredOffButton;
        var fire = press(button);
        fire.touch = @intCast(touch);
        step(&g, fire);
        if (g.totalShots != 0) return error.FiredOnPress;
        step(&g, release(fire));
        if (g.phase != .rolling or g.totalShots != 1 or @abs(d.dot(g.shotVelocity, direction) - r.launchSpeed(0.53)) > 0.001) return error.PrecisionVelocity;
        step(&g, release(fire));
        if (g.totalShots != 1) return error.DuplicateShot;
    }
    _ = printf("PASS mouse + touch, rim lock, 4..100 percent, 1 percent steps, release inside to fire once at 53 percent\n");
}

fn testSpin() !void {
    var spins: [3]f32 = undefined;
    var speed: f32 = 0;
    for ([_]f32{ 0, -0.21, 0.21 }, 0..) |offset, i| {
        var g = r.Game{};
        g.layout();
        g.enter(.setting);
        camera.update(&g, d.scene.out, idle.dt);
        g.enter(.aim);
        rest(&g, 100);
        const at = face(&g, offset);
        const forward = d.project(g.bodies[0].pos() + d.v(offset, r.crestHalf, -1));
        const slide = d.norm(d.v(at.x - forward.x, at.y - forward.y, 0));
        var quick = drag(at, slide[0] * 88, slide[1] * 88);
        quick.touch = 1;
        step(&g, quick);
        if (g.phase != .rolling or g.shots[0] != 1) return error.MissedQuickTouch;
        if (@abs(d.dot(g.strike, g.strike) - r.radius * r.radius) > 1e-6 or d.dot(g.strike, g.aim) > 0) return error.PullMissedRim;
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

// Deliberate board positions isolate planar scoring from Jolt's settling
// tolerance. The physical exit tests below use live bodies instead.
fn testScoring() !void {
    var g = r.Game{};
    g.layout();
    for (g.bodies[0..3], [_]f32{ -4, 0, 4 }) |*crest, x| {
        crest.pose.x = x;
        crest.pose.z = 0;
    }
    for (g.editCoins(), [_]f32{ -4, 0, 4, -3 }) |*coin, x| {
        coin.pose.x = x;
        coin.pose.z = 1;
    }
    g.shots = .{ 3, 3, 3, 3 };
    g.advance();
    if (g.phase != .settle or g.winner() != 2) return error.FourCoinWinner;
    for (g.awarded, [_]i32{ 0, 1, 2, 0 }) |owner, expected| if (owner != expected) return error.FourCoinOwner;
    for (g.scores, g.gains, [_]u8{ 2, 1, 3, 0 }) |score, gain, expected| {
        if (score != expected or gain != expected) return error.FourCoinCredit;
    }

    g = .{ .role = 1, .round = 2, .players = 2 };
    g.layout();
    // Equal score with all four coins awarded, including all three singles.
    g.bodies[0].pose.x = -1;
    g.bodies[1].pose.x = 1;
    g.bodies[0].pose.z = 0;
    g.bodies[1].pose.z = 0;
    for (g.editCoins(), 0..) |*coin, i| {
        coin.pose.x = if (i == 2) 1 else -1;
        coin.pose.z = d.fl(i + 1);
    }
    g.shots = .{ 3, 3, 0, 0 };
    g.advance();
    if (g.winner() != -1 or g.scores[0] != 3 or g.scores[1] != 3) return error.TiedFinal;
    step(&g, click(ui.next));
    if (g.phase != .settle) return error.EarlySummarySkip;
    rest(&g, 120);
    step(&g, click(ui.next));
    if (g.phase != .finish or g.winner() != -1) return error.LostTie;
    try returnToInn(&g);

    // Exact planar tie on the 3 is unclaimed. A tiny real lead still wins.
    g = .{ .players = 2 };
    g.layout();
    g.bodies[0].pose.x = -1;
    g.bodies[1].pose.x = 1;
    g.bodies[0].pose.z = 0;
    g.bodies[1].pose.z = 0;
    g.bodies[0].pose.y = 1.4;
    g.bodies[r.coinIndex(2)].pose.x = 0;
    g.bodies[0].pose.x += 1e-6;
    if (g.nearest(2) != 0) return error.NearestPlanarCrest;
    g.bodies[0].pose.x = -1;
    g.shots = .{ 3, 3, 0, 0 };
    g.advance();
    if (g.awarded[2] != -1 or g.scores[0] + g.scores[1] != 3) return error.DistanceTie;
    g.bodies[0].alive = false;
    if (g.nearest(2) != 1) return error.OffTableCrest;

    for ([_]r.Kind{ .crest, .coin }) |kind| {
        g = .{};
        g.layout();
        for (&g.bodies) |*b| {
            if (b.kind == kind) b.alive = false;
        }
        g.advance();
        if (g.phase != .settle or g.winner() != -1) return error.EmptyTable;
        for (g.awarded) |owner| if (owner != -1) return error.EmptyTableOwner;
        for (g.gains, g.scores) |gain, score| if (gain != 0 or score != 0) return error.EmptyTableCredit;
    }
    _ = printf("PASS 1/1/3/1 ownership, 3-3 score tie, exact and near planar ties, empty table\n");
}

fn testEdges() !void {
    var g = seatedGame(3);
    step(&g, pullFrom(&g, g.bodies[0].pos() + d.v(0.19, 0, 1), 158));
    if (g.shotVelocity[2] <= 0) return error.ReverseDirection;
    for (0..180) |_| {
        if (g.phase != .rolling) break;
        step(&g, idle);
        if (d.scene.eye[1] <= 0) return error.FellWithCrest;
    }
    if (g.bodies[0].alive or g.player != 1 or g.phase != .aim or g.drop <= 0 or g.lost != 0) return error.KnockedOut;

    // The last opponent is still moving off the table while one coin is
    // sliding. Even the sole survivor must wait for that coin to settle.
    g = seatedGame(2);
    body_launch(g.bodies[r.coinIndex(0)].id, -9, 0, 0, 0);
    body_launch(g.bodies[r.coinIndex(3)].id, 2.0, 0, 0, 0);
    step(&g, pullFrom(&g, g.bodies[0].pos() + d.v(0.19, 0, 1), 158));
    var waited = false;
    for (0..300) |_| {
        if (g.phase != .rolling) break;
        step(&g, idle);
        if (!g.bodies[0].alive and g.bodies[r.coinIndex(3)].pose.vx > 0.1) {
            if (g.phase != .rolling or g.scores[1] != 0) return error.EarlySurvivorCredit;
            waited = true;
        }
    }
    if (!waited or g.phase != .settle or g.bodies[0].alive or g.winner() != 1) return error.LastPeer;
    if (g.bodies[r.coinIndex(0)].alive or g.awarded[0] != -1 or g.scores[1] != 5) return error.OffTableCoin;
    rest(&g, 150);
    if (g.totalShots != 1 or g.scores[1] != 5 or g.gains[1] != 5) return error.RepeatedSurvivorAward;
    _ = printf("PASS reverse flick, three-seat elimination, real coin exit, sole peer paid 5 once after sleep\n");
}

fn testLastCrest() !void {
    var g = r.Game{};
    g.layout();
    g.player = 2;
    g.bodies[1].alive = false;
    g.bodies[2].alive = false;
    g.bodies[3].alive = false;
    g.advance();
    if (g.phase != .settle or g.gains[0] != 6 or g.scores[0] != 6 or g.winner() != 0) return error.LastPlayer;
    for (g.awarded) |owner| if (owner != 0) return error.LastPlayerOwner;
    rest(&g, 125);
    step(&g, click(ui.next));
    if (g.phase != .aim or g.round != 1 or g.player != 1 or g.scores[0] != 6) return error.SurvivorRound;
    for (g.gains, g.bodies[0..r.maxPlayers]) |gain, crest| if (gain != 0 or !crest.alive) return error.StaleCrest;
    for (g.awarded, g.coins()) |owner, coin| if (owner != -1 or !coin.alive) return error.StaleAwards;

    // The first player used all three shots but still contests coin 1.
    g = .{ .players = 2 };
    g.layout();
    g.shots = .{ 3, 2, 0, 0 };
    g.bodies[r.coinIndex(0)].pose.x = g.bodies[0].pose.x;
    g.bodies[r.coinIndex(0)].pose.z = g.bodies[0].pose.z - 0.75;
    g.advance();
    if (g.phase != .aim or g.player != 1) return error.SpentCrestEliminated;
    g.shots[1] = 3;
    g.advance();
    if (g.phase != .settle or g.awarded[0] != 0) return error.SpentCrestLostCoin;
    _ = printf("PASS sole player paid all 6, next round, exhausted crest still scores\n");
}

fn stress() !void {
    var g = r.Game{};
    var tick = idle;
    tick.dt = 1.0 / 120.0;
    var chains = [_]u32{ 0, 0 };
    var banks = [_]u32{ 0, 0 };
    var falls = [_]u32{ 0, 0 };
    var maxSteps: usize = 0;
    const timbers = r.maps[0].timbers.len;
    const targets = timbers + r.maps[0].shards.len + 1;
    const perLayout = targets * 3;
    const total = r.maps.len * perLayout;
    for (0..total) |index| {
        g.round = (index / targets) % 3;
        g.table = index / perLayout;
        g.layout();
        g.player = 0;
        g.enter(.aim);
        const origin = g.bodies[0].pos();
        // Aim at each timber, each fixed prop and the highest-value coin.
        const map = &r.maps[g.table];
        const trial = index % targets;
        const target = switch (trial) {
            0...timbers - 1 => map.timbers[trial].p,
            targets - 1 => map.coins[g.round][2],
            else => map.shards[trial - timbers],
        };
        const offset = (d.rand(index * 17) - 0.5) * 0.8;
        const direction = d.norm((target - origin + d.v(offset, 0, 0)) * d.v(1, 0, 1));
        var before: [r.coinValues.len]d.V = undefined;
        for (&before, g.coins()) |*p, coin| p.* = coin.pos();
        const power = if (trial == 1) 1 else 0.6 + 0.4 * d.rand(index + 14);
        g.fire(direction * d.s(r.launchSpeed(power)));
        var n: usize = 0;
        while (n < 1440 and g.phase == .rolling) : (n += 1) {
            r.update(&g, tick);
        }
        if (g.phase == .rolling) {
            _ = printf("not asleep index=%d\n", @as(c_int, @intCast(index)));
            return error.NeverSlept;
        }
        maxSteps = @max(n, maxSteps);
        for (g.props(), map.shards) |b, fixed| {
            if (b.kind != .shard or !b.alive or @abs(b.pose.x - fixed[0]) + @abs(b.pose.z - fixed[2]) > 1e-5) return error.MovedFixture;
        }
        var logs: u64 = 0;
        var other: u64 = 0;
        var knocked = false;
        var touchedShard = false;
        const crestHits = body_contacts(g.bodies[0].id);
        for (g.bodies[0..g.n]) |b| switch (b.kind) {
            .log => {
                logs |= bit(b);
                // More than 15 degrees from upright, independent of yaw.
                if (d.rigid(b.pose).y[1] < @cos(d.pi / 12)) knocked = true;
            },
            .shard => if (crestHits & bit(b) != 0) {
                touchedShard = true;
            },
            else => other |= bit(b),
        };
        falls[g.table] += @intFromBool(knocked);
        banks[g.table] += @intFromBool(touchedShard);
        for (before, g.coins()) |p, coin| {
            const mask = body_contacts(coin.id);
            const delta = coin.pos() - p;
            // Count coins moved by timber alone.
            if ((mask & logs) != 0 and (mask & other) == 0 and d.dot(delta, delta) > 0.0025) {
                chains[g.table] += 1;
                break;
            }
        }
    }
    _ = printf("%zu shots settled, slowest=%zu steps\n", @as(usize, total), maxSteps);
    for (0..r.maps.len) |table| {
        _ = printf("%zu shots layout=%zu tilted block=%u indirect coin=%u shard contact=%u\n", @as(usize, perLayout), table, falls[table], chains[table], banks[table]);
        if (falls[table] == 0 or chains[table] == 0 or banks[table] == 0) return error.ContactCoverage;
    }
}

fn testTables() !void {
    const Range = @import("warmup.zig").Range;
    for (0..2) |table| {
        var g = r.Game{ .phase = .welcome, .nextTable = table, .language = if (table == 1) .zh else .en };
        var finger = idle;
        finger.touch = 1;
        finger.stickHeld = 1;
        finger.stickStartY = 550;
        finger.stickY = 472;
        for (0..21) |_| step(&g, finger);
        step(&g, idle);
        if (g.inn.pos[2] > inn.entrance[2] - 1.3) return error.TouchStick;
        try sitAt(&g, 0, table, true);
        if (g.inn.mode != .online) return error.OnlineDesk;
        step(&g, click(if (table == 1) ui.join else ui.host));
        if (table == 1) {
            if (g.inn.mode != .entry or !g.inn.profile.loading()) return error.NoRankPreview;
            g.inn.profile = .{};
            step(&g, click(ui.confirmRanked));
        }
        if (g.inn.ranked != (table == 1) or g.phase != .walk or g.net.mode != .solo or g.role != 0) return error.FalseMatch;
        try finishPhase(&g, .walk, r.walkSeconds, .wait);
        try returnToInn(&g);
        for (0..r.maxPlayers) |seat| {
            var lobby = r.Game{ .role = @intCast(1 + seat), .phase = .wait, .table = table, .inn = .{ .mode = .lan } };
            lobby.prepare();
            lobby.putDown(seat);
            var range = Range{};
            range.start(&lobby);
            const board = &range.board;
            if (board.localPlayer() != seat or board.player != seat) return error.WrongPracticeSeat;
            for (0..r.maxPlayers) |i| if (board.bodies[i].alive != (i == seat)) return error.ForeignCrest;
            rest(board, 170);
            for (0..5) |_| {
                if (board.phase != .aim or !board.bodies[seat].alive) return error.PracticeLimit;
                board.fire(d.norm(board.bodies[seat].pos() * d.v(1, 0, 1)) * d.s(15));
                rest(board, 520);
                if (board.shots[seat] != 0 or board.scores[seat] != 0 or board.totalShots != 0 or lobby.phase != .wait) return error.PracticeLeak;
            }
            // Interrupt a moving crest. The match cannot borrow the range's bodies.
            board.fire(d.X * d.s(6));
            rest(board, 4);
            if (board.phase != .rolling) return error.NoPracticeShot;
            lobby.beginMatch(r.maxPlayers);
            if (lobby.totalShots != 0 or lobby.player != 0 or lobby.drag or lobby.power != 0 or lobby.phase != .arrive) return error.LeakedTurn;
            for (lobby.bodies[0..r.maxPlayers], 0..) |b, i| {
                const offset = b.pos() - r.spawn(table, i);
                if (!b.alive or d.dot(offset, offset) > 0.0001) return error.DirtyStart;
                if (seat == 0) {
                    var actual: d.Pose = undefined;
                    body_read(b.id, &actual);
                    const gap = actual.pos() - b.pos();
                    if (d.dot(gap, gap) > 0.0001) return error.DirtyPhysics;
                }
            }
            for (lobby.coins(), r.maps[table].coins[0]) |coin, mark| {
                const gap = coin.pos() - mark;
                if (!coin.alive or d.dot(gap, gap) > 0.0001) return error.DirtySilver;
            }
        }
    }
    _ = printf("PASS both online practice entries, touch walking, all four practice seats on two layouts, five repeat shots then reset while moving\n");
}

fn testRanked() !void {
    const rank = @import("rank.zig");
    const std = @import("std");
    var buf: [96]u8 = undefined;
    for (0..16) |i| {
        const entry = rank.Rank{ .lp = @intCast(i * 100), .played = 5 };
        for ([_]@import("i18n.zig").Language{ .en, .zh }) |locale| {
            const w = locale.copy();
            const str = entry.label(w, &buf);
            if (!std.mem.startsWith(u8, str, w.tiers[i / 3]) or !std.mem.endsWith(u8, str, "0 LP")) return error.WrongTier;
            const provisional = rank.Rank{ .lp = entry.lp, .played = 4 };
            if (!std.mem.startsWith(u8, provisional.label(w, &buf), w.placement)) return error.EarlyTier;
        }
    }
    const en = @import("i18n.zig").Language.en.copy();
    const below = rank.Rank{ .lp = 1499, .played = 6 };
    if (!std.mem.eql(u8, below.label(en, &buf), "Diamond I   99 LP")) return error.WrongDivision;
    var g = r.Game{ .phase = .welcome, .inn = .{ .mode = .online } };
    step(&g, click(ui.join));
    if (g.inn.mode != .entry) return error.SkipConfirmation;
    step(&g, click(ui.confirmRanked));
    if (g.phase != .welcome) return error.NotReady;
    g.inn.profile = .{ .status = .ready, .offer = 19, .eligible = true };
    step(&g, click(ui.closeTable));
    step(&g, click(ui.host));
    if (g.inn.ranked or g.net.offer != 0 or g.phase != .walk) return error.CasualOffer;
    g = .{ .phase = .welcome, .inn = .{ .mode = .entry, .profile = .{ .status = .ready, .offer = 19, .eligible = true } } };
    step(&g, click(ui.host));
    if (g.inn.mode != .entry) return error.StaleRankButton;
    step(&g, click(ui.confirmRanked));
    if (!g.inn.ranked or g.net.offer != 19 or g.phase != .walk) return error.MissingOffer;
    g = .{ .phase = .welcome, .inn = .{ .mode = .gift, .profile = .{ .status = .ready, .period = 17 } } };
    step(&g, click(ui.checkIn));
    step(&g, click(ui.checkIn));
    if (g.inn.profile.status != .claim or g.inn.profile.claimed or g.inn.mode != .gift) return error.OptimisticGrant;
    var packet: [@import("wire.zig").accountBytes]u8 = @splat(0);
    packet[1] = 1;
    packet[2] = 17;
    @memcpy(packet[26..28], "40");
    @memcpy(packet[50..52], "30");
    packet[74] = '5';
    g.inn.profile.receive(&packet);
    step(&g, click(ui.checkIn));
    if (g.inn.profile.status != .ready or !g.inn.profile.claimed or g.inn.profile.canClaim()) return error.DuplicateGrant;
    @memset(packet[2..10], 0xff);
    g.inn.profile.receive(&packet);
    if (g.inn.profile.status != .unavailable or g.inn.profile.canClaim()) return error.AcceptedInvalidPeriod;
    step(&g, click(ui.back));
    if (g.inn.mode != .gift) return error.HiddenBackTarget;
    step(&g, click(ui.stand));
    if (g.inn.mode != .rising) return error.CheckInStand;
    _ = printf("PASS check-in waits for confirmation, blocks repeat claim, one visible Stand up action\n");
}

fn testService() !void {
    for (0..4) |id| {
        for ([_]bool{ false, true }) |practice| {
            var g = r.Game{ .role = @intCast(id + 1), .training = practice, .practiceSeat = id, .net = .{ .mode = .guest }, .phase = .arrive };
            g.layout();
            g.enter(.setting);
            for ([_]f32{ 0, 0.70, r.setSeconds }) |t| {
                g.time = t;
                camera.update(&g, d.scene.out, idle.dt);
                const mark = staging.service(&g, t);
                const showing = t > 0 and t < r.setSeconds;
                if (d.visible(mark.tray.p) != showing or d.visible(mark.root.at(d.v(0, 4.8, 0))) != showing) return error.AisleVisibility;
            }
            for (0..4) |j| {
                const i = r.coinIndex(j);
                const at = staging.land(&g, i) - staging.flight;
                const lift = staging.trayCoin(staging.service(&g, at).tray, j);
                const air = staging.pose(&g, i, at + 0.00001) orelse return error.NoCoinLift;
                const gap = lift.p - air.p;
                if (d.dot(gap, gap) > 1e-6 or d.dot(d.norm(lift.y), d.norm(air.y)) < 0.999) return error.CoinPop;
            }
        }
    }
    _ = printf("PASS server enters and exits outside view, four tray pickups, practice and match, all seats\n");
}

fn testRestoredMatch() !void {
    for (1..5) |role| {
        var g = r.Game{};
        @import("online.zig").restoreSeat(&g, 12, 1, @intCast(role));
        if (!g.rankedActive() or g.role != role or g.table != 1 or !g.net.paused or !g.net.locked or !inn.clear(g.inn.pos)) return error.RestoredTable;
        var esc = idle;
        esc.keys = 1;
        step(&g, esc);
        step(&g, click(ui.back));
        if (g.phase != .aim or g.net.matchID != 12) return error.LeftRanked;
        g.scores = .{ 6, 1, 1, 4 };
        g.net.receipt[3] = 1;
        g.enter(.finish);
        if (g.rankedActive() or g.winner() != 3 or g.highScore() != 4) return error.ForfeitedWinner;
        step(&g, click(ui.leave));
        if (g.phase != .returning) return error.StuckInResults;
    }
    _ = printf("PASS rejoin all ranked seats, no active leave, forfeiting leader excluded, leave after results\n");
}

pub fn run() !void {
    // The retired counter scene occupied 8. These IDs are also consumed by the relay.
    if (@backingInt(r.State.aim) != 4 or @backingInt(r.State.finish) != 7 or @backingInt(r.State.wait) != 9 or @backingInt(r.State.setting) != 12) return error.WirePhase;
    var f: d.Frame = undefined;
    d.scene.out = &f;
    try testPuzzles();
    try testCreationFailure();
    try testFrameBoundaries();
    try testFloorInput();
    try testRanked();
    try testRestoredMatch();
    try testService();
    try testFloor();
    try testTwoThumbs();
    try testFreeSeats();
    try testMenu();
    try testTables();
    try testGuests();
    try testMatch(2);
    try testMatch(3);
    try testMatch(4);
    try testCups();
    try testGuestClock();
    try testControl();
    try testMouse();
    try testQuickGestures();
    try testTracking();
    try testReturnToSeat();
    try testObstruction();
    try testRimAim();
    try testSpin();
    try testScoring();
    try testEdges();
    try testLastCrest();
    try stress();
    try @import("routes_test.zig").testRoutes();
}
