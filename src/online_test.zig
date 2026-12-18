// Drive the production client state machine with a deterministic transport.
// These tests neither open a socket nor touch the native credential store.
const std = @import("std");
const expect = std.testing.expect;
const d = @import("draw.zig");
const r = @import("rules.zig");
const ui = @import("ui.zig");
const east = @import("riichi.zig");
const online = @import("online.zig");
const Move = online.Move;
const Snapshot = online.Snapshot;
comptime {
    _ = @import("referee.zig");
}
extern fn referee_start(table: u32) c_int;
extern fn referee_tick(input: *const Move, out: *Snapshot) c_int;

const Fixture = struct {
    status: c_int = 0,
    readStatus: c_int = 0,
    progress: c_int = 0,
    receipt: [6]u32 = @splat(0),
    board: ?Snapshot = null,
    eastFrame: ?[east.bytes]u8 = null,
    sentEast: ?[east.bytes]u8 = null,
    sentEastCount: usize = 0,
    incoming: ?Move = null,
    outgoing: ?Move = null,
    welcome: c_int = 2,
    peerStatus: [3]c_int = @splat(0),
    opens: usize = 0,
    closes: usize = 0,
    netCloses: usize = 0,
    netDrains: usize = 0,
    writes: usize = 0,
    sounds: [16]usize = @splat(0),
    op: u32 = 0,
    reference: u64 = 0,
    key: u32 = 0,
    requested: u32 = 0,
    match: u64 = 12,
    launched: f32 = 0,
    steps: usize = 0,
    failCreation: bool = false,
};
var f = Fixture{};

export fn relay_configured() c_int {
    return 1;
}
export fn relay_open(key: u32, op: u32, ref: u64) void {
    f.requested = key;
    f.opens += 1;
    f.op = op;
    f.reference = ref;
}
export fn relay_table() u32 {
    return f.key;
}
export fn relay_match() u64 {
    return f.match;
}
export fn relay_progress(out: *[6]u32) c_int {
    if (f.progress == 2) out.* = f.receipt;
    return f.progress;
}
export fn relay_status() c_int {
    return f.status;
}
export fn relay_read(slot: c_int, dst: *anyopaque, size: u32) c_int {
    if (slot == 0 and size == @sizeOf(Snapshot)) {
        if (f.board) |board| {
            const out: *Snapshot = @ptrCast(@alignCast(dst));
            out.* = board;
            f.board = null;
            return 1;
        }
    }
    return net_read(slot, dst, size);
}
export fn relay_write(src: *const anyopaque, size: u32) void {
    if (size == @sizeOf(Move)) {
        const action: *align(1) const Move = @ptrCast(src);
        f.outgoing = action.*;
    }
    f.writes += 1;
}
export fn relay_close() void {
    f.closes += 1;
}
export fn account_logout() void {
    unreachable;
}
export fn net_browse(_: [*]u32, _: c_int) c_int {
    unreachable;
}
export fn net_open(_: c_int, _: u32, _: u8) c_int {
    unreachable;
}
export fn net_accept() c_int {
    unreachable;
}
export fn net_status(slot: c_int) c_int {
    if (slot == 0) return f.welcome;
    return if (slot > 0 and slot < 3) f.peerStatus[@intCast(slot)] else 0;
}
export fn net_read(slot: c_int, dst: *anyopaque, size: u32) c_int {
    if (slot == 0 and size == @sizeOf(Move)) {
        if (f.incoming) |move| {
            const out: *Move = @ptrCast(@alignCast(dst));
            out.* = move;
            f.incoming = null;
            return 1;
        }
    }
    if (slot == 0 and size == east.bytes) {
        if (f.eastFrame) |frame| {
            const out: *[east.bytes]u8 = @ptrCast(@alignCast(dst));
            out.* = frame;
            f.eastFrame = null;
            return 1;
        }
    }
    return f.readStatus;
}
export fn net_write(_: c_int, src: *const anyopaque, size: u32, _: c_int) void {
    if (size == east.bytes) {
        const bytes: *const [east.bytes]u8 = @ptrCast(@alignCast(src));
        f.sentEast = bytes.*;
        f.sentEastCount += 1;
    }
    relay_write(src, size);
}
export fn net_drop(_: c_int) void {
    unreachable;
}
export fn net_promote(_: c_int, _: c_int) c_int {
    unreachable;
}
export fn net_drain() void {
    f.netDrains += 1;
}
export fn net_lock() c_int {
    unreachable;
}
export fn net_close() void {
    f.netCloses += 1;
}
export fn sound(id: c_int, _: f32) void {
    if (id >= 0 and id < f.sounds.len) f.sounds[@intCast(id)] += 1;
}
export fn sound_mute(_: c_int) void {}
export fn physics_clear() void {}
export fn body_spin(_: c_int) f32 {
    return 0;
}
export fn body_add(_: c_int, _: f32, _: f32, _: f32, _: f32, _: f32, _: f32, _: f32, _: f32, _: f32, _: f32) c_int {
    return if (f.failCreation) -1 else 1;
}
export fn body_read(_: c_int, _: *d.Pose) void {}
export fn body_place(_: c_int, _: f32, _: f32, _: f32, _: f32) void {}
export fn body_drop(_: c_int) void {}
export fn body_launch(_: c_int, x: f32, _: f32, _: f32, _: f32) void {
    f.launched = x;
}
export fn body_hits(_: [*]d.Hit) c_int {
    return 0;
}
export fn physics_step() c_int {
    f.steps += 1;
    return 0;
}

