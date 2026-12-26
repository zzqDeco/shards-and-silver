const Notice = @import("i18n.zig").Notice;
const catalog = @import("table_catalog.zig");
const east = @import("riichi.zig");
extern fn relay_table() u32;
const ui = @import("ui.zig");
// Protocol 11. Each client animates its own walk and setup. Ranked physics runs
// on the referee. Casual and LAN physics run on the host. LAN streams and relay connections each own a fixed seat.
const d = @import("draw.zig");
const r = @import("rules.zig");
const controls = @import("controls.zig");
const wire = @import("wire.zig");
extern fn account_logout() void;
extern fn account_resume(layout: *u32, role: *u32) u64;
extern fn relay_configured() c_int;
extern fn relay_open(layout: u32, op: u32, reference: u64) void;
extern fn relay_match() u64;
const Progress = enum(c_int) { closed = -1, active, paused, received };
extern fn relay_progress(receipt: *[6]u32) Progress;
extern fn relay_status() c_int;
extern fn relay_read(slot: c_int, p: *anyopaque, n: u32) c_int;
extern fn relay_write(p: *const anyopaque, n: u32) void;
extern fn relay_close() void;
extern fn net_browse(codes: [*]u32, capacity: c_int) c_int;
extern fn net_open(server: c_int, code: u32, court: u8) c_int;
extern fn net_accept() c_int;
extern fn net_status(slot: c_int) c_int;
extern fn net_read(slot: c_int, p: *anyopaque, n: u32) c_int;
extern fn net_write(slot: c_int, p: *const anyopaque, n: u32, final: c_int) void;
extern fn net_drop(slot: c_int) void;
extern fn net_promote(from: c_int, to: c_int) c_int;
extern fn net_drain() void;
extern fn net_lock() c_int;
extern fn net_close() void;
extern fn body_spin(id: c_int) f32;
extern fn printf([*:0]const u8, ...) c_int;

pub const Mode = enum(u8) { solo = 0, entering = 2, joining = 3, host = 4, guest = 5, failed = 6 };
pub var backgrounding = false;
fn silentSound(_: c_int, _: f32) void {}
pub fn configured() bool {
    return relay_configured() != 0;
}
pub const State = struct {
    offer: u64 = 0,
    matchID: u64 = 0,
    // LP before/after, placements, forfeited seats, token prize, detailed receipt.
    receipt: [6]u32 = @splat(0),
    receivedReceipt: bool = false,
    receiptClosed: bool = false,
    paused: bool = false,
    rejoin: enum { none, backoff, connecting, awaiting_snapshot } = .none,
    retry: f32 = 0,
    backoff: f32 = 0.5,
    elapsed: f32 = 0,
    queue: enum { off, connecting, waiting, unavailable } = .off,
    mode: Mode = .solo,
    digits: [9]u8 = @splat(' '),
    discoveryFailed: bool = false,
    editing: ?usize = null,
    offset: usize = 0,
    found: [32]u32 = @splat(0),
    foundCount: usize = 0,
    selected: ?u32 = null,
    errorHint: ?Notice = null,
    connected: usize = 0,
    ready: usize = 0,
    canStartShort: bool = false,
    live: bool = false,

    length: usize = 0,
    pending: ?Move = null,
    launchSpin: f32 = 0,
    // Each bit is one seat. Repeated ready messages cannot add extra people.
    links: u32 = 0,
    waiting: u32 = 0,
    seated: u32 = 0,
    locked: bool = false,
    lastAction: ?Move = null,
    heartbeat: f32 = 0,
    nextPose: f32 = 0,
    motion: @import("motion.zig").Playback = .{},
    sentPhase: r.State = .opening,
    sentLinks: u32 = 0,
    sentLive: bool = false,
    hits: [8]d.Hit = @splat(.{}),
    hitCount: usize = 0,
    pub fn visibleTables(self: *const State) []const u32 {
        return self.found[self.offset..@min(self.offset + 4, self.foundCount)];
    }

    fn poseDue(self: *State, dt: f32, phase: r.State, online: bool, impact: bool) bool {
        if (self.links == 1) return false;
        const interval: f32 = if (online) 1.0 / 18.0 else 1.0 / 30.0;
        const event = self.live != self.sentLive or phase != self.sentPhase or
            self.links != self.sentLinks or (!online and impact);
        self.nextPose -= dt;
        if (!event and self.nextPose > 0) return false;
        // Keep fractional frame time, without a catch-up burst after a stall.
        self.nextPose = if (event or self.nextPose <= -interval) interval else self.nextPose + interval;
        self.sentLive = self.live;
        self.sentPhase = phase;
        self.sentLinks = self.links;
        return true;
    }
};
fn departure(g: *const r.Game, seat: u32) ?Notice {
    if (g.phase == .finish) return null;
    return switch (seat) {
        0 => .host_left,
        1 => .hawk_left,
        2 => .raven_left,
        3 => .wolf_left,
        else => .disconnected,
    };
}

fn room(g: *r.Game) void {
    g.net.connected = @popCount(g.net.links);
    g.net.ready = @popCount(g.net.waiting);
    g.net.canStartShort = !g.riichi() and !g.net.locked and g.net.links == g.net.waiting and (g.net.links == 3 or g.net.links == 7);
}
fn leave(g: *r.Game, hint: ?Notice) void {
    if (r.tracing() and g.riichi()) _ = printf("East leave at phase=%d reason=%d\n", @as(c_int, @backingInt(g.phase)), if (hint) |h| @as(c_int, @backingInt(h)) else @as(c_int, -1));
    if (g.phase == .choose and g.joining and hint != null) {
        net_close();
        g.net = .{ .mode = .entering, .length = g.net.length, .digits = g.net.digits, .errorHint = hint };
        return;
    }
    const eastLanHost = g.riichi() and g.inn.mode == .lan and g.net.mode == .host;
    if (eastLanHost) east_close();
    const noBoard = g.net.rejoin != .none and !g.net.live;
    if (g.inn.mode == .online) relay_close() else if (g.net.mode == .host and !eastLanHost) net_drain() else net_close();
    g.net = .{ .errorHint = hint, .mode = if (hint == null) .solo else .failed };
    if (g.phase != .returning) g.enter(if (g.phase == .choose) .welcome else .returning);
    // No real board was shown during a cold reconnect. Don't animate leaving one.
    if (noBoard) g.enter(.welcome);
}

