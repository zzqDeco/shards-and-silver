// Version 3 wire format. Both peers are little-endian Apple ARM64.
// Do not transmit Game, pointers, padding, native enums or uninitialised fields.
const d = @import("draw.zig");
const r = @import("rules.zig");
extern fn net_open(server: c_int, code: u32) c_int;
extern fn net_status() c_int;
extern fn net_read(p: *anyopaque, n: u32) c_int;
extern fn net_write(p: *const anyopaque, n: u32) c_int;
extern fn net_close() void;
extern fn printf([*:0]const u8, ...) c_int;
pub const Mode = enum { solo, waiting, entering, joining, host, guest, failed, ended };
pub var mode: Mode = .solo;
pub var digits = [_]u8{ ' ', ' ', ' ', ' ', ' ', ' ', ' ', ' ', ' ' };
var length: usize = 0;
var age: f32 = 0;
var quiet: f32 = 0;
var shotPending = false;
const Snapshot = extern struct {
    phase: u32,
    table: u32,
    round: u32,
    player: u32,
    serial: u32,
    scores: [3]u32,
    shots: [3]u32,
    awards: [3]i32,
    alive: u32,
    time: f32,
    clock: f32,
    power: f32,
    dx: f32,
    dz: f32,
    hit: f32,
    drop: f32,
    lost: u32,
    poses: [22]d.Pose,
};
const Move = extern struct { serial: u32, round: u32, dx: f32, dz: f32, power: f32, release: u32 };
var move: Move = undefined;
fn stop(g: *r.Game, m: Mode) void {
    net_close();
    mode = m;
    age = 0;
    quiet = 0;
    g.role = 0;
    g.help = false;
    g.enter(.choose);
}
fn share(g: *const r.Game) void {
    var packet: Snapshot = undefined;
    @memset(@as([*]u8, @ptrCast(&packet))[0..@sizeOf(Snapshot)], 0);
    packet.phase = @intCast(@backingInt(g.phase));
    packet.table = @intCast(g.table);
    packet.round = @intCast(g.round);
    packet.player = @intCast(g.player);
    packet.serial = @intCast(g.totalShots);
    packet.time = g.time;
    packet.clock = g.clock;
    packet.power = g.power;
    packet.dx = g.aim[0];
    packet.dz = g.aim[2];
    packet.hit = g.hit;
    packet.drop = g.drop;
    packet.lost = @intCast(g.lost);
    for (0..3) |i| {
        packet.scores[i] = g.scores[i];
        packet.shots[i] = g.shots[i];
        packet.awards[i] = g.awarded[i];
    }
    if (g.phase != .choose) for (g.bodies[0..g.n], 0..) |b, i| {
        packet.poses[i] = b.pose;
        if (b.alive) packet.alive |= @as(u32, 1) << @intCast(i);
    };
    _ = net_write(&packet, @sizeOf(Snapshot));
}
fn sync(g: *r.Game, p: *const Snapshot) bool {
    if (p.phase < 1 or p.phase > 7 or p.table > 1 or p.player > 2 or p.round > 2 or p.serial > 27 or p.lost > 5) return false;
    if (!(@abs(p.time) < 1e7 and @abs(p.clock) < 1e7 and @abs(p.power) <= 1 and @abs(p.dx) <= 1.01 and @abs(p.dz) <= 1.01 and @abs(p.hit) <= 1 and @abs(p.drop) < 2)) return false;
    for (0..3) |i| if (p.scores[i] > 18 or p.shots[i] > 3 or p.awards[i] < -1 or p.awards[i] > 2) return false;
    for (p.poses) |a| if (!(@abs(a.x) < 100 and @abs(a.y) < 100 and @abs(a.z) < 100 and @abs(a.qx) <= 1.01 and @abs(a.qy) <= 1.01 and @abs(a.qz) <= 1.01 and @abs(a.qw) <= 1.01)) return false;
    const state: r.State = @fromBackingInt(@intCast(p.phase));
    if (state != .choose and (g.phase == .choose or g.table != p.table or g.round != p.round or g.n == 0)) {
        g.table = p.table;
        g.round = p.round;
        g.layout();
    }
    if (g.phase != state or g.totalShots != p.serial) {
        g.enter(state);
        shotPending = false;
        if (state == .rolling) r.sound(1, 0.45);
        if (state == .settle or state == .finish) r.sound(5, 0.66);
        if (state == .finish) _ = printf("LAN guest final=%d/%d/%d shots=%d\n", p.scores[0], p.scores[1], p.scores[2], p.serial);
    }
    g.player = p.player;
    g.clock = p.clock;
    g.time = p.time;
    g.totalShots = p.serial;
    if (!g.drag) {
        g.power = p.power;
        g.aim = d.v(p.dx, 0, p.dz);
    }
    if (p.hit > g.hit + 0.2) r.sound(2, 0.36);
    g.hit = p.hit;
    g.drop = p.drop;
    g.lost = p.lost;
    for (0..3) |i| {
        g.scores[i] = @intCast(p.scores[i]);
        g.shots[i] = @intCast(p.shots[i]);
        g.awarded[i] = p.awards[i];
    }
    for (g.bodies[0..g.n], 0..) |*b, i| {
        b.pose = p.poses[i];
        b.alive = (p.alive & (@as(u32, 1) << @intCast(i))) != 0;
    }
    return true;
}
fn guest(g: *r.Game, in: d.Input) void {
    var packet: Snapshot = undefined;
    for (0..8) |_| {
        if (net_read(&packet, @sizeOf(Snapshot)) == 0) break;
        quiet = 0;
        if (!sync(g, &packet)) {
            stop(g, .failed);
            return;
        }
    }
    if (in.keys & 4 != 0 or (in.pressed != 0 and r.inside(in, 1216, 54, 60, 56))) {
        g.muted = !g.muted;
        r.sound_mute(@intFromBool(g.muted));
        return;
    }
    if (in.keys & 8 != 0 or (in.pressed != 0 and r.inside(in, 1146, 54, 61, 56)) or g.help) {
        if (in.pressed != 0 or in.keys & 8 != 0) g.help = !g.help;
        g.drag = false;
        const idle = Move{ .serial = 99, .round = 0, .dx = 0, .dz = 0, .power = 0, .release = 0 };
        _ = net_write(&idle, @sizeOf(Move));
        return;
    }
    if (!shotPending) {
        move = .{ .serial = @intCast(g.totalShots), .round = @intCast(g.round), .dx = 0, .dz = 0, .power = 0, .release = 0 };
        if (g.phase == .aim and g.player == 1) {
            if (in.pressed != 0) {
                g.start = .{ .x = in.pressX, .y = in.pressY };
                g.drag = true;
            }
            if (in.cancel != 0) g.drag = false;
            if (g.drag) {
                g.pull(in);
                move.dx = g.aim[0];
                move.dz = g.aim[2];
                move.power = g.power;
                if (in.released != 0) {
                    g.drag = false;
                    if (g.power > 0.035) {
                        move.release = 1;
                        shotPending = true;
                    }
                }
            }
        }
    }
    // Continue repeating an unacknowledged release. Host accepts it once per serial.
    _ = net_write(&move, @sizeOf(Move));
}
fn host(g: *r.Game, in: d.Input) void {
    var action: Move = undefined;
    for (0..8) |_| {
        if (net_read(&action, @sizeOf(Move)) == 0) break;
        quiet = 0;
        if (g.phase != .aim or g.player != 1 or action.serial != g.totalShots or action.round != g.round or g.help) continue;
        if (!(@abs(action.dx) <= 1.01 and @abs(action.dz) <= 1.01 and action.power >= 0 and action.power <= 1)) continue;
        g.power = action.power;
        g.aim = d.norm(d.v(action.dx, 0, action.dz));
        if (action.release == 1 and g.power > 0.035 and d.dot(g.aim, g.aim) > 0.99) {
            _ = printf("LAN guest shot accepted serial=%d\n", action.serial);
            g.fire(g.aim * d.s(0.7 + 9.8 * g.power));
        }
    }
    r.update(g, in);
    if (g.phase == .welcome) {
        net_close();
        mode = .solo;
        g.role = 0;
        return;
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
        if (g.phase == .choose and press and !g.help and @abs(in.y - 606) < 36) {
            if (@abs(in.x - 461) < 156) {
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
            if (@abs(in.x - 819) < 156) {
                mode = .entering;
                length = 0;
                @memset(&digits, ' ');
                return;
            }
        }
        r.update(g, in);
        return;
    }
    if ((press and r.inside(in, 76, 54, 100, 56)) or in.keys & 1 != 0) {
        stop(g, .solo);
        return;
    }
    if (mode == .ended) {
        if (press or in.keys & 2 != 0) stop(g, .solo);
        return;
    }
    if (mode == .failed) {
        if (press or in.keys & 2 != 0) stop(g, .solo);
        return;
    }
    if (mode == .entering) {
        if (press) if (digit(in.x, in.y)) |i| {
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
        shotPending = false;
        r.sound(5, 0.5);
    }
    quiet += in.dt;
    if (quiet > 22) {
        stop(g, .failed);
        return;
    }
    if (mode == .guest) guest(g, in) else host(g, in);
}
