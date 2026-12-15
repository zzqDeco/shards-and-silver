// Protocol 6 uses fixed-width scalars on the two little-endian Apple targets.
// Send the physical gesture in table space. Each device owns its own camera.
const d = @import("draw.zig");
const r = @import("rules.zig");
const controls = @import("controls.zig");
extern fn net_open(server: c_int, code: u32) c_int;
extern fn net_status() c_int;
extern fn net_read(p: *anyopaque, n: u32) c_int;
extern fn net_write(p: *const anyopaque, n: u32) void;
extern fn net_close() void;
extern fn body_spin(id: c_int) f32;
extern fn printf([*:0]const u8, ...) c_int;
pub const Mode = enum { solo, waiting, entering, joining, host, guest, failed, ended };
pub var mode: Mode = .solo;
pub var digits: [9]u8 = @splat(' ');
var length: usize = 0;
var age: f32 = 0;
var quiet: f32 = 0;
var pending: ?Move = null;
var launchSpin: f32 = 0;

const Move = extern struct {
    serial: u32,
    round: u32,
    dx: f32 = 0,
    dz: f32 = 0,
    ox: f32 = 0,
    oz: f32 = 0,
    power: f32 = 0,
    release: u32 = 0,

    fn capture(g: *const r.Game, release: bool) Move {
        var m = Move{ .serial = @intCast(g.totalShots), .round = @intCast(g.round) };
        // A cancelled pull can still own a finger until lift. Tell the host
        // to clear its preview immediately, without discarding local contact.
        if (g.role == 2 and (g.phase != .aim or g.player != 1 or g.power == 0)) return m;
        m.dx = g.aim[0];
        m.dz = g.aim[2];
        m.ox = g.strike[0];
        m.oz = g.strike[2];
        m.power = g.power;
        m.release = @intFromBool(release);
        return m;
    }
    fn valid(m: Move) bool {
        const length2 = m.dx * m.dx + m.dz * m.dz;
        if (m.release == 1 and (length2 < 0.99 or m.power <= 0.035)) return false;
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
    phase: u32,
    table: u32,
    player: u32,
    placed: u32,
    gesture: Move,
    scores: [3]u32,
    shots: [3]u32,
    awards: [3]i32,
    alive: u32,
    time: f32,
    clock: f32,
    hit: f32,
    drop: f32,
    lost: u32,
    poses: [r.bodyCount]d.Pose,
    velocity: [3]f32,
    focus: [3]f32,
    spin: f32,
    count: u32,
    contacts: [8]d.Hit,

    // Validate peer-supplied indices and numerical ranges before exposing
    // them to game logic or projecting the received poses on this device.
    fn valid(p: *const Snapshot) bool {
        if ((p.phase < @backingInt(r.State.choose) or p.phase > @backingInt(r.State.finish)) and p.phase != @backingInt(r.State.wait)) return false;
        if (p.table > 1 or p.player > 2 or p.placed > 7 or p.lost > 5 or p.count > p.contacts.len) return false;
        if (p.phase == @backingInt(r.State.rolling) and p.gesture.serial == 0) return false;
        if (!p.gesture.valid() or p.gesture.round > 2 or p.gesture.serial > 27) return false;
        if (!(p.time >= 0 and p.time < 1e7 and p.clock >= 0 and p.clock < 1e7 and
            @abs(p.hit) <= 1 and @abs(p.drop) < 2 and @abs(p.spin) < 1000)) return false;
        for (0..3) |i| {
            if (p.scores[i] > 18 or p.shots[i] > 3 or p.awards[i] < -1 or p.awards[i] > 2) return false;
            if (!(@abs(p.velocity[i]) < 100 and @abs(p.focus[i]) < 100)) return false;
        }
        for (p.poses) |a| {
            if (!(@abs(a.x) < 100 and @abs(a.y) < 100 and @abs(a.z) < 100 and
                @abs(a.qx) <= 1.01 and @abs(a.qy) <= 1.01 and @abs(a.qz) <= 1.01 and @abs(a.qw) <= 1.01 and
                @abs(a.vx) < 100 and @abs(a.vy) < 100 and @abs(a.vz) < 100 and a.speed >= 0 and a.speed < 100)) return false;
        }
        for (p.contacts[0..p.count]) |h| {
            if (h.a < 0 or h.a > p.poses.len or h.b < 0 or h.b > p.poses.len) return false;
            if (!(h.speed >= 0 and h.speed < 200 and @abs(h.x) < 100 and @abs(h.y) < 100 and @abs(h.z) < 100 and
                @abs(h.nx) <= 1.01 and @abs(h.ny) <= 1.01 and @abs(h.nz) <= 1.01)) return false;
        }
        return true;
    }
};
fn stop(g: *r.Game, m: Mode) void {
    net_close();
    pending = null;
    launchSpin = 0;
    mode = m;
    age = 0;
    quiet = 0;
    g.* = .{ .phase = .choose, .friends = true, .clock = g.clock, .muted = g.muted, .nextTable = g.nextTable, .seed = g.seed };
}
fn share(g: *const r.Game) void {
    var packet: Snapshot = undefined;
    @memset(@as([*]u8, @ptrCast(&packet))[0..@sizeOf(Snapshot)], 0);
    packet.phase = @intCast(@backingInt(g.phase));
    packet.table = @intCast(g.table);
    packet.player = @intCast(g.player);
    packet.placed = g.placed;
    packet.gesture = .capture(g, false);
    packet.time = g.time;
    packet.clock = g.clock;
    packet.hit = g.hit;
    packet.drop = g.drop;
    packet.lost = @intCast(g.lost);
    packet.velocity = g.shotVelocity;
    packet.focus = g.focus;
    packet.spin = launchSpin;
    packet.count = @intCast(g.contactCount);
    @memcpy(packet.contacts[0..g.contactCount], g.contacts[0..g.contactCount]);
    for (0..3) |i| {
        packet.scores[i] = g.scores[i];
        packet.shots[i] = g.shots[i];
        packet.awards[i] = g.awarded[i];
    }
    if (g.phase != .choose) for (g.bodies[0..g.n], 0..) |b, i| {
        packet.poses[i] = b.pose;
        if (b.alive) packet.alive |= @as(u32, 1) << @intCast(i);
    };
    net_write(&packet, @sizeOf(Snapshot));
}
fn sync(g: *r.Game, p: *const Snapshot) void {
    const state: r.State = @fromBackingInt(@intCast(p.phase));
    const m = p.gesture;
    if (state == .walk and g.phase == .choose) {
        g.reset(p.table);
    } else if (state != .choose and (g.phase == .choose or g.table != p.table or g.round != m.round)) {
        g.table = p.table;
        g.round = m.round;
        g.layout();
    }
    const changed = g.phase != state or g.totalShots != m.serial;
    if (changed) {
        g.enter(state);
        pending = null;
        if (state == .rolling) {
            r.sound(1, 0.44 + @sqrt(d.dot(p.velocity, p.velocity)) * 0.041);
            if (r.tracing and p.player == 1) _ = printf("LAN guest confirmed serial=%d strike=%.4f,%.4f spin=%.4f\n", m.serial - 1, @as(f64, m.ox), @as(f64, m.oz), @as(f64, p.spin));
        }
        if (state == .aim) r.sound(0, 0.26);
        if (state == .settle or state == .finish) r.sound(5, 0.66);
        if (r.tracing and state == .finish) _ = printf("LAN guest final=%d/%d/%d shots=%d\n", p.scores[0], p.scores[1], p.scores[2], m.serial);
    }
    g.player = p.player;
    if (p.placed & ~g.placed != 0 and (state == .walk or state == .arrive)) r.sound(8, if (state == .walk) 0.84 else 0.67);
    if (state == .wait and g.time < 0.75 and p.time >= 0.75) r.sound(5, 0.42);
    if (state == .arrive and p.time > 1.35 and p.time < 4.1 and @floor(p.time * 4) > @floor(g.time * 4)) r.sound(6, 0.32);
    g.placed = p.placed;
    g.clock = p.clock;
    g.time = p.time;
    g.totalShots = m.serial;
    // Old host echoes must never move the guest's finger during a pull.
    if (state != .aim or g.player != 1) m.apply(g);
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
    g.gains = .{ 0, 0, 0 };
    for (0..3) |i| {
        g.scores[i] = @intCast(p.scores[i]);
        g.shots[i] = @intCast(p.shots[i]);
        g.awarded[i] = p.awards[i];
        if (p.awards[i] >= 0) g.gains[@intCast(p.awards[i])] += @intCast(i + 1);
    }
    for (g.bodies[0..g.n], 0..) |*b, i| {
        b.pose = p.poses[i];
        b.alive = (p.alive & (@as(u32, 1) << @intCast(i))) != 0;
    }
    const pawn = p.poses[p.player];
    g.velocity = d.v(pawn.vx, pawn.vy, pawn.vz);
    if (r.tracing and changed and state == .settle) {
        // Recompute from the received positions, independently of the host's awards.
        _ = printf(
            "LAN guest round %d shots=%d/%d/%d awards=%d,%d,%d totals=%d/%d/%d nearest=%d,%d,%d alive=%u\n",
            @as(c_int, @intCast(g.round + 1)),
            @as(c_int, g.shots[0]),
            @as(c_int, g.shots[1]),
            @as(c_int, g.shots[2]),
            g.awarded[0],
            g.awarded[1],
            g.awarded[2],
            @as(c_int, g.scores[0]),
            @as(c_int, g.scores[1]),
            @as(c_int, g.scores[2]),
            g.nearest(0),
            g.nearest(1),
            g.nearest(2),
            p.alive & 7,
        );
    }
}
fn guest(g: *r.Game, in: d.Input) void {
    g.contactCount = 0;
    var packet: Snapshot = undefined;
    for (0..8) |_| {
        if (net_read(&packet, @sizeOf(Snapshot)) == 0) break;
        quiet = 0;
        if (!packet.valid()) {
            _ = printf("LAN rejected invalid table snapshot\n");
            stop(g, .failed);
            return;
        }
        sync(g, &packet);
        // Present the launch before draining later motion snapshots. Poses
        // carry the previous resting velocity until the first Jolt step.
        if (g.phase == .rolling and g.time == 0) {
            g.velocity = g.shotVelocity;
            break;
        }
    }
    const consumed = r.toolbar(g, in) or controls.view(g, in);
    if (pending == null) {
        const release = !consumed and g.phase == .aim and g.player == 1 and controls.update(g, in);
        if (release) pending = .capture(g, true);
    }
    // Backpressure or a paused host can delay a shot. Retry until the host
    // advances the serial. Its turn gate accepts a given release exactly once.
    const action = pending orelse Move.capture(g, false);
    net_write(&action, @sizeOf(Move));
}
fn host(g: *r.Game, in: d.Input) void {
    // While the guest aims, update advances the clock and local controls.
    // Apply the remote impulse afterwards, at the same boundary as a local
    // release. The first physics step belongs to the next frame.
    r.update(g, in);
    if (g.phase == .welcome) {
        net_close();
        mode = .solo;
        return;
    }
    var action: Move = undefined;
    for (0..8) |_| {
        if (net_read(&action, @sizeOf(Move)) == 0) break;
        quiet = 0;
        if (g.phase != .aim or g.player != 1 or action.serial != g.totalShots or action.round != g.round) continue;
        if (!action.valid()) {
            _ = printf("LAN rejected invalid shot\n");
            stop(g, .failed);
            return;
        }
        // A paused host still consumes preview cancellations. Releases are
        // retried by the guest until physics resumes and the serial advances.
        if (g.help and action.release == 1) continue;
        if (r.tracing and g.power > 0 and action.power == 0) _ = printf("LAN guest cleared serial=%d strike=%.4f,%.4f\n", action.serial, @as(f64, action.ox), @as(f64, action.oz));
        action.apply(g);
        if (action.release == 1) {
            g.fire(g.aim * d.s(r.launchSpeed(g.power)));
            launchSpin = body_spin(g.bodies[g.player].id);
            if (r.tracing) _ = printf("LAN guest shot accepted serial=%d strike=%.4f,%.4f spin=%.4f\n", action.serial, @as(f64, action.ox), @as(f64, action.oz), @as(f64, launchSpin));
        }
    }
    share(g);
}
pub fn digit(x: f32, y: f32) ?u8 {
    for (0..12) |i| if (@abs(x - (476 + 164 * d.fl(i % 3))) < 74 and @abs(y - (320 + 74 * d.fl(i / 3))) < 33) return @intCast(i);
    return null;
}
pub fn update(g: *r.Game, in: d.Input) void {
    const press = in.pressed != 0;
    if (mode == .solo) {
        if (g.phase == .choose and g.friends and press and !g.help) {
            if (r.inside(in, 461, 606, 312, 72)) {
                const code = net_open(1, 0);
                if (code < 0) {
                    stop(g, .failed);
                    return;
                }
                var n: u32 = @intCast(code);
                for (0..9) |i| {
                    digits[8 - i] = @intCast(n % 10 + 48);
                    n /= 10;
                }
                mode = .waiting;
                age = 0;
                return;
            }
            if (r.inside(in, 819, 606, 312, 72)) {
                mode = .entering;
                length = 0;
                @memset(&digits, ' ');
                return;
            }
        }
        r.update(g, in);
        return;
    }
    const leave = if (in.keys & 1 != 0) !controls.cancellable(g, in) else press and r.inside(in, 76, 54, 100, 56);
    if (!g.help and leave) {
        stop(g, .solo);
        return;
    }
    if (mode == .ended or mode == .failed) {
        if (press or in.keys & 2 != 0) stop(g, .solo);
        return;
    }
    if (mode == .entering) {
        if (press) if (digit(in.pressX, in.pressY)) |i| {
            if (i == 9) {
                if (length > 0) {
                    length -= 1;
                    digits[length] = ' ';
                }
            } else if (i == 11) {
                if (length == 9) {
                    var code: u32 = 0;
                    for (digits) |ch| code = code * 10 + ch - 48;
                    if (net_open(0, code) < 0) {
                        stop(g, .failed);
                        return;
                    }
                    mode = .joining;
                    age = 0;
                }
            } else if (length < 9) {
                digits[length] = if (i == 10) '0' else 49 + i;
                length += 1;
            }
        };
        return;
    }
    const state = net_status();
    age += in.dt;
    if (g.phase == .finish and (state < 0 or quiet > 22)) {
        net_close();
        mode = .ended;
        return;
    }
    if (state < 0 or (state == 0 and age > (if (mode == .waiting) @as(f32, 150) else 16))) {
        stop(g, .failed);
        return;
    }
    if (state == 0) {
        g.clock += in.dt;
        return;
    }
    if (mode == .waiting or mode == .joining) {
        mode = if (mode == .waiting) .host else .guest;
        g.role = if (mode == .host) 1 else 2;
        g.enter(.choose);
        quiet = 0;
        r.sound(5, 0.5);
    }
    quiet += in.dt;
    if (quiet > 22) {
        stop(g, .failed);
        return;
    }
    const choosing = g.phase == .choose;
    if (mode == .guest) guest(g, in) else host(g, in);
    if (r.tracing and choosing and g.phase == .walk) _ = printf("LAN table=%u bodies=%u\n", @as(u32, @intCast(g.table)), @as(u32, @intCast(g.n)));
}