fn eastLeave(g: *r.Game, seat: u32) void {
    if (g.phase != .finish) {
        var notice: [east.bytes]u8 = @splat(0);
        @memcpy(notice[0..3], "MJ\x00");
        notice[3] = @intCast(g.tableKey());
        notice[22] = @intCast(seat);
        for (1..r.maxPlayers) |other| {
            if (other == seat or g.net.links & (@as(u32, 1) << @intCast(other)) == 0) continue;
            notice[20] = @intCast(other + 1);
            net_write(@intCast(other - 1), &notice, notice.len, 1);
        }
    }
    leave(g, if (seat == 0) null else departure(g, seat));
}

pub const Move = extern struct {
    // Assigned by the host, echoed by the client to retire queued commands
    // from a previous seating position. This never grants a client a seat.
    role: u32,
    table: u32,
    phase: u32,
    serial: u32,
    round: u32,
    dx: f32 = 0,
    dz: f32 = 0,
    ox: f32 = 0,
    oz: f32 = 0,
    power: f32 = 0,
    release: u32 = 0,

    fn capture(g: *const r.Game, release: bool) Move {
        var m = Move{
            .role = g.role,
            .table = @intCast(g.table),
            .phase = @intCast(@backingInt(g.phase)),
            .serial = @intCast(g.totalShots),
            .round = @intCast(g.round),
        };
        // Guests send their own turns. The host also relays other players'
        // previews and carries the launch contact into the rolling phase.
        if (g.net.mode == .guest and (g.phase != .aim or g.player != g.localPlayer())) return m;
        // Zero power clears either side's preview, even while a finger is down.
        if (g.phase == .aim and g.power == 0) return m;
        m.dx = g.aim[0];
        m.dz = g.aim[2];
        m.ox = g.strike[0];
        m.oz = g.strike[2];
        m.power = g.power;
        m.release = @intFromBool(release);
        return m;
    }
    pub fn valid(m: Move) bool {
        switch (m.phase) {
            @backingInt(r.State.walk)...@backingInt(r.State.finish), @backingInt(r.State.wait), @backingInt(r.State.setting) => {},
            else => return false,
        }
        if (m.table >= r.maps.len or m.round > 2 or m.serial > 9 * r.maxPlayers) return false;
        const length2 = m.dx * m.dx + m.dz * m.dz;
        if (m.release == 1 and (m.phase != @backingInt(r.State.aim) or length2 < 0.99 or m.power < 0.04)) return false;
        const radius2 = m.ox * m.ox + m.oz * m.oz;
        if (m.release == 1 and @abs(radius2 - r.radius * r.radius) > 0.000001) return false;
        return m.release <= 1 and length2 <= 1.01 and m.power >= 0 and m.power <= 1 and
            radius2 <= r.radius * r.radius + 0.000001;
    }
    pub fn apply(m: Move, g: *r.Game) void {
        g.power = m.power;
        g.aim = d.v(m.dx, 0, m.dz);
        g.strike = d.v(m.ox, 0, m.oz);
    }
};
pub const Snapshot = extern struct {
    players: u32,
    connected_mask: u32,
    ready_mask: u32,
    player: u32,
    placed: u32,
    gesture: Move,
    scores: [r.maxPlayers]u32,
    shots: [r.maxPlayers]u32,
    awards: [r.coinValues.len]i32,
    alive: u32,
    time: f32,
    hit: f32,
    drop: f32,
    lost: u32,
    poses: [r.bodyCount]d.Pose,
    velocity: [3]f32,
    focus: [3]f32,
    spin: f32,
    count: u32,
    contacts: [8]d.Hit,

    fn place(p: *const Snapshot, g: *r.Game) void {
        for (&g.bodies, p.poses, 0..) |*b, pose, i| {
            b.pose = pose;
            b.alive = p.alive & (@as(u32, 1) << @intCast(i)) != 0;
        }
    }

    fn valid(p: *const Snapshot) bool {
        const role = p.gesture.role;
        if (role < 1 or p.players < role or p.players > r.maxPlayers or !p.gesture.valid()) return false;
        const ours = 1 | (@as(u32, 1) << @intCast(role - 1));
        if (p.connected_mask > r.fullMask or p.connected_mask & ours != ours or p.ready_mask & ~p.connected_mask != 0) return false;
        const state: r.State = @fromBackingInt(@intCast(p.gesture.phase));
        if (state == .walk or state == .wait) return true;
        if (p.connected_mask != p.ready_mask or p.ready_mask != (@as(u32, 1) << @intCast(p.players)) - 1) return false;
        for (p.poses) |a| {
            if (!(@abs(a.x) < 100 and @abs(a.y) < 100 and @abs(a.z) < 100 and
                @abs(a.qx) <= 1.01 and @abs(a.qy) <= 1.01 and @abs(a.qz) <= 1.01 and @abs(a.qw) <= 1.01 and
                @abs(a.vx) < 100 and @abs(a.vy) < 100 and @abs(a.vz) < 100 and a.speed >= 0 and a.speed < 100)) return false;
        }
        if (state == .arrive or state == .setting) return true;
        if (p.player >= p.players or p.placed != p.ready_mask or p.lost >= r.tokenCount or p.count > p.contacts.len) return false;
        if (state == .rolling and p.gesture.serial == 0) return false;
        if (!(p.time >= 0 and p.time < 1e7 and
            @abs(p.hit) <= 1 and @abs(p.drop) < 2 and @abs(p.spin) < 1000)) return false;
        for (p.awards) |owner| if (owner < -1 or owner >= p.players) return false;
        for (0..r.maxPlayers) |i| {
            if (p.scores[i] > 18 or p.shots[i] > 3) return false;
        }
        for (0..3) |i| {
            if (!(@abs(p.velocity[i]) < 100 and @abs(p.focus[i]) < 100)) return false;
        }
        for (p.contacts[0..p.count]) |h| {
            if (h.a < 0 or h.a > p.poses.len or h.b < 0 or h.b > p.poses.len) return false;
            if (!(h.speed >= 0 and h.speed < 200 and @abs(h.x) < 100 and @abs(h.y) < 100 and @abs(h.z) < 100 and
                @abs(h.nx) <= 1.01 and @abs(h.ny) <= 1.01 and @abs(h.nz) <= 1.01)) return false;
        }
        return true;
    }
};

comptime {
    // server/room.go routes snapshots by their embedded recipient.
    if (@sizeOf(Move) != wire.moveBytes or @sizeOf(Snapshot) != wire.snapshotBytes or @offsetOf(Snapshot, "gesture") != wire.roleOffset)
        @compileError("Update the relay protocol before changing the wire format");
}