fn step(g: *r.Game, dt: f32, keys: u32) void {
    online.update(g, .{ .x = 0, .y = 0, .dt = dt, .keys = keys, .down = 0, .pressed = 0, .released = 0, .cancel = 0 });
}
fn start() r.Game {
    f = .{ .key = 1 };
    var g = r.Game{};
    online.restoreSeat(&g, f.match, 1, 2);
    step(&g, 0.01, 0);
    return g;
}
fn sendBoard(g: *const r.Game, phase: r.State) void {
    var server = g.*;
    server.phase = phase;
    server.player = g.localPlayer();
    server.placed = r.fullMask;
    server.net.live = true;
    server.scores[1] = 7;
    f.board = online.snapshot(&server, null);
}

test "minimized client drains snapshots and sends neutral heartbeats without rendering" {
    const background = @import("game_input.zig").background;
    var warmup = @import("warmup.zig").Range{};
    var g = start();
    f.status = 5;
    try expect(background(&g, &warmup, true, 0.05) == null and g.net.rejoin == .connecting);
    try expect(background(&g, &warmup, false, 0.05) == null and g.net.rejoin == .awaiting_snapshot);
    // Twenty seconds at 20 Hz exceeds both the relay inbox and LAN timeout.
    for (0..400) |_| {
        sendBoard(&g, .aim);
        try expect(background(&g, &warmup, false, 0.05) == null and f.board == null);
    }
    try expect(g.net.live and f.writes >= 18 and f.outgoing.?.release == 0);
    g.inn.mode = .lan;
    g.net.matchID = 0;
    f.writes = 0;
    for (0..400) |_| try expect(background(&g, &warmup, false, 0.05) == null);
    try expect(f.writes >= 18 and f.outgoing.?.release == 0);
}

test "slow rejoin retains one handshake and waits for the authoritative board" {
    var g = start();
    for (0..360) |_| step(&g, 1.0 / 60.0, 0);
    try expect(f.opens == 1 and f.op == 'U' and f.reference == 12);
    step(&g, 0.016, 4);
    try expect(g.muted and g.net.paused and !g.net.live);
    step(&g, 0.016, 8);
    try expect(g.help);
    step(&g, 0.016, 8);
    f.status = 5;
    step(&g, 0.016, 0);
    f.progress = 1;
    step(&g, 0.016, 0);
    try expect(g.net.rejoin == .awaiting_snapshot and g.net.paused and f.writes == 0);
    f.progress = 0;
    step(&g, 0.016, 0);
    try expect(g.net.paused and !g.net.live and f.writes == 1);
    try expect(f.outgoing.?.role == 2 and f.outgoing.?.phase == @backingInt(r.State.aim) and f.outgoing.?.release == 0);
    sendBoard(&g, .aim);
    step(&g, 0.016, 0);
    try expect(g.net.live and !g.net.paused and g.scores[1] == 7 and g.net.rejoin == .none);
}

test "only transient errors retry, with bounded exponential backoff" {
    var g = start();
    f.status = -1;
    for ([_]f32{ 0.5, 1, 2, 4, 8, 8 }) |delay| {
        const opens = f.opens;
        step(&g, 0.01, 0);
        try expect(g.net.rejoin == .backoff and g.net.retry == delay);
        step(&g, delay - 0.125, 0);
        try expect(f.opens == opens);
        step(&g, 0.125, 0);
        try expect(f.opens == opens + 1 and g.net.rejoin == .connecting);
    }
    step(&g, 120, 0);
    try expect(g.net.matchID == 0 and f.closes == 1);
    for ([_]c_int{ -2, -3, 4, 5 }) |status| {
        g = start();
        f.status = status;
        f.match = 13;
        step(&g, 0.01, 0);
        try expect(g.net.matchID == 0 and f.closes == 1 and g.phase == .welcome);
    }
}

fn tap(area: ui.Rect) d.Input {
    var input = std.mem.zeroes(d.Input);
    input.pressed = 1;
    input.touch = 1;
    input.pressX = area.x;
    input.pressY = area.y;
    return input;
}

test "LAN discovery and manual code edits use the visible targets" {
    var room = r.Game{ .phase = .welcome, .inn = .{ .mode = .lan } };
    room.net.foundCount = 5;
    room.net.found[4] = 123456789;
    r.update(&room, tap(ui.page));
    r.update(&room, tap(ui.found(0)));
    try expect(room.phase == .choose and room.net.selected == 123456789);

    var manual = r.Game{ .phase = .choose, .inn = .{ .mode = .lan }, .net = .{ .mode = .entering } };
    for (0..9) |i| online.update(&manual, tap(ui.key(i)));
    online.update(&manual, tap(ui.codeSlot(4)));
    online.update(&manual, tap(ui.key(10)));
    try std.testing.expectEqualStrings("123406789", &manual.net.digits);
    try expect(manual.net.editing == null and manual.net.length == 9);
}

