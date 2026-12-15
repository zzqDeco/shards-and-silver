// Protocol 8. Each client animates its own walk and setup. Only the host
// advances physics. Seat zero is the host; each TCP stream owns one seat.
const d = @import("draw.zig");
const r = @import("rules.zig");
const controls = @import("controls.zig");
extern fn net_open(server: c_int, code: u32) c_int;
extern fn net_accept() c_int;
extern fn net_status(slot: c_int) c_int;
extern fn net_read(slot: c_int, p: *anyopaque, n: u32) c_int;
extern fn net_write(slot: c_int, p: *const anyopaque, n: u32, final: c_int) void;
extern fn net_drop(slot: c_int) void;
extern fn net_promote() c_int;
extern fn net_drain() void;
extern fn net_lock() c_int;
extern fn net_close() void;
extern fn body_spin(id: c_int) f32;
extern fn printf([*:0]const u8, ...) c_int;

pub const Mode = enum(u8) { solo = 0, entering = 2, joining = 3, host = 4, guest = 5, failed = 6 };
pub var mode: Mode = .solo;
pub var digits: [9]u8 = @splat(' ');
pub var errorHint: []const u8 = "";
pub var connected: usize = 0;
pub var ready: usize = 0;
pub var canStartDuo = false;
pub var live = false;

var length: usize = 0;
var pending: ?Move = null;
var launchSpin: f32 = 0;
// Each bit is one seat. Repeated ready messages cannot add extra people.
var links: u32 = 0;
var waiting: u32 = 0;
var seated: u32 = 0;
var locked = false;
var lastAction: ?Move = null;
var heartbeat: f32 = 0;
var nextPose: f32 = 0;
var sentPhase: r.State = .opening;
var sentLinks: u32 = 0;
const disconnected = "连接中断，对局已结束";
const rejected = "连接失败，请检查桌号、版本和局域网";

fn departure(g: *const r.Game, seat: u32) []const u8 {
    if (g.phase == .finish) return "";
    return switch (seat) {
        0 => "房主已离桌",
        1 => "赤隼已离桌，本局结束",
        2 => "暮鸦已离桌，本局结束",
        else => disconnected,
    };
}

fn room() void {
    connected = @popCount(links);
    ready = @popCount(waiting);
    canStartDuo = !locked and links == 3 and waiting == 3;
}
fn leave(g: *r.Game, hint: []const u8) void {
    if (mode == .host) net_drain() else net_close();
    pending = null;
    launchSpin = 0;
    links = 0;
    waiting = 0;
    seated = 0;
    locked = false;
    live = false;
    lastAction = null;
    nextPose = 0;
    sentLinks = 0;
    room();
    errorHint = hint;
    mode = if (hint.len == 0) .solo else .failed;
    if (g.phase != .returning) g.enter(if (g.phase == .choose) .welcome else .returning);
}