fn write(g: *const r.Game, slot: c_int, bytes: *const anyopaque, n: u32, final: bool) void {
    if (g.inn.mode == .online) relay_write(bytes, n) else net_write(slot, bytes, n, @intFromBool(final));
}
fn read(g: *const r.Game, slot: c_int, bytes: *anyopaque, n: u32) c_int {
    return if (g.inn.mode == .online) relay_read(slot, bytes, n) else net_read(slot, bytes, n);
}

pub fn snapshot(g: *const r.Game, departing: ?u32) Snapshot {
    var p: Snapshot = undefined;
    @memset(@as([*]u8, @ptrCast(&p))[0..@sizeOf(Snapshot)], 0);
    p.players = @intCast(g.players);
    p.connected_mask = g.net.links;
    p.ready_mask = g.net.waiting;
    p.gesture = .capture(g, false);
    if (departing) |seat| {
        p.gesture.phase = @backingInt(r.State.returning);
        p.player = seat;
    } else if (g.net.locked and !g.net.live) {
        // Keep showing setup to slower peers even after the host reaches aim.
        if (g.phase == .aim) p.gesture.phase = @backingInt(r.State.setting);
    } else if (g.net.live) {
        p.player = @intCast(g.player);
        p.placed = g.placed;
        p.time = g.time;
        p.hit = g.hit;
        p.drop = g.drop;
        p.lost = @intCast(g.lost);
        p.velocity = g.shotVelocity;
        p.focus = g.focus;
        p.spin = g.net.launchSpin;
        p.count = @intCast(g.net.hitCount);
        @memcpy(p.contacts[0..p.count], g.net.hits[0..p.count]);
        for (0..r.maxPlayers) |i| {
            p.scores[i] = g.scores[i];
            p.shots[i] = g.shots[i];
        }
        p.awards = g.awarded;
    }
    // All entrances and rematches end at the host’s actual poses.
    if (g.net.locked) {
        for (g.bodies, 0..) |b, i| {
            p.poses[i] = b.pose;
            if (b.alive) p.alive |= @as(u32, 1) << @intCast(i);
        }
    }
    return p;
}
fn share(g: *const r.Game, departing: ?u32) void {
    var p = snapshot(g, departing);
    for (0..r.maxPlayers - 1) |i| {
        if (g.net.links & (@as(u32, 2) << @intCast(i)) == 0) continue;
        p.gesture.role = @intCast(i + 2);
        write(g, @intCast(i), &p, @sizeOf(Snapshot), departing != null);
    }
}

fn sync(g: *r.Game, p: *const Snapshot, state: r.State) void {
    const m = p.gesture;
    if (g.round != m.round) {
        g.round = m.round;
        // The snapshot below owns the cup mask, poses and empty seats.
        g.prepare();
    }
    const changed = g.phase != state or g.totalShots != m.serial;
    if (changed) {
        g.enter(state);
        g.net.pending = null;
        if (state == .rolling) {
            r.sound(1, 0.44 + @sqrt(d.dot(p.velocity, p.velocity)) * 0.041);
            if (r.tracing() and p.player == g.localPlayer()) _ = printf("LAN guest confirmed serial=%d strike=%.4f,%.4f spin=%.4f role=%d\n", m.serial - 1, @as(f64, m.ox), @as(f64, m.oz), @as(f64, p.spin), @as(c_int, g.role));
        }
        if (state == .aim) r.sound(0, 0.26);
        if (state == .settle or state == .finish) r.sound(5, 0.66);
        if (r.tracing() and state == .finish) _ = printf("LAN guest final=%d/%d/%d/%d shots=%d\n", p.scores[0], p.scores[1], p.scores[2], p.scores[3], m.serial);
    }
    g.player = p.player;
    g.placed = p.placed;
    g.time = p.time;
    g.totalShots = m.serial;
    // Old echoes never steer this client's current pull.
    if (state != .aim or g.player != g.localPlayer()) m.apply(g);
    g.shotVelocity = p.velocity;
    g.focus = p.focus;
    g.hit = p.hit;
    for (p.contacts[0..p.count]) |h| {
        if (g.contactCount == g.contacts.len) break;
        g.contacts[g.contactCount] = h;
        g.contactCount += 1;
    }
    const buffered = state == .rolling and g.inn.mode == .online;
    const dropped = p.drop > 0 and (p.drop > g.drop or p.lost != g.lost);
    if (!buffered and (dropped or (changed and p.drop > 0 and g.net.motion.pendingDrop()))) r.sound(4, 0.55);
    g.drop = p.drop;
    g.lost = p.lost;
    for (0..r.maxPlayers) |i| {
        g.scores[i] = @intCast(p.scores[i]);
        g.shots[i] = @intCast(p.shots[i]);
    }
    g.gains = @splat(0);
    g.awarded = p.awards;
    for (g.awarded, r.coinValues) |owner, amount| {
        if (owner >= 0) g.gains[@intCast(owner)] += amount;
    }
    p.place(g);
    const pawn = p.poses[p.player];
    g.velocity = if (state == .rolling and p.time == 0) g.shotVelocity else d.v(pawn.vx, pawn.vy, pawn.vz);
    if (changed) g.net.motion.count = 0;
    if (buffered) g.net.motion.record(g, &p.poses, p.contacts[0..p.count], dropped);
    if (r.tracing() and changed and state == .settle) {
        _ = printf(
            "LAN guest round %d shots=%d/%d/%d/%d awards=%d,%d,%d,%d totals=%d/%d/%d/%d nearest=%d,%d,%d,%d alive=%u\n",
            @as(c_int, @intCast(g.round + 1)),
            @as(c_int, g.shots[0]),
            @as(c_int, g.shots[1]),
            @as(c_int, g.shots[2]),
            @as(c_int, g.shots[3]),
            g.awarded[0],
            g.awarded[1],
            g.awarded[2],
            g.awarded[3],
            @as(c_int, g.scores[0]),
            @as(c_int, g.scores[1]),
            @as(c_int, g.scores[2]),
            @as(c_int, g.scores[3]),
            g.nearest(0),
            g.nearest(1),
            g.nearest(2),
            g.nearest(3),
            p.alive & r.fullMask,
        );
    }
}