test "leaving practice retires the queue before returning to the hall" {
    for ([_]c_int{ 0, 2 }) |status| {
        f = .{ .status = status };
        var g = r.Game{ .phase = .wait, .inn = .{ .mode = .online, .ranked = true }, .net = .{ .offer = 8 } };
        var range = @import("warmup.zig").Range{};
        var input = std.mem.zeroes(d.Input);
        input.dt = 0.016;
        _ = range.update(&g, input);
        try expect(range.active and f.opens == 1 and g.net.queue != .off);
        _ = range.update(&g, tap(ui.back));
        try expect(!range.active and g.phase == .returning and f.closes == 1);
        step(&g, r.returnSeconds, 0);
        const clock = g.clock;
        _ = @import("game_input.zig").background(&g, &range, false, 0.05);
        try expect(g.phase == .welcome and g.clock == clock);
        try expect(g.net.queue == .off and g.net.offer == 0 and g.net.connected == 0);
    }
}

test "queue authentication loss exits practice for the sign-in door" {
    var g = r.Game{ .phase = .wait, .inn = .{ .mode = .online, .ranked = true }, .net = .{ .offer = 8 } };
    f = .{ .status = -3 };
    step(&g, 0.016, 0);
    try expect(f.op == 'R' and f.closes == 1 and g.phase == .returning);
    step(&g, r.returnSeconds, 0);
    try expect(g.phase == .welcome);
}

test "switching tabs cancels the profile request and preserves the chosen casual game" {
    f = .{ .status = 2 };
    var g = r.Game{ .phase = .welcome, .inn = .{ .mode = .online } };
    online.update(&g, tap(ui.gameChoice));

    try expect(g.choice == 2 and f.opens == 0);
    online.update(&g, tap(ui.rankedTab));
    try expect(g.inn.mode == .entry and f.opens == 1 and f.op == 'P');
    for ([_]ui.Rect{ ui.rankedTab, ui.gameChoice, ui.mapChoice, ui.startMatch }) |target| {
        online.update(&g, tap(target));
        try expect(g.phase == .welcome and g.inn.profile.loading() and g.choice == 2 and f.opens == 1);
    }
    online.update(&g, tap(ui.casualTab));
    try expect(f.closes == 1 and !g.inn.profile.loading() and g.inn.mode == .online);
    online.update(&g, tap(ui.casualTab));
    try expect(g.phase == .welcome and g.choice == 2 and f.opens == 1);
    online.update(&g, tap(ui.startMatch));
    step(&g, r.walkSeconds, 0);
    try expect(f.opens == 2 and f.op == 'S' and f.requested == 2 and f.reference == 0);
}

test "ranked requires confirmation and never submits the casual selection" {
    f = .{};
    var g = r.Game{ .phase = .welcome, .choice = 3, .inn = .{ .mode = .online } };
    online.update(&g, tap(ui.rankedTab));
    try expect(f.op == 'P' and g.net.offer == 0);
    g.inn.profile = .{ .status = .ready, .offer = 19, .eligible = true };
    for ([_]ui.Rect{ ui.rankedTab, ui.gameChoice, ui.mapChoice }) |target| {
        online.update(&g, tap(target));
        try expect(g.phase == .welcome and g.choice == 3 and g.net.offer == 0 and f.opens == 1);
    }
    online.update(&g, tap(ui.startMatch));
    step(&g, r.walkSeconds, 0);
    try expect(f.opens == 2 and f.op == 'R' and f.requested == 255 and f.reference == 19);
}

test "casual changes maps for Crest and starts Riichi without a map selection" {
    var g = r.Game{ .phase = .welcome, .inn = .{ .mode = .online } };
    r.update(&g, tap(ui.mapChoice));
    try expect(g.choice == 1);
    r.update(&g, tap(ui.gameChoice));
    try expect(g.choice == 2);
    try expect(@import("inn.zig").nextChoice(g.choice, .map, .casual) == null);
    r.update(&g, tap(ui.mapChoice));
    try expect(g.choice == 2);
    r.update(&g, tap(ui.gameChoice));
    try expect(g.choice == 0);
}

test "casual joins the single Riichi queue without creating a Crest practice board" {
    f = .{ .status = 2, .key = 2 };
    var g = r.Game{ .phase = .welcome, .inn = .{ .mode = .online } };
    r.update(&g, tap(ui.gameChoice));
    try expect(g.choice == 2);
    r.update(&g, tap(ui.startMatch));
    var range = @import("warmup.zig").Range{};
    var input = std.mem.zeroes(d.Input);
    input.dt = 0.05;
    for (0..80) |_| _ = range.update(&g, input);
    try expect(f.op == 'S' and f.requested == 2 and f.opens == 1);
    try expect(g.phase == .wait and !range.active and g.riichi() and g.net.connected == 2);
    f.status = 4;
    _ = range.update(&g, input);
    try expect(g.phase == .aim and g.net.mode == .guest and g.net.matchID == 0 and g.tableKey() == 2);
}