const Move = extern struct {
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
        // A cancelled pull may still own a finger. Clear the host's preview
        // immediately, without discarding the guest's local contact.
        if (g.role != 1 and (g.phase != .aim or g.player != g.localPlayer() or g.power == 0)) return m;
        m.dx = g.aim[0];
        m.dz = g.aim[2];
        m.ox = g.strike[0];
        m.oz = g.strike[2];
        m.power = g.power;
        m.release = @intFromBool(release);
        return m;
    }
    fn valid(m: Move) bool {
        switch (m.phase) {
            @backingInt(r.State.walk)...@backingInt(r.State.finish), @backingInt(r.State.wait), @backingInt(r.State.setting) => {},
            else => return false,
        }
        if (m.table >= r.maps.len or m.round > 2 or m.serial > 27) return false;
        const length2 = m.dx * m.dx + m.dz * m.dz;
        if (m.release == 1 and (m.phase != @backingInt(r.State.aim) or length2 < 0.99 or m.power < 0.04)) return false;
        return m.release <= 1 and length2 <= 1.01 and m.power >= 0 and m.power <= 1 and
            m.ox * m.ox + m.oz * m.oz <= r.radius * r.radius + 0.000001;
    }
    fn apply(m: Move, g: *r.Game) void {
        g.power = m.power;
        g.aim = d.v(m.dx, 0, m.dz);
        g.strike = d.v(m.ox, 0, m.oz);
    }
};
const Snapshot = extern struct {
    players: u32,
    connected_mask: u32,
    ready_mask: u32,
    player: u32,
    placed: u32,
    gesture: Move,
    scores: [3]u32,
    shots: [3]u32,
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
        if (role < 2 or p.players < role or p.players > 3 or !p.gesture.valid()) return false;
        const ours = 1 | (@as(u32, 1) << @intCast(role - 1));
        if (p.connected_mask > 7 or p.connected_mask & ours != ours or p.ready_mask & ~p.connected_mask != 0) return false;
        const state: r.State = @fromBackingInt(@intCast(p.gesture.phase));
        if (state == .walk or state == .wait) return true;
        if (p.connected_mask != p.ready_mask or p.ready_mask != (@as(u32, 1) << @intCast(p.players)) - 1) return false;
        for (p.poses) |a| {
            if (!(@abs(a.x) < 100 and @abs(a.y) < 100 and @abs(a.z) < 100 and
                @abs(a.qx) <= 1.01 and @abs(a.qy) <= 1.01 and @abs(a.qz) <= 1.01 and @abs(a.qw) <= 1.01 and
                @abs(a.vx) < 100 and @abs(a.vy) < 100 and @abs(a.vz) < 100 and a.speed >= 0 and a.speed < 100)) return false;
        }
        if (state == .arrive or state == .setting) return true;
        if (p.player >= p.players or p.placed != p.ready_mask or p.lost >= r.cupStart or p.count > p.contacts.len) return false;
        if (state == .rolling and p.gesture.serial == 0) return false;
        if (!(p.time >= 0 and p.time < 1e7 and
            @abs(p.hit) <= 1 and @abs(p.drop) < 2 and @abs(p.spin) < 1000)) return false;
        for (p.awards) |owner| if (owner < -1 or owner >= p.players) return false;
        for (0..3) |i| {
            if (p.scores[i] > 18 or p.shots[i] > 3) return false;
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

fn share(g: *const r.Game, departing: ?u32) void {
    var p: Snapshot = undefined;
    @memset(@as([*]u8, @ptrCast(&p))[0..@sizeOf(Snapshot)], 0);
    p.players = @intCast(g.players);
    p.connected_mask = links;
    p.ready_mask = waiting;
    p.gesture = .capture(g, false);
    if (departing) |seat| {
        p.gesture.phase = @backingInt(r.State.returning);
        p.player = seat;
    } else if (locked and !live) {
        // Keep showing setup to slower peers even after the host reaches aim.
        if (g.phase == .aim) p.gesture.phase = @backingInt(r.State.setting);
    } else if (live) {
        p.player = @intCast(g.player);
        p.placed = g.placed;
        p.time = g.time;
        p.hit = g.hit;
        p.drop = g.drop;
        p.lost = @intCast(g.lost);
        p.velocity = g.shotVelocity;
        p.focus = g.focus;
        p.spin = launchSpin;
        p.count = @intCast(g.contactCount);
        @memcpy(p.contacts[0..g.contactCount], g.contacts[0..g.contactCount]);
        for (0..3) |i| {
            p.scores[i] = g.scores[i];
            p.shots[i] = g.shots[i];
        }
        p.awards = g.awarded;
    }
    // All entrances and rematches end at the host’s actual poses.
    if (locked) {
        for (g.bodies, 0..) |b, i| {
            p.poses[i] = b.pose;
            if (b.alive) p.alive |= @as(u32, 1) << @intCast(i);
        }
    }
    for (0..2) |i| {
        if (links & (@as(u32, 2) << @intCast(i)) == 0) continue;
        p.gesture.role = @intCast(i + 2);
        net_write(@intCast(i), &p, @sizeOf(Snapshot), @intFromBool(departing != null));
    }
}

fn sync(g: *r.Game, p: *const Snapshot, state: r.State) void {
    const m = p.gesture;
    if (g.round != m.round) {
        g.round = m.round;
        g.layout();
    }
    const changed = g.phase != state or g.totalShots != m.serial;
    if (changed) {
        g.enter(state);
        pending = null;
        if (state == .rolling) {
            r.sound(1, 0.44 + @sqrt(d.dot(p.velocity, p.velocity)) * 0.041);
            if (r.tracing() and p.player == g.localPlayer()) _ = printf("LAN guest confirmed serial=%d strike=%.4f,%.4f spin=%.4f role=%d\n", m.serial - 1, @as(f64, m.ox), @as(f64, m.oz), @as(f64, p.spin), @as(c_int, g.role));
        }
        if (state == .aim) r.sound(0, 0.26);
        if (state == .settle or state == .finish) r.sound(5, 0.66);
        if (r.tracing() and state == .finish) _ = printf("LAN guest final=%d/%d/%d shots=%d\n", p.scores[0], p.scores[1], p.scores[2], m.serial);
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
    if (p.drop > g.drop) r.sound(4, 0.55);
    g.drop = p.drop;
    g.lost = p.lost;
    for (0..3) |i| {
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
    if (r.tracing() and changed and state == .settle) {
        _ = printf(
            "LAN guest round %d shots=%d/%d/%d awards=%d,%d,%d,%d totals=%d/%d/%d nearest=%d,%d,%d,%d alive=%u\n",
            @as(c_int, @intCast(g.round + 1)),
            @as(c_int, g.shots[0]),
            @as(c_int, g.shots[1]),
            @as(c_int, g.shots[2]),
            g.awarded[0],
            g.awarded[1],
            g.awarded[2],
            g.awarded[3],
            @as(c_int, g.scores[0]),
            @as(c_int, g.scores[1]),
            @as(c_int, g.scores[2]),
            g.nearest(0),
            g.nearest(1),
            g.nearest(2),
            g.nearest(3),
            p.alive & 7,
        );
    }
}

// While waiting for the other entrances, only the menu is active. During a
// live turn the guest also owns a local camera and the physical gesture.
fn localInput(g: *r.Game, in: d.Input) void {
    g.clock += in.dt;
    if (r.toolbar(g, in) or controls.view(g, in)) return;
    if (in.keys & 1 != 0 or (in.pressed != 0 and (r.inside(in, 76, 54, 100, 55) or
        (g.phase == .finish and r.inside(in, 640, 595, 260, 60)))))
    {
        g.enter(.returning);
        r.sound(0, 0.55);
        return;
    }
    if (live and pending == null and g.phase == .aim and g.player == g.localPlayer() and controls.update(g, in)) {
        pending = .capture(g, true);
    }
}
fn guest(g: *r.Game, in: d.Input) void {
    const status = net_status(0);
    if (status < 0) return leave(g, if (mode == .joining) rejected else if (g.phase == .finish) "" else disconnected);
    if (status == 0) return;
    g.contactCount = 0;
    var p: Snapshot = undefined;
    while (true) {
        const got = net_read(0, &p, @sizeOf(Snapshot));
        if (got < 0) return leave(g, if (g.phase == .finish) "" else disconnected);
        if (got == 0) break;
        if (p.gesture.phase == @backingInt(r.State.returning)) return leave(g, departure(g, p.player));
        if (!p.valid()) return leave(g, "酒桌数据不一致，已离桌");
        const role = p.gesture.role;
        const state: r.State = @fromBackingInt(@intCast(p.gesture.phase));
        links = p.connected_mask;
        waiting = p.ready_mask;
        if (mode == .joining) {
            if (state != .walk and state != .wait) return leave(g, rejected);
            mode = .guest;
            g.role = @intCast(role);
            g.reset(p.gesture.table);
            r.sound(5, 0.5);
            if (r.tracing()) _ = printf("LAN table=%u bodies=%u role=%d\n", p.gesture.table, @as(u32, @intCast(g.n)), role);
        } else if (role != g.role) {
            if (locked or g.role != 3 or role != 2) return leave(g, rejected);
            // Same chair in the room. Keep the walk and handoff on their
            // current frame while rotating the board to the new seat.
            g.role = 2;
            if (g.seated(2)) {
                g.placed = 0;
                g.putDown(1);
            }
            if (r.tracing()) _ = printf("LAN reseated role=2 placed=%u\n", g.placed);
        }
        if (locked and p.players != g.players) return leave(g, rejected);
        if (p.gesture.table != g.table) {
            // A replay switches layout. The same setup announcement repeats
            // until each peer finishes its animation, but restart runs once.
            if (!live or state != .setting) return leave(g, rejected);
            live = false;
            pending = null;
            g.restart();
            p.place(g);
        }
        if (state == .walk or state == .wait) {
            if (locked) return leave(g, rejected);
            continue;
        }
        if (state == .arrive or state == .setting) {
            if (!locked) {
                if (g.phase != .wait) return leave(g, rejected);
                locked = true;
                g.beginMatch(p.players);
                p.place(g);
            }
            continue;
        }
        if (!locked) return leave(g, rejected);
        if (r.tracing() and !live) {
            var gap: f32 = 0;
            for (g.bodies, p.poses) |b, pose| {
                const delta = b.pos() - pose.pos();
                gap = @max(gap, d.dot(delta, delta));
            }
            _ = printf("LAN opening positionError=%.6f\n", @as(f64, @sqrt(gap)));
        }
        live = true;
        sync(g, &p, state);
        // Show the launch itself before draining subsequent motion.
        if (state == .rolling and p.time == 0) break;
    }
    if (mode == .joining) return;
    room();
    switch (g.phase) {
        .walk, .wait, .arrive, .setting => r.update(g, in),
        else => localInput(g, in),
    }
    if (g.phase == .returning) return leave(g, "");
    // The same release is retried until the authoritative serial advances.
    const action = pending orelse Move.capture(g, false);
    heartbeat -= in.dt;
    // Pointer changes and releases are immediate. An idle client only
    // acknowledges its seat once a second; repeat a paused shot until ack.
    if (lastAction == null or !@import("std").meta.eql(lastAction.?, action) or heartbeat <= 0) {
        net_write(0, &action, @sizeOf(Move), 0);
        lastAction = action;
        heartbeat = if (action.release == 1) 0.12 else 1;
    }
}

// Login/ready/arrival flags belong to the stream. A client cannot advance
// another seat's state or launch its piece, even with a matching serial.
fn receive(g: *r.Game, slot: c_int, bit: u32) bool {
    const role = net_status(slot);
    if (role < 0) return false;
    if (role == 0) return true;
    links |= bit;
    var m: Move = undefined;
    while (true) {
        const got = net_read(slot, &m, @sizeOf(Move));
        if (got < 0) return false;
        if (got == 0) break;
        if (!m.valid()) return false;
        if (m.role != role or m.table != g.table) continue;
        if (!locked) {
            if (m.phase == @backingInt(r.State.wait)) waiting |= bit;
            continue;
        }
        if (m.phase != @backingInt(r.State.aim)) continue;
        if (!live) {
            seated |= bit;
            continue;
        }
        if (g.phase != .aim or g.player != role - 1 or m.serial != g.totalShots or m.round != g.round) continue;
        if (g.help and m.release == 1) continue;
        if (r.tracing() and g.power > 0 and m.power == 0) _ = printf("LAN guest cleared serial=%d strike=%.4f,%.4f role=%d\n", m.serial, @as(f64, m.ox), @as(f64, m.oz), role);
        m.apply(g);
        if (m.release == 1) {
            g.fire(g.aim * d.s(r.launchSpeed(g.power)));
            launchSpin = body_spin(g.bodies[g.player].id);
            if (r.tracing()) _ = printf("LAN guest shot accepted serial=%d strike=%.4f,%.4f spin=%.4f role=%d\n", m.serial, @as(f64, m.ox), @as(f64, m.oz), @as(f64, launchSpin), role);
        }
    }
    return true;
}
fn host(g: *r.Game, in: d.Input) void {
    const startDuo = canStartDuo and !g.help and in.pressed != 0 and r.inside(in, 640, 594, 280, 64);
    if (g.phase == .aim and !live) localInput(g, in) else r.update(g, in);
    if (g.phase == .returning) {
        share(g, 0);
        return leave(g, "");
    }
    if (live and g.phase == .setting) {
        live = false;
        seated = 0;
        launchSpin = 0;
    }
    if (!locked and net_accept() < 0) return leave(g, "无法接待好友，请重新开桌");
    for (0..2) |i| {
        const bit = @as(u32, 2) << @intCast(i);
        if (!receive(g, @intCast(i), bit)) {
            if (locked) {
                const seat: u32 = @intCast(i + 1);
                share(g, seat);
                return leave(g, departure(g, seat));
            }
            net_drop(@intCast(i));
            links &= ~bit;
            waiting &= ~bit;
        }
    }
    if (!locked) {
        if (links == 5 and net_promote() != 0) {
            links = 3;
            waiting &= 1; // wait for the guest to confirm the new seat
        }
        if (g.phase == .wait) waiting |= 1;
        room();
        if ((waiting == 7 or (startDuo and canStartDuo)) and net_lock() != 0) {
            locked = true;
            g.beginMatch(ready);
            canStartDuo = false;
            if (r.tracing()) _ = printf("LAN begin players=%d table=%d\n", @as(c_int, @intCast(g.players)), @as(c_int, @intCast(g.table)));
        }
    }
    if (!live and g.phase == .aim and (seated | 1) == links) {
        live = true;
        if (r.tracing()) _ = printf("LAN all seated mask=%d placed=%d\n", links, g.placed);
    }
    // Broadcast motion at 30 Hz. Never defer a phase change, contact,
    // handoff, launch or disconnect behind an ordinary pose.
    nextPose -= in.dt;
    if (links != 1 and (nextPose <= 0 or g.phase != sentPhase or links != sentLinks or g.contactCount != 0 or g.time == 0)) {
        share(g, null);
        sentPhase = g.phase;
        sentLinks = links;
        nextPose = 1.0 / 30.0;
    }
}

pub fn digit(x: f32, y: f32) ?u8 {
    for (0..12) |i| if (@abs(x - (476 + 164 * d.fl(i % 3))) < 74 and @abs(y - (320 + 74 * d.fl(i / 3))) < 33) return @intCast(i);
    return null;
}
fn open(g: *r.Game) void {
    errorHint = "";
    if (g.joining) {
        mode = .entering;
        length = 0;
        @memset(&digits, ' ');
        return;
    }
    const code = net_open(1, 0);
    if (code < 0) return leave(g, "开桌失败，请检查局域网或已有酒桌");
    var n: u32 = @intCast(code);
    for (0..9) |i| {
        digits[8 - i] = @intCast(n % 10 + 48);
        n /= 10;
    }
    mode = .host;
    links = 1;
    room();
    g.role = 1;
    g.reset(g.nextTable);
    if (r.tracing()) _ = printf("LAN table=%u bodies=%u role=1\n", @as(u32, @intCast(g.table)), @as(u32, @intCast(g.n)));
}
fn enterCode(g: *r.Game, in: d.Input) void {
    if (in.pressed == 0) return;
    const i = digit(in.pressX, in.pressY) orelse return;
    if (i == 9) {
        if (length > 0) {
            length -= 1;
            digits[length] = ' ';
        }
    } else if (i == 11) {
        if (length != digits.len) return;
        var code: u32 = 0;
        for (digits) |ch| code = code * 10 + ch - 48;
        if (net_open(0, code) < 0) return leave(g, rejected);
        mode = .joining;
    } else if (length < digits.len) {
        digits[length] = if (i == 10) '0' else 49 + i;
        length += 1;
    }
}
pub fn update(g: *r.Game, in: d.Input) void {
    if (g.phase == .opening or g.phase == .welcome or g.phase == .buy or g.phase == .returning) {
        const closing = g.phase == .returning and g.role == 1;
        r.update(g, in);
        if (closing) {
            if (g.phase == .welcome) net_close() else net_drain();
        }
        if (g.phase == .choose) open(g);
        return;
    }
    if (g.phase == .choose) {
        g.clock += in.dt;
        if (in.keys & 1 != 0 or (in.pressed != 0 and r.inside(in, 76, 54, 100, 55))) return leave(g, "");
        if (mode == .entering) return enterCode(g, in);
    }
    if (mode == .host) host(g, in) else guest(g, in);
}