// While waiting for the other entrances, only the menu is active. During a
// live turn the guest also owns a local camera and the physical gesture.
fn localInput(g: *r.Game, in: d.Input) void {
    g.clock += in.dt;
    if (r.toolbar(g, in) or controls.cancelRequested(g, in)) return;
    if (!g.rankedActive() and (in.keys & 1 != 0 or (in.pressed != 0 and (if (g.phase == .finish) ui.leave.hot(in) else ui.back.hot(in))))) {
        g.enter(.returning);
        r.sound(0, 0.55);
        return;
    }
    if (g.net.live and g.net.pending == null and g.phase == .aim and g.player == g.localPlayer() and controls.update(g, in)) {
        g.net.pending = .capture(g, true);
    }
}
// A cold start waits for restored or manual sign-in. Only the authenticated response
// can supply an active seat. Never re-queue, replay a gesture or spend twice.
pub fn resumeSignedIn(g: *r.Game) void {
    var table: u32 = 0;
    var role: u32 = 0;
    const id = account_resume(&table, &role);
    if (id == 0 or role == 0 or role > r.maxPlayers or !catalog.ranked(table)) return;
    restoreSeat(g, id, table, @intCast(role));
}

pub fn restoreSeat(g: *r.Game, id: u64, table: usize, role: u8) void {
    if (id == 0 or role == 0 or role > r.maxPlayers or !catalog.ranked(table)) return;
    const inn = @import("inn.zig");
    const seat = inn.desks[0].chairs()[0];
    const nextTable = g.nextTable;
    g.* = g.resetPreserving();
    g.inn = .{ .mode = .online, .ranked = true, .seat = seat, .pos = d.v(seat.pos[0] + 1.45, inn.entrance[1], seat.pos[2] + 0.4), .yaw = seat.yaw, .sit = 1 };
    g.variant = table;
    g.table = if (g.riichi()) 0 else catalog.builtinKey(table).?;
    g.nextTable = if (nextTable < 2 and !g.riichi()) 1 - g.table else nextTable;
    g.role = role;
    g.net = .{ .matchID = id, .mode = .guest, .links = r.fullMask, .waiting = r.fullMask, .locked = true, .paused = true, .rejoin = .backoff };
    if (g.riichi()) {
        g.players = r.maxPlayers;
        g.placed = r.fullMask;
    } else g.prepare();
    g.enter(.aim);
    @import("camera.zig").seed(g);
}

fn pauseSeat(g: *r.Game) void {
    // A committed move belongs to the server. Resume from the next snapshot.
    g.net.pending = null;
    g.net.lastAction = null;
    g.net.heartbeat = 0;
    if (!g.riichi() and g.phase == .aim and g.player == g.localPlayer()) controls.cancel(g);
    g.net.paused = true;
}

fn interrupted(g: *r.Game) void {
    if (g.net.rejoin != .none) {
        g.net.retry = g.net.backoff;
        g.net.backoff = @min(8, 2 * g.net.backoff);
    }
    pauseSeat(g);
    g.net.rejoin = .backoff;
}

fn pausedInput(g: *r.Game, in: d.Input) void {
    g.clock += in.dt;
    _ = r.toolbar(g, in);
}

// Only a failed attempt arms the retry timer. The native transport bounds
// each handshake separately, including the one after a token refresh.
fn reconnect(g: *r.Game, in: d.Input) void {
    g.net.elapsed += in.dt;
    if (g.net.elapsed >= 120) return leave(g, .disconnected);
    if (g.net.rejoin == .backoff) {
        g.net.retry -= in.dt;
        if (g.net.retry <= 0) {
            relay_open(@intCast(g.tableKey()), 'U', g.net.matchID);
            g.net.rejoin = .connecting;
        }
        return;
    }
    const status = relay_status();
    if (status == 0) return;
    if (status == -1) return interrupted(g);
    if (status < 0 or status != g.role + 3 or relay_match() != g.net.matchID or relay_table() != g.tableKey()) return leave(g, .disconnected);
    g.net.rejoin = .awaiting_snapshot;
    if (r.tracing()) _ = printf("Ranked rejoined original seat=%u\n", @as(c_uint, g.role));
}

fn pollReceipt(g: *r.Game) void {
    if (g.net.receivedReceipt or g.net.receiptClosed) return;
    switch (relay_progress(&g.net.receipt)) {
        .closed => g.net.receiptClosed = true,
        .received => {
            g.net.receivedReceipt = true;
            g.inn.profile.rank = .{ .lp = g.net.receipt[1], .played = g.net.receipt[2] };
            if (r.tracing()) _ = printf("Ranked result before=%u after=%u played=%u\n", g.net.receipt[0], g.net.receipt[1], g.net.receipt[2]);
        },
        .active, .paused => {},
    }
}
// The dealer runs only on the LAN host. Each socket carries one private
// 512-byte view and accepts only 44-byte commands for its assigned seat.
extern fn east_deal(key: u8) void;
extern fn east_close() void;
extern fn east_apply(seat: u8, move: *const [wire.moveBytes]u8) c_int;
extern fn east_poll(frames: *[r.maxPlayers][east.bytes]u8) c_int;

fn waitEast(g: *r.Game, key: usize, role: u8) void {
    g.role = role;
    g.variant = key;
    g.mahjong = .{};
    g.net.links = 1;
    g.net.waiting = 1;
    room(g);
    g.enter(.wait);
    @import("camera.zig").seed(g);
}

fn beginEast(g: *r.Game) void {
    if (!g.inn.ranked) g.camera.fromRange = g.camera.previousView;
    g.players = r.maxPlayers;
    g.n = 0;
    g.placed = r.fullMask;
    g.net.locked = true;
    g.net.links = r.fullMask;
    g.net.waiting = r.fullMask;
    room(g);
    g.enter(.aim);
    r.sound(5, 0.42);
}

fn eastSeat(g: *r.Game, b: *const [east.bytes]u8) bool {
    if (!g.mahjong.accept(b, g.tableKey(), g.role)) return false;
    if (g.phase == .wait) beginEast(g);
    if (g.net.rejoin == .awaiting_snapshot) {
        g.mahjong.acted = false;
        g.mahjong.motion = .{};
        g.net.rejoin = .none;
        g.net.retry = 0;
        g.net.backoff = 0.5;
        g.net.elapsed = 0;
    }
    g.net.paused = false;
    g.net.live = true;
    g.player = g.mahjong.actor;
    if (g.mahjong.phase == 'e') {
        g.enter(.finish);
        g.camera.fromRange = null;
        if (g.net.matchID != 0) pollReceipt(g);
    }
    return true;
}

fn eastReceive(g: *r.Game, slot: c_int, bit: u32) bool {
    const role = net_status(slot);
    if (role <= 0) return role == 0;
    g.net.links |= bit;
    for (0..16) |_| {
        var cmd: [wire.moveBytes]u8 = undefined;
        const got = net_read(slot, &cmd, cmd.len);
        if (got <= 0) return got == 0;
        if (cmd[0] != role or cmd[4] != g.tableKey()) return false;
        if (cmd[8] == 'H') {
            g.net.waiting |= bit;
        } else if (!g.net.locked or east_apply(@intCast(role - 1), &cmd) == 0) return false;
    }
    return true;
}