test "ranked ignores the casual selection and rejoins the assigned court" {
    var g = r.Game{ .phase = .wait, .choice = 3, .inn = .{ .mode = .online, .ranked = true }, .net = .{ .offer = 8 } };
    f = .{ .status = 6, .key = 2 };
    step(&g, 0.016, 0);
    try expect(f.op == 'R' and f.requested == 255 and g.role == 3 and g.riichi() and g.tableKey() == 2);
    online.restoreSeat(&g, 12, 2, 3);
    step(&g, 0.016, 0);
    try expect(f.op == 'U' and f.requested == 2 and f.reference == 12 and g.role == 3);
    f.key = 3;
    step(&g, 0.016, 0);
    // A rejected cold resume never had a board to rise from.
    try expect(g.phase == .welcome and g.net.mode == .failed and g.net.errorHint == .disconnected and f.closes == 1);
}

test "a disconnect immediately after assignment resumes the paid seat" {
    var g = r.Game{ .phase = .wait, .inn = .{ .mode = .online, .ranked = true }, .net = .{ .offer = 8 } };
    f = .{ .status = 5, .readStatus = -1 };
    step(&g, 0.016, 0);
    try expect(g.net.matchID == 12 and g.role == 2 and f.op == 'R');
    step(&g, 0.016, 0);
    step(&g, 0.016, 0);
    try expect(g.net.paused and f.opens == 2 and f.op == 'U' and f.reference == 12);
    f.readStatus = 0;
    step(&g, 0.016, 0);
    sendBoard(&g, .aim);
    step(&g, 0.016, 0);
    try expect(g.net.live and g.net.matchID == 12 and g.role == 2);
}

test "finish and receipt can arrive in either order, or the receipt can be lost" {
    for ([_]c_int{ 2, 0, -1 }) |initial| {
        var g = start();
        f.status = 5;
        step(&g, 0.016, 0);
        g.inn.profile.rank = .{ .lp = 980, .played = 7 };
        f.progress = initial;
        f.receipt = .{ 980, 993, 8, 1, 10, 1 };
        sendBoard(&g, .finish);
        step(&g, 0.016, 0);
        try expect(g.phase == .finish and !g.net.paused);
        if (initial != 2) try expect(g.inn.profile.rank.lp == 980 and !g.net.receivedReceipt);
        f.progress = 2;
        step(&g, 0.016, 0);
        if (initial == -1) {
            try expect(g.net.receiptClosed and g.inn.profile.rank.lp == 980);
        } else {
            try expect(g.net.receivedReceipt and g.inn.profile.rank.lp == 993 and g.inn.profile.rank.played == 8);
            try expect(g.net.receipt[3] == 1 and g.net.receipt[4] == 10);
            f.receipt = @splat(0);
            step(&g, 0.016, 0);
            try expect(g.inn.profile.rank.lp == 993);
        }
        step(&g, 0.016, 1);
        try expect(g.phase == .returning and f.closes == 1);
    }
}

test "pauses and lost connections retire an unacknowledged shot" {
    var g = start();
    f.status = 5;
    step(&g, 0.016, 0);
    sendBoard(&g, .aim);
    step(&g, 0.016, 0);
    g.net.pending = shot(2, 1, 0);
    g.drag = true;
    f.progress = 1;
    step(&g, 0.016, 0);
    try expect(g.net.pending == null and !g.drag);
    f.progress = 0;
    step(&g, 0.016, 0);
    try expect(f.outgoing.?.release == 0);
    g.net.pending = shot(2, 1, 0);
    f.readStatus = -1;
    step(&g, 0.016, 0);
    try expect(g.net.rejoin == .backoff and g.net.pending == null and g.net.paused);
}

test "a failed host setup never steps stale practice bodies" {
    f = .{ .status = 4, .match = 0 };
    var lobby = r.Game{ .phase = .wait, .inn = .{ .mode = .online } };
    var range = @import("warmup.zig").Range{};
    range.start(&lobby);
    range.board.fire(d.X);
    try expect(range.board.phase == .rolling);
    f.failCreation = true;
    const visible = range.update(&lobby, .{ .dt = 0.016, .x = 0, .y = 0, .keys = 0, .down = 0, .pressed = 0, .released = 0, .cancel = 0 });
    try expect(visible == &lobby and lobby.net.mode == .host and lobby.failure != null);
    try expect(f.steps == 0 and f.writes == 0);
}

fn host(online_room: bool) r.Game {
    f = .{};
    const links = if (online_room) @as(u32, r.fullMask) else 3;
    var g = r.Game{
        .phase = .aim,
        .role = 1,
        .players = if (online_room) 4 else 2,
        .inn = .{ .mode = if (online_room) .online else .lan },
        .net = .{ .mode = .host, .links = links, .waiting = links, .locked = true },
    };
    g.layout();
    return g;
}