fn eastHost(g: *r.Game, dt: f32) void {
    if (!g.net.locked and net_accept() < 0) return leave(g, .accept_failed);
    for (0..r.maxPlayers - 1) |i| {
        const bit = @as(u32, 2) << @intCast(i);
        if (!eastReceive(g, @intCast(i), bit)) {
            if (g.net.locked) return eastLeave(g, @intCast(i + 1));
            net_drop(@intCast(i));
            g.net.links &= ~bit;
            g.net.waiting &= ~bit;
        }
    }
    if (!g.net.locked) {
        room(g);
        if (g.net.waiting != r.fullMask or net_lock() == 0) {
            g.net.heartbeat -= dt;
            if (g.net.links == g.net.sentLinks and g.net.heartbeat > 0) return;
            g.net.sentLinks = g.net.links;
            g.net.heartbeat = 1;
            // MJ0 is a lobby only. No wall exists until all four acknowledge.
            var lobby: [east.bytes]u8 = @splat(0);
            @memcpy(lobby[0..2], "MJ");
            lobby[3] = @intCast(g.tableKey());
            lobby[21] = @intCast(g.net.links);
            for (1..r.maxPlayers) |seat| {
                if (g.net.links & (@as(u32, 1) << @intCast(seat)) == 0) continue;
                lobby[20] = @intCast(seat + 1);
                net_write(@intCast(seat - 1), &lobby, lobby.len, 0);
            }
            return;
        }
        east_deal(@intCast(g.tableKey()));
    }
    var views: [r.maxPlayers][east.bytes]u8 = undefined;
    if (east_poll(&views) == 0) return;
    if (!eastSeat(g, &views[0])) return leave(g, .invalid_table);
    for (1..r.maxPlayers) |seat| {
        net_write(@intCast(seat - 1), &views[seat], east.bytes, @intFromBool(g.phase == .finish));
    }
}

fn eastRead(g: *r.Game, dt: f32) void {
    const lan = g.inn.mode == .lan;
    while (true) {
        var b: [east.bytes]u8 = undefined;
        const status = read(g, 0, &b, b.len);
        if (status == 0) break;
        if (status == -1 and g.net.matchID != 0) return interrupted(g);
        if (status < 0) return leave(g, if (lan) .host_left else .disconnected);
        if (lan and b[0] == 'M' and b[1] == 'J' and b[2] == 0) {
            if (b[3] != g.tableKey() or b[20] != g.role) return leave(g, .invalid_table);
            if (b[21] == 0) {
                if (b[22] >= r.maxPlayers) return leave(g, .invalid_table);
                return leave(g, departure(g, b[22]));
            }
            if (g.phase != .wait) return leave(g, .invalid_table);
            const mask = b[21];
            if (mask > r.fullMask or mask & 1 == 0 or mask & (@as(u8, 1) << @intCast(g.role - 1)) == 0) return leave(g, .invalid_table);
            g.net.links = mask;
            room(g);
            continue;
        }
        if (!eastSeat(g, &b)) return leave(g, .invalid_table);
        if (g.phase == .finish) return;
    }
    if (lan and net_status(0) < 0) return leave(g, .host_left);
    // Even a connected player who has no legal calls can be silent longer
    // than the transport's idle limit. This never counts as a game action.
    if (lan) {
        g.net.heartbeat -= dt;
        if (g.net.heartbeat <= 0) {
            var ping: [wire.moveBytes]u8 = @splat(0);
            ping[0] = g.role;
            ping[4] = @intCast(g.tableKey());
            ping[8] = 'H';
            net_write(0, &ping, ping.len, 0);
            g.net.heartbeat = 1;
        }
    }
}

fn eastUpdate(g: *r.Game, in: d.Input) void {
    const ranked = g.net.matchID != 0;
    const dealer = g.inn.mode == .lan and g.net.mode == .host;
    const m = &g.mahjong;
    g.clock += in.dt;
    g.time += in.dt;
    const done = g.phase == .finish;
    const active = g.phase == .aim and g.net.live;
    const recap = active and m.recap > 0;
    const muted = if (recap or done) blk: {
        if (in.keys & 4 != 0) {
            g.muted = !g.muted;
            r.sound_mute(@intFromBool(g.muted));
        }
        break :blk false;
    } else r.toolbar(g, in);
    const canCancel = active and !recap and !g.net.paused and !m.acted and (m.selected != null or m.declaring);
    if (canCancel and (in.keys & 1 != 0 or in.cancel != 0)) {
        m.selected = null;
        m.declaring = false;
    } else if (!ranked or done) {
        const esc = in.keys & 1 != 0;
        const clicked = in.pressed != 0 and (if (done) ui.leave.hot(in) else if (!recap) ui.back.hot(in) else false);
        if (esc or clicked) {
            if (dealer) return eastLeave(g, 0) else return leave(g, null);
        }
    }
    if (done) {
        if (ranked) pollReceipt(g);
        if (dealer) net_drain();
        return;
    }
    if (ranked and (g.net.rejoin == .backoff or g.net.rejoin == .connecting)) return reconnect(g, in);
    m.tick(in.dt);
    if (!g.net.paused) {
        if (backgrounding) m.motion.step(in.dt, g.localPlayer(), silentSound) else m.motion.step(in.dt, g.localPlayer(), r.sound);
    }
    const serial = m.serial;
    if (dealer) eastHost(g, in.dt) else eastRead(g, in.dt);
    if (ranked and g.net.rejoin == .awaiting_snapshot) {
        g.net.elapsed += in.dt;
        if (g.net.elapsed >= 120) return leave(g, .disconnected);
    }
    if (g.phase != .aim or muted or !g.net.live or m.serial != serial) return;
    if (@import("riichi_ui.zig").input(g, in)) |action| {
        const cmd = m.command(g.tableKey(), g.role, action);
        if (dealer) {
            if (east_apply(0, &cmd) == 0) return leave(g, .invalid_table);
        } else write(g, 0, &cmd, cmd.len, false);
        m.acted = true;
    }
}