test "idle host before guests finish seating uses the 30/18 Hz cadence" {
    for ([_]bool{ false, true }) |is_online| {
        for ([_]usize{ 60, 120 }) |hz| {
            var g = host(is_online);
            for (0..hz * 10) |_| step(&g, 1 / d.fl(hz), 0);
            const frames = if (is_online) f.writes / 3 else f.writes;
            const target: usize = if (is_online) 180 else 300;
            try expect(g.time == 0 and frames >= target - 1 and frames <= target + 1);
        }
    }
}
fn shot(role: u32, table: u32, serial: u32) Move {
    return .{ .role = role, .table = table, .phase = @backingInt(r.State.aim), .serial = serial, .round = 0, .release = 1, .dx = 0.996, .ox = r.radius, .power = 0.5 };
}
test "host Help allows peer release, normalized launch and physics ticks" {
    var g = host(false);
    g.net.live = true;
    g.player = 1;
    g.help = true;
    f.incoming = shot(2, 0, 0);
    step(&g, 0.016, 0);
    try expect(g.phase == .rolling and g.totalShots == 1);
    try expect(@abs(f.launched - r.launchSpeed(0.5)) < 0.0001);
    g.help = true;
    step(&g, 0.016, 0);
    try expect(f.steps > 0);
}
test "a peer firing on the turn boundary starts a new trail without an intervening draw" {
    const effects = @import("effects.zig");
    var g = host(false);
    g.net.live = true;
    g.camera.gesture.reach = 1;
    g.fire(d.X);
    effects.step(&g, 0.016, null);
    try expect(g.effects.length == 1 and g.camera.gesture.reach == 1);
    // The host settles the first shot and accepts the next one in a single tick.
    f.incoming = shot(2, 0, 1);
    step(&g, 0.016, 0);
    try expect(g.phase == .rolling and g.totalShots == 2 and g.player == 1);
    effects.step(&g, 0.016, null);
    try expect(g.effects.length == 1 and g.camera.gesture.reach == 0);
    try expect(@reduce(.And, g.effects.tail[0] == g.bodies[1].pos()));
}
test "a shot released during the camera handoff cannot resume that handoff next round" {
    var g = host(false);
    g.fire(d.X);
    g.advance();
    try expect(g.phase == .aim and g.camera.exchange > 0);
    g.windup.raise = 1;
    g.fire(d.Z);
    try expect(g.windup.raise == 1);
    g.enter(.settle);
    g.enter(.aim);
    try expect(g.camera.exchange == 0 and g.windup.raise == 0);
}
test "referee bounds layouts and gives the result panel time to be read" {
    f = .{};
    try expect(referee_start(r.maps.len) == -1);
    try expect(referee_start(0) == 0);
    var p: Snapshot = undefined;
    for (0..12) |i| {
        const move = shot(@intCast(i % 4 + 1), 0, @intCast(i));
        try expect(referee_tick(&move, &p) == 0);
        try expect(referee_tick(&move, &p) == 0);
    }
    const idle = std.mem.zeroes(Move);
    for (0..110) |_| try expect(referee_tick(&idle, &p) == 0);
    try expect(p.gesture.phase == @backingInt(r.State.settle));
    for (0..6) |_| try expect(referee_tick(&idle, &p) == 0);
    try expect(p.gesture.phase == @backingInt(r.State.aim) and p.gesture.round == 1);
}
test "scene reset handoff" {
    const camera = @import("camera.zig");
    const inn = @import("inn.zig");
    var frame: d.Frame = undefined;
    defer d.scene = .{};
    for ([_]r.State{ .aim, .rolling }) |phase| for (0..r.maxPlayers) |id| for (inn.desks[0].chairs()) |chair| for ([_]u8{ 0, 1, 2 }) |action| {
        f = .{ .match = 0 };
        var lobby = r.Game{ .phase = .wait, .inn = .{ .mode = .online, .seat = chair, .sit = 1 } };
        var range = @import("warmup.zig").Range{};
        range.start(&lobby);
        const play = &range.board;
        play.enter(.aim);
        play.controls.yaw = 0.86;
        play.controls.pitch = 0.5;
        camera.update(play, &frame, 2);
        if (phase == .rolling) play.enter(.rolling);
        camera.update(play, &frame, 0);
        const old = r.stage(play);
        const eye = old.at(d.scene.eye);
        const front = d.norm(old.dir(d.scene.front));
        const zoom = d.scene.focal;
        var input = std.mem.zeroes(d.Input);
        input.dt = 0;
        switch (action) {
            0 => f.status = @intCast(id + 4),
            1 => {
                input.pressed = 1;
                input.pressX = ui.reset.x;
                input.pressY = ui.reset.y;
                input.x = input.pressX;
                input.y = input.pressY;
            },
            2 => input.keys = 1,
            else => unreachable,
        }
        const shown = range.update(&lobby, input);
        try expect(shown.phase == ([_]r.State{ .arrive, .setting, .returning })[action]);
        camera.update(shown, &frame, 0);
        const new = r.stage(shown);
        const gap = new.at(d.scene.eye) - eye;
        try expect(d.dot(gap, gap) < 0.000001);
        try expect(d.dot(front, d.norm(new.dir(d.scene.front))) > 0.999999);
        try expect(@abs(zoom - d.scene.focal) < 0.00001);
    };
}

test "a restored guest waits for the first snapshot to place cups" {
    var g = start();
    try expect(g.awaitingBoard() and g.placed == 0);
    f.status = 5;
    step(&g, 0.016, 0);
    step(&g, 0.016, 0);
    try expect(g.net.rejoin == .awaiting_snapshot and g.placed == 0);

    // The seat may resume in a later round with a moved or missing cup.
    sendBoard(&g, .aim);
    f.board.?.gesture.round = 1;
    f.board.?.poses[r.cupIndex(0)].x = 1.25;
    f.board.?.alive &= ~(@as(u32, 1) << @intCast(r.cupIndex(1)));
    step(&g, 0.016, 0);
    try expect(g.round == 1 and g.placed == r.fullMask and !g.awaitingBoard());
    try expect(g.bodies[r.cupIndex(0)].pose.x == 1.25 and !g.bodies[r.cupIndex(1)].alive);
}

test "a cancelled pull sends a neutral preview without losing the local strike" {
    for ([_]bool{ false, true }) |guest| {
        var g = host(false);
        g.net.live = true;
        if (guest) {
            g.role = 2;
            g.player = 1;
            g.net.mode = .guest;
        }
        g.drag = true;
        g.aim = d.X;
        g.power = 0.5;
        g.strike = d.X * d.s(r.radius);
        const pad = @import("controls.zig").cancelZone(&g);
        online.update(&g, .{ .dt = 0.016, .x = pad.x, .y = pad.y, .keys = 0, .down = 1, .pressed = 0, .released = 0, .cancel = 0 });
        try expect(g.drag and g.controls.cancelled and g.strike[0] == r.radius);
        const preview = if (guest) f.outgoing.? else online.snapshot(&g, null).gesture;
        try expect(preview.power == 0 and preview.release == 0 and preview.dx == 0 and preview.dz == 0 and preview.ox == 0 and preview.oz == 0);
        if (!guest) {
            // The authority also carries other players' previews and the
            // release contact when the shot changes phase.
            g.drag = false;
            g.controls.cancelled = false;
            g.player = 1;
            g.power = 0.6;
            try expect(online.snapshot(&g, null).gesture.ox == r.radius);
            g.enter(.rolling);
            try expect(online.snapshot(&g, null).gesture.ox == r.radius);
        }
    }
}

test "LAN hosts a single East layout and accepts both current and legacy invitations" {
    var menu = r.Game{ .phase = .welcome, .inn = .{ .mode = .lan } };
    r.update(&menu, tap(ui.lanGame));
    try expect(menu.nextTable == 2 and menu.choice == 0);
    r.update(&menu, tap(ui.layout));
    try expect(menu.nextTable == 2);
    try expect(@import("inn.zig").nextChoice(menu.nextTable, .map, .lan) == null);
    r.update(&menu, tap(ui.lanGame));
    try expect(menu.nextTable == 0);
    r.update(&menu, tap(ui.layout));
    try expect(menu.nextTable == 1);
    for (2..4) |key| {
        f = .{ .welcome = @intCast(key * 256 + 2) };
        var g = r.Game{ .phase = .choose, .inn = .{ .mode = .lan }, .net = .{ .mode = .joining }, .joining = true };
        var input = std.mem.zeroes(d.Input);
        input.dt = 0.016;
        online.update(&g, input);
        try expect(g.phase == .wait and g.tableKey() == key and g.role == 2);
        f.welcome = 2;
        online.update(&g, input);
        try expect(!g.net.canStartShort and !g.net.live and !g.mahjong.acted);
        const ping = f.outgoing.?;
        try expect(ping.role == 2 and ping.table == key and ping.phase == 'H' and f.opens == 0);
    }
}

fn eastPacket(key: u8, role: u8, serial: u32, phase: u8) [east.bytes]u8 {
    var b: [east.bytes]u8 = @splat(0);
    @memcpy(b[0..3], "MJ\x01");
    b[3] = key;
    std.mem.writeInt(u32, b[4..8], serial, .little);
    b[8] = phase;
    b[20] = role;
    b[72 + role - 1] = 1;
    @memset(b[85..103], 255);
    @memset(b[112..240], 255);
    b[288] = 'd';
    b[289] = 0;
    return b;
}

test "ranked awaiting_snapshot times out at 120s for both Crest and Riichi and early receipt never pauses Crest" {
    // Crest awaiting_snapshot 120s timeout (including when server progress is paused).
    for ([_]c_int{ 0, 1 }) |progress| {
        var g = start();
        f.status = 5;
        step(&g, 0.016, 0);
        try expect(g.net.rejoin == .awaiting_snapshot);
        f.progress = progress;
        step(&g, 60, 0);
        try expect(g.net.rejoin == .awaiting_snapshot and g.net.matchID == f.match);
        step(&g, 60, 0);
        try expect(g.net.matchID == 0 and f.closes == 1 and g.net.errorHint == .disconnected and g.phase == .welcome);
    }

    // Crest early 'T' receipt (.received == 2) arriving before .finish does not set paused.
    {
        var g = start();
        f.status = 5;
        step(&g, 0.016, 0);
        sendBoard(&g, .aim);
        step(&g, 0.016, 0);
        try expect(g.net.live and !g.net.paused and g.net.elapsed == 0);
        f.progress = 2;
        step(&g, 0.016, 0);
        try expect(!g.net.paused);
        f.progress = 1;
        step(&g, 0.016, 0);
        try expect(g.net.paused);
        f.progress = 2;
        step(&g, 0.016, 0);
        try expect(!g.net.paused);
        f.progress = -1;
        step(&g, 0.016, 0);
        try expect(g.net.paused);
    }

    // Riichi awaiting_snapshot 120s timeout and reset on live MJ1 snapshot.
    {
        f = .{ .key = 2, .status = 6 };
        var g = r.Game{};
        online.restoreSeat(&g, f.match, 2, 3);
        try expect(g.awaitingBoard());
        step(&g, 0.016, 0); // backoff -> connecting
        step(&g, 0.016, 0); // connecting -> awaiting_snapshot
        try expect(g.net.rejoin == .awaiting_snapshot);
        step(&g, 50, 0);
        try expect(g.net.rejoin == .awaiting_snapshot and g.net.elapsed > 50);
        f.eastFrame = eastPacket(2, 3, 1, 'd');
        step(&g, 0.016, 0);
        try expect(g.net.live and !g.net.paused and g.net.rejoin == .none and g.net.elapsed == 0);

        // Second drop that stalls in awaiting_snapshot for 120s disconnects cleanly.
        f.readStatus = -1;
        step(&g, 0.016, 0);
        try expect(g.net.rejoin == .backoff);
        f.readStatus = 0;
        step(&g, 0.016, 0); // backoff -> connecting
        step(&g, 0.016, 0); // connecting -> awaiting_snapshot
        try expect(g.net.rejoin == .awaiting_snapshot);
        step(&g, 120, 0);
        try expect(g.net.matchID == 0 and f.closes == 1 and g.net.errorHint == .disconnected and g.phase == .returning);
    }
}