fn guest(g: *r.Game, in: d.Input) void {
    const ranked = g.net.matchID != 0;
    g.contactCount = 0;
    if (ranked and (g.net.rejoin == .backoff or g.net.rejoin == .connecting)) {
        pausedInput(g, in);
        return reconnect(g, in);
    }
    if (ranked and g.phase == .finish) {
        pollReceipt(g);
        localInput(g, in);
        if (g.phase == .returning) leave(g, null);
        return;
    }
    const status = if (g.inn.mode == .online) 1 else net_status(0);
    if (status < 0) return leave(g, if (g.net.mode == .joining) .rejected else if (g.phase == .finish) null else .disconnected);
    if (status == 0) return;
    if (g.net.mode == .joining and status > 255) {
        const reply: u32 = @intCast(status);
        const key = reply >> 8;
        if (!catalog.lan(key) or !catalog.isRiichi(key)) return leave(g, .invalid_table);
        g.net.mode = .guest;
        return waitEast(g, key, @truncate(reply));
    }
    var p: Snapshot = undefined;
    while (true) {
        const got = read(g, 0, &p, @sizeOf(Snapshot));
        if (ranked and got < 0) {
            if (got == -2 or got == -3) return leave(g, .disconnected);
            return interrupted(g);
        }
        if (got < 0) return leave(g, if (g.net.mode == .joining) .rejected else if (g.phase == .finish) null else .disconnected);
        if (got == 0) break;
        if (p.gesture.phase == @backingInt(r.State.returning)) return leave(g, departure(g, p.player));
        if (!p.valid() or (p.gesture.role == 1 and g.net.matchID == 0)) return leave(g, .invalid_table);
        const role = p.gesture.role;
        const state: r.State = @fromBackingInt(@intCast(p.gesture.phase));
        if (ranked and (p.gesture.table != g.table or (state != .aim and state != .rolling and state != .settle and state != .finish))) return leave(g, .invalid_table);
        g.net.links = p.connected_mask;
        g.net.waiting = p.ready_mask;
        if (g.net.mode == .joining) {
            if (state != .walk and state != .wait) return leave(g, .rejected);
            g.net.mode = .guest;
            g.role = @intCast(role);
            g.reset(p.gesture.table);
            r.sound(5, 0.5);
            if (r.tracing()) _ = printf("LAN table=%u bodies=%u role=%d\n", p.gesture.table, @as(u32, @intCast(g.n)), role);
        } else if (role != g.role) {
            if (g.net.locked or role < 2 or role >= g.role) return leave(g, .rejected);
            // Pre-match promotions rotate the board without restarting the walk.
            g.role = @intCast(role);
            if (r.tracing()) _ = printf("LAN reseated role=%u placed=%u\n", role, g.placed);
        }
        if (g.net.locked and p.players != g.players) return leave(g, .rejected);
        const replay = g.inn.mode == .online and g.phase == .finish and state == .setting;
        if (p.gesture.table != g.table or replay) {
            // LAN rotates layouts. Online rematches stay on the selected map.
            if (g.inn.mode == .online and p.gesture.table != g.table) return leave(g, .rejected);
            if (!g.net.live or state != .setting) return leave(g, .rejected);
            g.net.live = false;
            g.net.pending = null;
            g.restart();
            p.place(g);
        }
        if (state == .walk or state == .wait) {
            if (g.net.locked) return leave(g, .rejected);
            continue;
        }
        if (state == .arrive or state == .setting) {
            if (!g.net.locked) {
                if (g.phase != .wait) return leave(g, .rejected);
                g.net.locked = true;
                g.beginMatch(p.players);
                p.place(g);
            } else if (g.inn.mode == .online and state == .arrive) {
                p.place(g);
            }
            continue;
        }
        if (!g.net.locked) return leave(g, .rejected);
        if (r.tracing() and !g.net.live) {
            var gap: f32 = 0;
            for (g.bodies, p.poses) |b, pose| {
                const delta = b.pos() - pose.pos();
                gap = @max(gap, d.dot(delta, delta));
            }
            _ = printf("LAN opening positionError=%.6f\n", @as(f64, @sqrt(gap)));
        }
        g.net.live = true;
        if (g.net.rejoin == .awaiting_snapshot) {
            g.net.rejoin = .none;
            g.net.elapsed = 0;
            g.net.retry = 0;
            g.net.backoff = 0.5;
        }
        sync(g, &p, state);
        if (ranked and state == .finish) {
            g.net.paused = false;
            return pollReceipt(g);
        }
        // Show the launch itself before draining subsequent motion.
        if (state == .rolling and p.time == 0) break;
    }
    if (g.net.mode == .joining) return;
    if (ranked) {
        if (g.net.rejoin == .awaiting_snapshot) {
            g.net.elapsed += in.dt;
            if (g.net.elapsed >= 120) return leave(g, .disconnected);
        }
        var unused: [6]u32 = undefined;
        const progress = relay_progress(&unused);
        if (progress == .paused) {
            pauseSeat(g);
        } else if (g.net.rejoin == .awaiting_snapshot) {
            // A drop during setup can leave the referee waiting for this
            // seat's readiness. Moves are ignored while another seat is away.
            g.net.heartbeat -= in.dt;
            if (!g.net.live and progress == .active and g.net.heartbeat <= 0) {
                const ready = Move{ .role = g.role, .table = @intCast(g.table), .phase = @backingInt(r.State.aim), .serial = 0, .round = 0 };
                relay_write(&ready, @sizeOf(Move));
                g.net.heartbeat = 1;
            }
        } else g.net.paused = (progress == .paused or progress == .closed);
        if (g.net.paused) return pausedInput(g, in);
    }
    room(g);
    switch (g.phase) {
        .walk, .wait, .arrive, .setting => r.update(g, in),
        else => localInput(g, in),
    }
    if (g.phase == .returning) return leave(g, null);
    // The same release is retried until the authoritative serial advances.
    const action = g.net.pending orelse Move.capture(g, false);
    g.net.heartbeat -= in.dt;
    // Pointer changes and releases are immediate. An idle client only
    // acknowledges its seat once a second. A pause retires any pending release.
    if (g.net.lastAction == null or !@import("std").meta.eql(g.net.lastAction.?, action) or g.net.heartbeat <= 0) {
        write(g, 0, &action, @sizeOf(Move), false);
        g.net.lastAction = action;
        g.net.heartbeat = if (action.release == 1) 0.12 else 1;
    }
}

// Login/ready/arrival flags belong to the stream. A client cannot advance
// another seat's state or launch its piece, even with a matching serial.
fn receive(g: *r.Game, slot: c_int, bit: u32) bool {
    const role = if (g.inn.mode == .online) slot + 2 else net_status(slot);
    if (role < 0) return false;
    if (role == 0) return true;
    g.net.links |= bit;
    var m: Move = undefined;
    while (true) {
        const got = read(g, slot, &m, @sizeOf(Move));
        if (got < 0) return false;
        if (got == 0) break;
        if (!m.valid()) return false;
        if (m.role != role or m.table != g.table) continue;
        if (!g.net.locked) {
            if (m.phase == @backingInt(r.State.wait)) g.net.waiting |= bit;
            continue;
        }
        if (m.phase != @backingInt(r.State.aim)) continue;
        if (!g.net.live) {
            g.net.seated |= bit;
            continue;
        }
        if (g.phase != .aim or g.player != role - 1 or m.serial != g.totalShots or m.round != g.round) continue;
        if (r.tracing() and g.power > 0 and m.power == 0) _ = printf("LAN guest cleared serial=%d strike=%.4f,%.4f role=%d\n", m.serial, @as(f64, m.ox), @as(f64, m.oz), role);
        m.apply(g);
        if (m.release == 1) {
            g.aim = d.norm(g.aim);
            g.fire(g.aim * d.s(r.launchSpeed(g.power)));
            g.net.launchSpin = body_spin(g.bodies[g.player].id);
            if (r.tracing()) _ = printf("LAN guest shot accepted serial=%d strike=%.4f,%.4f spin=%.4f role=%d\n", m.serial, @as(f64, m.ox), @as(f64, m.oz), @as(f64, g.net.launchSpin), role);
        }
    }
    return true;
}
fn host(g: *r.Game, in: d.Input) void {
    const requested = if (g.net.canStartShort and !g.help and in.pressed != 0 and ui.duo.hot(in)) g.net.links else 0;
    if (g.phase == .aim and !g.net.live) localInput(g, in) else r.update(g, in);
    if (g.failure != null) return;
    if (g.phase == .returning) {
        share(g, 0);
        return leave(g, null);
    }
    if (g.net.live and g.phase == .setting) {
        g.net.live = false;
        g.net.seated = 0;
        g.net.launchSpin = 0;
    }
    if (!g.net.locked and net_accept() < 0) return leave(g, .accept_failed);
    for (0..r.maxPlayers - 1) |i| {
        const bit = @as(u32, 2) << @intCast(i);
        if (!receive(g, @intCast(i), bit)) {
            if (g.net.locked) {
                // A closed relay ends all streams. It doesn't identify
                // a departing guest by the order in which we poll them.
                if (g.inn.mode == .online) return leave(g, if (g.phase == .finish) null else .disconnected);
                const seat: u32 = @intCast(i + 1);
                share(g, seat);
                return leave(g, departure(g, seat));
            }
            net_drop(@intCast(i));
            g.net.links &= ~bit;
            g.net.waiting &= ~bit;
        }
    }
    if (!g.net.locked) {
        // Pack authenticated seats before locking. A guest must acknowledge
        // its new role, so stale input cannot start a short-handed match.
        for (1..r.maxPlayers - 1) |to| {
            const hole = @as(u32, 1) << @intCast(to);
            if (g.net.links & hole != 0) continue;
            const from = 31 - @clz(g.net.links);
            if (from <= to) break;
            if (net_promote(from - 1, @intCast(to - 1)) == 0) continue;
            const old = @as(u32, 1) << @intCast(from);
            g.net.links = (g.net.links & ~old) | hole;
            g.net.waiting &= ~old;
        }
        if (g.phase == .wait) g.net.waiting |= 1;
        room(g);
        if ((g.net.waiting == r.fullMask or (requested == g.net.links and g.net.canStartShort)) and net_lock() != 0) {
            g.net.locked = true;
            g.beginMatch(g.net.ready);
            if (g.failure != null) return;
            g.net.canStartShort = false;
            if (r.tracing()) _ = printf("LAN begin players=%d table=%d\n", @as(c_int, @intCast(g.players)), @as(c_int, @intCast(g.table)));
        }
    }
    if (!g.net.live and g.phase == .aim and (g.net.seated | 1) == g.net.links) {
        g.net.live = true;
        if (r.tracing()) _ = printf("LAN all seated mask=%d placed=%d\n", g.net.links, g.placed);
    }
    // Relay snapshots share a bandwidth budget. A long series of contacts
    // must not cause a full snapshot at the display frame rate. Phases and
    // launches still go out immediately on both transports.
    // Preserve impacts between network ticks for the remote effects mixer.
    if (g.net.live) {
        const n = @min(g.contactCount, g.net.hits.len - g.net.hitCount);
        @memcpy(g.net.hits[g.net.hitCount..][0..n], g.contacts[0..n]);
        g.net.hitCount += n;
    }
    if (g.net.poseDue(in.dt, g.phase, g.inn.mode == .online, g.contactCount != 0)) {
        share(g, null);
        g.net.hitCount = 0;
    }
}