test "riichi Esc cancels selection or riichi declaration first and recap blocks invisible back and mute clicks" {
    f = .{};
    var g = r.Game{
        .phase = .aim,
        .role = 1,
        .variant = 2,
        .inn = .{ .mode = .online },
        .net = .{ .mode = .guest, .locked = true, .live = true, .links = r.fullMask, .waiting = r.fullMask },
    };
    g.mahjong.phase = 'd';
    g.mahjong.serial = 4;
    g.mahjong.selected = 2;
    g.mahjong.declaring = true;

    // First Esc cancels selection & declaration without leaving Casual Riichi.
    step(&g, 0.016, 1);
    try expect(g.phase == .aim and g.mahjong.selected == null and !g.mahjong.declaring and f.closes == 0);

    // Right-click / cancel clears selection without leaving.
    g.mahjong.selected = 1;
    var cancel = std.mem.zeroes(d.Input);
    cancel.dt = 0.016;
    cancel.cancel = 1;
    online.update(&g, cancel);
    try expect(g.phase == .aim and g.mahjong.selected == null and f.closes == 0);

    // Recap hides header back/mute so clicks on those coordinates do nothing.
    g.mahjong.recap = 2.0;
    online.update(&g, tap(ui.back));
    try expect(g.phase == .aim and f.closes == 0);
    online.update(&g, tap(ui.mute));
    try expect(!g.muted and g.phase == .aim);
    g.mahjong.recap = 0;

    // Esc with nothing selected leaves Casual Riichi.
    step(&g, 0.016, 1);
    try expect(g.phase == .returning and f.closes == 1);
}

test "scene casual riichi seats 2-4 reframe lobby camera without whipping across the table" {
    const camera = @import("camera.zig");
    const inn = @import("inn.zig");
    var frame: d.Frame = undefined;
    defer d.scene = .{};
    for (inn.desks[0].chairs()) |chair| for (0..r.maxPlayers) |seat| {
        f = .{ .status = 2, .key = 2, .match = 0 };
        var g = r.Game{ .phase = .wait, .choice = 2, .inn = .{ .mode = .online, .seat = chair, .sit = 1 } };
        step(&g, 1.0, 0);
        camera.update(&g, &frame, 0);
        const old = r.stage(&g);
        const eye = old.at(d.scene.eye);
        const front = d.norm(old.dir(d.scene.front));
        const zoom = d.scene.focal;

        f.status = @intCast(seat + 4);
        step(&g, 0, 0);
        try expect(g.phase == .aim and g.role == seat + 1 and g.camera.fromRange != null);
        for ([_]f32{ 0, 0.26, 0.52 }) |t| {
            g.time = t;
            camera.update(&g, &frame, 0);
            const new = r.stage(&g);
            const gap = new.at(d.scene.eye) - eye;
            try expect(d.dot(gap, gap) < 0.0001);
            try expect(d.dot(front, d.norm(new.dir(d.scene.front))) > 0.9999);
            try expect(@abs(zoom - d.scene.focal) < 0.0001);
        }
    };
}