fn digit(in: d.Input) ?u8 {
    for (0..12) |i| if (ui.key(i).hot(in)) return @intCast(i);
    return null;
}
fn open(g: *r.Game) void {
    const selected = g.net.selected;
    g.net = .{};
    if (g.joining) {
        if (selected) |code| {
            var n = code;
            for (0..9) |i| {
                g.net.digits[8 - i] = @intCast('0' + n % 10);
                n /= 10;
            }
            g.net.length = 9;
            if (r.tracing()) _ = printf("LAN discovered table %09u\n", code);
            return dial(g, code);
        }
        g.net.mode = .entering;
        g.net.length = 0;
        @memset(&g.net.digits, ' ');
        return;
    }
    const key = g.nextTable;
    if (!catalog.lan(key)) return leave(g, .invalid_table);
    const code = net_open(1, 0, if (catalog.isRiichi(key)) @intCast(key) else 0);
    if (code < 0) return leave(g, .host_failed);
    var n: u32 = @intCast(code);
    for (0..9) |i| {
        g.net.digits[8 - i] = @intCast(n % 10 + 48);
        n /= 10;
    }
    g.net.mode = .host;
    g.net.links = 1;
    room(g);
    g.role = 1;
    if (catalog.isRiichi(key)) return waitEast(g, key, 1);
    g.reset(catalog.builtinKey(key).?);
    if (g.failure != null) return;
    if (r.tracing()) _ = printf("LAN table=%u bodies=%u role=1\n", @as(u32, @intCast(g.table)), @as(u32, @intCast(g.n)));
}
fn dial(g: *r.Game, code: u32) void {
    if (net_open(0, code, 0) < 0) return leave(g, .rejected);
    g.net.mode = .joining;
}
fn enterCode(g: *r.Game, in: d.Input) void {
    if (in.pressed == 0) return;
    for (0..g.net.length) |slot| {
        if (ui.codeSlot(slot).hot(in)) {
            g.net.editing = slot;
            return;
        }
    }
    const i = digit(in) orelse return;
    g.net.errorHint = null;
    if (i == 9) {
        g.net.editing = null;
        if (g.net.length > 0) {
            g.net.length -= 1;
            g.net.digits[g.net.length] = ' ';
        }
    } else if (i == 11) {
        if (g.net.length != g.net.digits.len) return;
        var code: u32 = 0;
        for (g.net.digits) |ch| code = code * 10 + ch - 48;
        dial(g, code);
    } else {
        const slot = g.net.editing orelse g.net.length;
        if (slot >= g.net.digits.len) return;
        g.net.digits[slot] = if (i == 10) '0' else 49 + i;
        if (slot == g.net.length) g.net.length += 1;
        g.net.editing = null;
    }
}
// Only a confirmed ranked offer can request a ranked seat. Practice has its own
// physics world and sends no snapshots, gestures or scores to the relay.
fn enqueue(g: *r.Game, in: d.Input) void {
    r.update(g, in);
    if (g.phase == .returning) return leave(g, null);
    if (g.phase != .wait) return;
    if (!g.inn.ranked and catalog.isRiichi(g.choice) and g.variant == null) {
        g.variant = g.choice;
        g.camera.fromRange = g.camera.previousView;
    }
    if ((g.inn.ranked and g.net.offer == 0) or !configured() or g.net.queue == .unavailable) return;
    if (g.net.queue == .off) {
        relay_open(if (g.inn.ranked) catalog.random_table else @intCast(g.choice), if (g.inn.ranked) 'R' else 'S', g.net.offer);
        g.net.queue = .connecting;
    }
    // 0 connecting, 1..3 waiting, 4..7 assigned to seats 1..4.
    const status = relay_status();
    switch (status) {
        -3 => return leave(g, .disconnected),
        0 => {},
        1...3 => {
            if (r.tracing() and g.net.queue != .waiting) _ = printf("Online queued layout=%u\n", @as(u32, if (g.inn.ranked) catalog.random_table else @intCast(g.choice)));
            g.net.queue = .waiting;
            g.net.connected = @intCast(status);
        },
        4...7 => {
            const key = relay_table();
            if (g.inn.ranked) {
                if (!catalog.ranked(key) or relay_match() == 0) return leave(g, .invalid_table);
            } else if (key != g.choice or !catalog.casual(key)) return leave(g, .invalid_table);
            const oldStage = r.stage(g);
            const oldYaw = r.stageYaw(g);
            g.variant = key;
            g.table = if (g.riichi()) 0 else catalog.builtinKey(key).?;
            if (g.nextTable < 2 and !g.riichi()) g.nextTable = 1 - g.table;
            g.role = @intCast(status - 3);
            if (!g.inn.ranked and g.riichi()) {
                g.camera.previousView = @import("warmup.zig").reframe(g.camera.previousView, oldStage, oldYaw, g);
            }
            const hosted = g.role == 1 and !g.inn.ranked and !g.riichi();
            g.net = .{ .matchID = if (g.inn.ranked) relay_match() else 0, .mode = if (hosted) .host else .guest, .links = r.fullMask, .waiting = r.fullMask, .locked = true };
            room(g);
            if (g.riichi()) {
                beginEast(g);
            } else g.beginMatch(r.maxPlayers);
            if (r.tracing()) _ = printf("Online table=%u bodies=%u role=%d\n", @as(u32, @intCast(key)), @as(u32, @intCast(g.n)), @as(c_int, g.role));
        },
        else => {
            relay_close();
            g.net.queue = .unavailable;
            if (r.tracing()) _ = printf("Online unavailable, practice retained\n");
        },
    }
}

fn membership(g: *r.Game) void {
    const account = &g.inn.profile;
    switch (account.status) {
        .query, .claim => {
            if (!configured()) {
                account.status = .unavailable;
                return;
            }
            relay_open(catalog.random_table, if (account.status == .claim) 'G' else 'P', account.period);
            account.status = .pending;
        },
        .pending => {
            var packet: [wire.accountBytes]u8 = undefined;
            const result = relay_read(0, &packet, packet.len);
            if (result == 0) return;
            relay_close();
            if (result == 1) account.receive(&packet) else account.status = .unavailable;
            if (r.tracing()) _ = printf("Profile ready=%d claimed=%d eligible=%d\n", @as(c_int, @intFromBool(account.status == .ready)), @as(c_int, @intFromBool(account.claimed)), @as(c_int, @intFromBool(account.canQueue())));
        },
        else => {},
    }
}

pub fn update(g: *r.Game, in: d.Input) void {
    if (g.phase == .opening or g.phase == .welcome or g.phase == .returning) {
        if (g.phase == .welcome and g.inn.mode == .menu and !g.help and in.pressed != 0 and ui.account.hot(in)) {
            account_logout();
            return;
        }
        const querying = g.inn.profile.status == .pending;
        const browsing = g.phase == .welcome and g.inn.mode == .lan;
        const closing = g.phase == .returning and g.role == 1 and g.inn.mode == .lan and !g.riichi();
        r.update(g, in);
        // Start the gift query when its calendar appears, after the keeper's scene.
        const calendar = g.inn.mode == .gift and g.lesson.step != .entrance;
        if (g.phase == .welcome and (calendar or g.inn.mode == .entry)) membership(g) else if (querying) {
            relay_close();
            g.inn.profile = .{};
        }
        if (g.phase == .welcome and g.inn.mode == .lan) {
            const n = net_browse(&g.net.found, g.net.found.len);
            g.net.discoveryFailed = n < 0;
            g.net.foundCount = @intCast(@max(0, n));
            if (g.net.offset >= g.net.foundCount) g.net.offset = 0;
        } else if (browsing) {
            _ = net_browse(&g.net.found, 0);
            g.net.foundCount = 0;
            g.net.offset = 0;
        }
        if (closing) {
            if (g.phase == .welcome) net_close() else net_drain();
        }
        if (g.phase == .choose) open(g);
        return;
    }
    if (g.phase == .choose) {
        g.clock += in.dt;
        if (in.keys & 1 != 0 or (in.pressed != 0 and ui.back.hot(in))) return leave(g, null);
        if (g.net.mode == .entering) return enterCode(g, in);
    }
    if (g.inn.mode == .online and g.net.mode == .solo) return enqueue(g, in);
    if (g.riichi()) return eastUpdate(g, in);
    if (g.net.mode == .host) host(g, in) else guest(g, in);
}