test "LAN riichi host leave closes sockets immediately, notifies peers, and nextTable survives online Crest" {
    // Host leaves mid-game -> sends MJ0 notice and closes sockets immediately (no net_drain).
    f = .{};
    var dealer = r.Game{
        .phase = .aim,
        .role = 1,
        .variant = 2,
        .inn = .{ .mode = .lan },
        .net = .{ .mode = .host, .locked = true, .live = true, .links = r.fullMask, .waiting = r.fullMask },
    };
    dealer.mahjong.phase = 'd';
    step(&dealer, 0.016, 1);
    try expect(dealer.phase == .returning and f.netCloses == 1 and f.netDrains == 0 and f.sentEastCount == 3);
    const hostNotice = f.sentEast.?;
    try expect(hostNotice[0] == 'M' and hostNotice[1] == 'J' and hostNotice[2] == 0 and hostNotice[21] == 0 and hostNotice[22] == 0);
    // Returning walk does not drain closed LAN Riichi sockets.
    step(&dealer, 0.5, 0);
    try expect(f.netDrains == 0);

    // Locked guest drop sends departing seat notice to surviving peers and closes immediately.
    f = .{ .welcome = 2, .peerStatus = .{ 0, -1, 4 } };
    var hostDrop = r.Game{
        .phase = .aim,
        .role = 1,
        .variant = 2,
        .inn = .{ .mode = .lan },
        .net = .{ .mode = .host, .locked = true, .live = true, .links = r.fullMask, .waiting = r.fullMask },
    };
    hostDrop.mahjong.phase = 'd';
    step(&hostDrop, 0.016, 0);
    try expect(hostDrop.phase == .returning and hostDrop.net.errorHint == .raven_left and f.netCloses == 1 and f.netDrains == 0 and f.sentEastCount == 2);
    const peerNotice = f.sentEast.?;
    try expect(peerNotice[20] == 4 and peerNotice[21] == 0 and peerNotice[22] == 2);

    // Surviving guest reads peer departure notice and shows Raven left (not host left).
    f = .{ .welcome = -1, .eastFrame = peerNotice };
    var guestPeer = r.Game{
        .phase = .aim,
        .role = 4,
        .variant = 2,
        .inn = .{ .mode = .lan },
        .net = .{ .mode = .guest, .locked = true, .live = true, .links = r.fullMask, .waiting = r.fullMask },
    };
    step(&guestPeer, 0.016, 0);
    try expect(guestPeer.phase == .returning and guestPeer.net.errorHint == .raven_left and f.netCloses == 1);

    // Preserve user's LAN Riichi nextTable (2/3) across reset, restart, enqueue and restoreSeat.
    for ([_]usize{ 2, 3 }) |lanChoice| {
        var g = r.Game{ .nextTable = lanChoice, .inn = .{ .mode = .online } };
        g.reset(0);
        try expect(g.nextTable == lanChoice);
        f = .{ .status = 4, .key = 1, .match = 0 };
        g.phase = .wait;
        g.choice = 1;
        step(&g, 0.016, 0);
        try expect(g.nextTable == lanChoice and g.table == 1);
        g.restart();
        try expect(g.nextTable == lanChoice);
        online.restoreSeat(&g, 99, 1, 2);
        try expect(g.nextTable == lanChoice);
    }
}

test "effects.step keeps online contacts, drop audio and trail active while Help is open" {
    const effects = @import("effects.zig");
    f = .{};
    var g = r.Game{ .phase = .rolling, .help = true };
    const pose0 = d.Pose{ .x = 0, .y = 0.1, .z = 0, .qx = 0, .qy = 0, .qz = 0, .qw = 1, .speed = 8 };
    const pose1 = d.Pose{ .x = 1, .y = 0.1, .z = 0, .qx = 0, .qy = 0, .qz = 0, .qw = 1, .speed = 8 };
    for (&g.bodies, 0..) |*b, i| {
        b.* = .{ .id = @intCast(i + 1), .kind = if (i == r.coinStart) .coin else .crest, .dim = d.X, .pose = pose0, .alive = true };
    }
    const poses0: [r.bodyCount]d.Pose = @splat(pose0);
    g.time = 0;
    g.net.motion.record(&g, &poses0, &.{}, false);

    g.time = 0.05;
    g.lost = r.coinStart;
    g.drop = 1.35;
    g.bodies[r.coinStart].alive = false;
    const poses1: [r.bodyCount]d.Pose = @splat(pose1);
    const hit = [_]d.Hit{.{ .x = 0.5, .speed = 4, .a = 1, .b = r.coinStart + 1 }};
    g.net.motion.record(&g, &poses1, &hit, true);

    const first = g.net.motion.present(&g, 0.025).?;
    effects.step(&g, first.elapsed, first);
    first.restore(&g);
    try expect(g.effects.length == 1 and g.effects.cursor == 0 and f.sounds[4] == 0 and f.sounds[2] == 0);

    const second = g.net.motion.present(&g, 0.035).?;
    effects.step(&g, second.elapsed, second);
    second.restore(&g);
    try expect(g.effects.length == 2 and g.effects.cursor == 1 and g.effects.pulse[0] > 0);
    try expect(f.sounds[4] == 1 and f.sounds[2] == 1);
}

test "leaving practice during setting preserves the serving attendant and board state for returning" {
    f = .{};
    var lobby = r.Game{ .phase = .wait, .inn = .{ .mode = .online } };
    var range = @import("warmup.zig").Range{};
    var input = std.mem.zeroes(d.Input);
    input.dt = 0.016;
    _ = range.update(&lobby, input);
    try expect(range.active and range.board.phase == .setting);
    input.dt = 0.85;
    _ = range.update(&lobby, input);
    const serviceTime = range.board.time;
    try expect(range.board.phase == .setting and serviceTime > 0.8);

    const leaving = range.update(&lobby, tap(ui.back));
    try expect(leaving == &lobby and !range.active and lobby.phase == .returning);
    try expect(lobby.leftFrom == .setting and @abs(lobby.leftAt - serviceTime) < 0.0001);
    try expect(lobby.training and lobby.placed == (@as(u32, 1) << @intCast(lobby.localPlayer())) and lobby.n == r.bodyCount);
}
