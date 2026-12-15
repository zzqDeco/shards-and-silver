const ui = @import("ui.zig");
const shapes = @import("shapes.zig");
const room = @import("layout.zig");
const inputDriver = @import("controls.zig");
const d = @import("draw.zig");
const v = d.v;
const s = d.s;
const fl = d.fl;
const V = d.V;
extern fn physics_clear() void;
extern fn body_add(c_int, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32) c_int;
extern fn body_read(c_int, *d.Pose) void;
extern fn body_place(c_int, f32, f32, f32, f32) void;
extern fn body_drop(c_int) void;
extern fn body_launch(c_int, f32, f32, f32, f32) void;
extern fn physics_step() c_int;
extern fn body_hits([*]d.Hit) c_int;
pub extern fn sound(c_int, f32) void;
pub extern fn sound_mute(c_int) void;
extern fn printf([*:0]const u8, ...) c_int;
pub const State = enum(c_int) { welcome, choose, walk, arrive, aim, rolling, settle, finish, buy, wait, opening, returning, setting };
pub const stepsPerSecond = 120;
pub const openSeconds = 5.0;
pub const walkSeconds = 1.94;
pub const placeTime = walkSeconds - 0.32;
pub const returnSeconds = 5.55;
pub const arriveSeconds = 2.38;
pub const setSeconds = 2.54;
pub const propTime = 1.25;
pub const sceneScale = room.scale;
pub fn arriveTime(g: *const Game, seat: usize) f32 {
    return 1.67 + 0.32 * fl(arrivalIndex(g, seat));
}
pub fn arrivalIndex(g: *const Game, seat: usize) usize {
    return seat - @as(usize, @intFromBool(seat > g.localPlayer()));
}
pub const Kind = enum { crest, coin, cup, log, shard };
pub const Body = struct {
    id: c_int,
    kind: Kind,
    local: usize = 0, // index within the entity group
    dim: V,
    pose: d.Pose,
    alive: bool = true,
    pub fn pos(b: Body) V {
        return b.pose.pos();
    }
};
pub const sides = [_]f32{ -1, 1 };
pub const colors = [_]u32{ 0x29d5bc, 0xff694e, 0x8e92ff };
const i18n = @import("i18n.zig");
// Bar coordinates start on the long worktop opposite the keeper.
// +X runs towards the front door, +Z faces out into the room.
pub const bar = room.bar;
pub const barSeat = room.barSeat;
pub const radius = 0.36;
pub const coinHalf = 0.066;
pub const crestHalf = 0.1;
pub const halfW = room.halfW;
pub const halfL = room.halfL;
pub const seats = [_]V{ v(0, room.floor, halfL + 1.32), v(0, room.floor, -halfL - 1.37), v(halfW + 1.12, room.floor, 0) };
// Physics, input rays and HUD stay in table space. Rotate the room around the local chair.
fn seatYaw(g: *const Game) f32 {
    return switch (g.localPlayer()) {
        0 => 0,
        1 => d.pi,
        2 => -d.pi * 0.5,
        else => unreachable,
    };
}
pub fn stageYaw(g: *const Game) f32 {
    return seatYaw(g) + if (g.inn.mode == .online) @import("inn.zig").onlineYaw else 0;
}
pub fn stage(g: *const Game) d.T {
    if (g.inn.mode == .online) return @import("inn.zig").onlineTable.yaw(seatYaw(g));
    const edge: f32 = if (g.localPlayer() == 2) halfW else halfL;
    return room.tableEdge.move(0, 0, -edge * sceneScale).yaw(stageYaw(g)).scale(sceneScale);
}
pub fn boardPoint(g: *const Game, p: V) V {
    const t = stage(g);
    const a = p - t.p;
    return v(d.dot(a, t.x), d.dot(a, t.y), d.dot(a, t.z)) * s(1 / (d.dot(t.x, t.x)));
}
pub fn launchSpeed(power: f32) f32 {
    // Leave short and medium strokes alone. Only the last quarter
    // of travel adds speed, peaking at 12.15 instead of 11.7.
    const boost = @max(0, (power - 0.75) * 4);
    return 0.7 + 11.0 * power + 0.45 * boost * boost;
}
pub fn tracing() bool {
    const root = @import("root");
    return @hasDecl(root, "replay") and root.replay;
}
pub const coinValues = [_]u8{ 1, 1, 3, 1 };
pub const coinRadii = [_]f32{ 0.283, 0.283, 0.435, 0.283 };
pub const coinStart = 3;
pub const tokenCount = coinStart + coinValues.len;
const cupStart = tokenCount;
pub const shardStart = cupStart + 3;
pub const shardWidths = [_]f32{ shapes.shortWidth, shapes.longWidth, shapes.shortWidth };
pub const logStart = shardStart + shardWidths.len;
pub const bodyCount = logStart + maps[0].timbers.len;
pub fn groupStart(kind: Kind) usize {
    return switch (kind) {
        .crest => 0,
        .coin => coinStart,
        .cup => cupStart,
        .shard => shardStart,
        .log => logStart,
    };
}
pub fn coinIndex(i: usize) usize {
    return coinStart + i;
}
pub fn propIndex(i: usize) usize {
    return shardStart + i;
}
pub fn timberIndex(i: usize) usize {
    return logStart + i;
}
pub fn cupIndex(i: usize) usize {
    return cupStart + i;
}
pub fn cupAngle(table: usize, i: usize) f32 {
    return switch (i) {
        0 => if (table == 0) -0.24 else 0.19,
        1 => 2.65,
        2 => 1.1,
        else => unreachable,
    };
}
pub fn cupAnchor(table: usize, i: usize) d.T {
    return (d.T{ .p = maps[table].mugs[i] }).yaw(cupAngle(table, i));
}
pub const Joinery = enum { pier, arch, crown, beam, parapet, span };
pub const Timber = struct { p: V, dim: V, yaw: f32, style: Joinery };
fn timber(style: Joinery, x: f32, support: f32, z: f32, dim: V, yaw: f32) Timber {
    return .{ .style = style, .p = v(x, support + dim[1] / 2, z), .dim = dim, .yaw = yaw };
}
pub const SeatMap = struct {
    // Offset from each player's own chair onto the playing surface.
    start: [3]V,
    coins: [3][coinValues.len]V,
    timbers: [12]Timber,
    shards: [shardWidths.len]V,
    mugs: [3]V,
};
pub const maps = [2]SeatMap{
    .{
        .start = .{ v(-0.55, 0, -2.753), v(-2.72, 0, 3.80), v(-2.925, 0, -0.25) },
        .coins = .{
            .{ v(-5.49, coinHalf, -0.39), v(0.92, coinHalf, -0.57), v(-0.55, coinHalf, -2.05), v(3.44, coinHalf, -0.72) },
            .{ v(5.58, coinHalf, 2.70), v(1.343, coinHalf, 0.33), v(-1.57, coinHalf, -2.19), v(-4.89, coinHalf, 1.29) },
            .{ v(-0.44, coinHalf, -1.75), v(4.67, coinHalf, -1.37), v(-3.88, coinHalf, 1.57), v(1.95, coinHalf, 1.29) },
        },
        .mugs = .{ v(1.93, shapes.cupBase, 3.815), v(-1.76, shapes.cupBase, -3.845), v(6.82, shapes.cupBase, 1.70) },
        .shards = .{ v(-2.73, -0.49, 3.34), v(-3.92, 0.29, -3.67), v(5.22, 0.63, -2.69) },
        .timbers = .{
            // Gatehouse. The lower beam clears the direct lane to the far seat.
            timber(.pier, -1.62, 0.0, -0.15, v(0.46, 0.56, 0.56), -0.13),
            timber(.pier, 0.57, 0.0, 0.23, v(0.47, 0.56, 0.59), -0.23),
            timber(.arch, -0.52, 0.56, 0.04, v(3.27, 0.22, 0.61), -0.175),
            timber(.pier, -1.55, 0.78, -0.14, v(0.42, 0.34, 0.46), -0.09),
            timber(.pier, 0.52, 0.78, 0.22, v(0.36, 0.34, 0.45), -0.27),
            timber(.crown, -0.71, 1.12, 0.01, v(2.99, 0.20, 0.38), -0.13),
            // The east tower steps sideways as it rises.
            timber(.beam, 3.48, 0.0, 1.30, v(0.96, 0.30, 0.67), 0.44),
            timber(.beam, 4.48, 0.0, 0.84, v(0.85, 0.30, 0.74), 0.34),
            timber(.beam, 4.00, 0.3, 1.05, v(2.34, 0.24, 0.58), 0.43),
            timber(.beam, 4.22, 0.54, 0.95, v(1.47, 0.27, 0.51), 0.54),
            timber(.parapet, 3.91, 0.81, 1.10, v(0.48, 0.26, 0.41), 0.62),
            timber(.parapet, 4.61, 0.81, 0.72, v(0.43, 0.26, 0.38), 0.33),
        },
    },
    .{
        .start = .{ v(0.28, 0, -2.723), v(-0.11, 0, 2.853), v(-2.935, 0, 1.93) },
        .coins = .{
            .{ v(5.27, coinHalf, 0.87), v(0.05, coinHalf, -1.40), v(-2.45, coinHalf, -1.39), v(-4.28, coinHalf, 1.96) },
            .{ v(3.137, coinHalf, 1.20), v(-4.51, coinHalf, 2.19), v(2.23, coinHalf, -1.50), v(-0.82, coinHalf, -2.25) },
            .{ v(-0.22, coinHalf, -1.69), v(-4.20, coinHalf, -1.07), v(4.94, coinHalf, 1.32), v(-2.72, coinHalf, 2.40) },
        },
        .mugs = .{ v(2.23, shapes.cupBase, 3.895), v(-1.41, shapes.cupBase, -3.855), v(6.68, shapes.cupBase, -0.63) },
        .shards = .{ v(-2.11, -0.32, 3.69), v(2.84, -0.11, -3.15), v(4.11, 0.67, 2.71) },
        .timbers = .{
            // Two oblique spans rest on one common pier. Either side is open.
            timber(.pier, -2.34, 0.0, 1.12, v(0.52, 0.50, 0.64), 0.75),
            timber(.pier, 0.04, 0.0, -0.37, v(0.94, 0.50, 0.55), 0.03),
            timber(.span, -1.48, 0.5, 0.535, v(3.10, 0.20, 0.58), 0.60),
            timber(.pier, 2.50, 0.0, 0.71, v(0.49, 0.50, 0.57), -0.35),
            timber(.span, 1.586, 0.5, 0.29, v(3.05, 0.20, 0.61), -0.43),
            timber(.beam, -2.27, 0.7, 1.08, v(0.83, 0.26, 0.42), -0.90),
            timber(.beam, 0.05, 0.7, -0.22, v(0.99, 0.26, 0.55), -0.08),
            timber(.beam, 2.40, 0.7, 0.66, v(0.96, 0.26, 0.41), 1.12),
            // A broken landing on the far bank.
            timber(.beam, -4.56, 0.0, -1.85, v(0.88, 0.38, 0.49), -1.16),
            timber(.beam, -3.57, 0.0, -2.22, v(0.79, 0.38, 0.52), -1.31),
            timber(.span, -4.02, 0.38, -2.04, v(2.18, 0.26, 0.62), 0.36),
            timber(.beam, -3.64, 0.64, -2.17, v(0.96, 0.25, 0.40), 0.17),
        },
    },
};
pub fn spawn(table: usize, i: usize) V {
    const position = seats[i] + maps[table].start[i];
    return v(position[0], crestHalf, position[2]);
}
pub const Game = struct {
    camera: @import("camera.zig").State = .{},
    effects: @import("effects.zig").State = .{},
    inn: @import("inn.zig").State = .{},
    training: bool = false,
    practiceSeat: usize = 0,
    windup: @import("knights.zig").Windup = .{},
    net: @import("online.zig").State = .{},
    role: u8 = 0, // 0 at the bar, otherwise seat + 1
    players: usize = 3,
    phase: State = .opening,
    time: f32 = 0,
    clock: f32 = 0,
    table: usize = 0,
    round: usize = 0,
    player: usize = 0,
    shots: [3]u8 = .{ 0, 0, 0 },
    scores: [3]u8 = .{ 0, 0, 0 },
    awarded: [coinValues.len]i32 = @splat(-1),
    gains: [3]u8 = .{ 0, 0, 0 },
    bodies: [bodyCount]Body = undefined,
    n: usize = 0,
    tick: f32 = 0,
    drag: bool = false,
    start: d.Point = .{ .x = 0, .y = 0 },
    aim: V = d.zero,
    power: f32 = 0,
    help: bool = false,
    muted: bool = false,
    language: ?i18n.Language = null,
    hit: f32 = 0,
    drop: f32 = 0,
    lost: usize = 0,
    controls: inputDriver.State = .{},
    strike: V = d.zero,
    shotVelocity: V = d.zero,
    velocity: V = d.zero,
    contacts: [8]d.Hit = @splat(.{}),
    contactCount: usize = 0,
    focus: V = d.zero,
    placed: u32 = 0,
    joining: bool = false,
    leftFrom: State = .welcome,
    leftAt: f32 = 0,
    nextTable: usize = 0,
    totalShots: usize = 0,
    pub fn localPlayer(g: *const Game) usize {
        return if (g.training) g.practiceSeat else if (g.role == 0) 0 else g.role - 1;
    }
    pub fn turningBack(g: *const Game) bool {
        return g.leftFrom == .walk and g.leftAt < placeTime;
    }
    pub fn returnDuration(g: *const Game) f32 {
        return if (g.turningBack()) g.leftAt + 1.13 else returnSeconds;
    }
    pub fn locale(g: *const Game) i18n.Language {
        return g.language orelse .en;
    }
    pub fn words(g: *const Game) *const i18n.Copy {
        return g.locale().copy();
    }
    pub fn enter(g: *Game, state: State) void {
        if (state == .welcome) {
            g.* = .{ .inn = if (g.phase == .returning) .atBar() else if (g.phase == .opening) .{} else g.inn, .net = g.net, .phase = .welcome, .clock = g.clock, .muted = g.muted, .language = g.language, .nextTable = g.nextTable };
            return;
        }
        if (state == .returning) {
            g.leftFrom = g.phase;
            g.leftAt = g.time;
        }
        g.camera.enter(g, state);
        g.phase = state;
        g.help = false;
        g.controls.reset();
        if (state == .aim) {
            g.strike = d.zero;
            g.velocity = d.zero;
        }
        g.time = 0;
        g.drag = false;
        g.power = 0;
        g.aim = d.zero;
    }
    fn remote(g: *const Game) bool {
        return g.role >= 2 or g.net.mode == .guest;
    }
    fn add(g: *Game, kind: Kind, p: V, size: V, yaw: f32, mass: f32, fr: f32, re: f32) void {
        const shape: c_int = switch (kind) {
            .crest, .coin => 1,
            .cup => 2,
            .shard => 3,
            else => 0,
        };
        const id: c_int = if (g.remote()) @intCast(g.n + 1) else body_add(shape, p[0], p[1], p[2], size[0], size[1], size[2], yaw, mass, fr, re);
        g.bodies[g.n] = .{ .id = id, .kind = kind, .local = g.n - groupStart(kind), .dim = size, .pose = .{ .x = p[0], .y = p[1], .z = p[2], .qx = 0, .qy = @sin(yaw * 0.5), .qz = 0, .qw = @cos(yaw * 0.5), .speed = 0 } };
        g.n += 1;
    }
    fn addCup(g: *Game, i: usize) void {
        g.add(.cup, maps[g.table].mugs[i], v(shapes.cupRadius, 2 * shapes.cupBase, shapes.cupRadius), cupAngle(g.table, i), 0.98, 0.45, 0.26);
    }
    pub fn prepare(g: *Game) void {
        if (!g.remote()) physics_clear();
        g.n = 0;
        g.placed = 0;
        g.tick = 0;
        g.drop = 0;
        g.hit = 0;
        g.contactCount = 0;
        g.shots = .{ 0, 0, 0 };
        g.player = if (g.training) g.localPlayer() else g.round % g.players;
        g.gains = .{ 0, 0, 0 };
        g.awarded = @splat(-1);
        if (!g.remote()) _ = body_add(0, 0, -0.20, 0, halfW * 2, 0.40, halfL * 2, 0, 0, 0.34, 0.02);
        const map = maps[g.table];
        for (0..3) |i| g.add(.crest, spawn(g.table, i), v(radius, 2 * crestHalf, radius), 0, 1.15, 0.195, 0.53);
        for (map.coins[g.round], coinRadii) |p, rad| {
            g.add(.coin, p, v(rad, 2 * coinHalf, rad), 0, 0.50 * rad * rad / (0.283 * 0.283), 0.29, 0.42);
        }
        for (0..3) |i| g.addCup(i);
        for (map.shards, 0..) |p, i| g.add(.shard, v(p[0], shapes.height / 2, p[2]), v(shardWidths[i], shapes.height, shapes.depth), p[1], 0, 0.17, 0.91);
        for (map.timbers) |wood| {
            const size = wood.dim;
            const volume = size[0] * size[1] * size[2];
            g.add(.log, wood.p, size, wood.yaw, volume * 2.0, 0.48, 0.25);
        }
    }
    // Preserve network body indices while removing both shapes of the empty seat.
    fn leaveEmpty(g: *Game) void {
        for (0..3) |id| {
            if (if (g.training) id == g.localPlayer() else id < g.players) continue;
            for ([_]usize{ id, cupIndex(id) }) |i| {
                const body = &g.bodies[i];
                if (!g.remote()) body_drop(body.id);
                body.alive = false;
            }
        }
    }
    pub fn beginMatch(g: *Game, count: usize) void {
        // The lobby never borrows a body from a local warm-up.
        g.players = count;
        g.prepare();
        g.leaveEmpty();
        g.putDown(g.localPlayer());
        g.enter(.arrive);
        sound(5, 0.42);
    }
    pub fn layout(g: *Game) void {
        g.prepare();
        g.leaveEmpty();
        if (g.training) g.putDown(g.localPlayer()) else for (0..g.players) |i| g.putDown(i);
    }
    pub fn restart(g: *Game) void {
        g.table = 1 - g.table;
        g.nextTable = 1 - g.table;
        g.round = 0;
        g.totalShots = 0;
        g.scores = @splat(0);
        g.layout();
        g.enter(.setting);
    }
    pub fn reset(g: *Game, table: usize) void {
        g.* = .{ .inn = g.inn, .net = g.net, .clock = g.clock, .role = g.role, .table = table, .nextTable = 1 - table, .muted = g.muted, .language = g.language, .players = g.players };
        g.prepare();
        g.enter(.walk);
    }
    pub fn seated(g: *const Game, i: usize) bool {
        return g.placed & (@as(u32, 1) << @intCast(i)) != 0;
    }
    pub fn putDown(g: *Game, i: usize) void {
        const cup = &g.bodies[cupIndex(i)];
        const at = maps[g.table].mugs[i];
        const yaw = cupAngle(g.table, i);
        if (!g.remote()) {
            body_place(cup.id, at[0], at[1], at[2], yaw);
            body_read(cup.id, &cup.pose);
        }
        g.placed |= @as(u32, 1) << @intCast(i);
        const delta = cup.pos() - at;
        if (tracing()) _ = printf("cup landing table=%d seat=%d body=%d positionError=%.6f yaw=%.3f\n", @as(c_int, @intCast(g.table)), @as(c_int, @intCast(i)), cup.id, @as(f64, @sqrt(d.dot(delta, delta))), @as(f64, yaw));
    }
    fn refresh(g: *Game) void {
        for (g.bodies[0..g.n], 0..) |*b, i| {
            if (!b.alive) continue;
            body_read(b.id, &b.pose);
            if (b.pose.y < -0.5 or @abs(b.pose.x) > halfW + 0.55 or @abs(b.pose.z) > halfL + 0.55) {
                b.alive = false;
                body_drop(b.id);
                if (i < cupStart) {
                    g.lost = i;
                    g.drop = 1.35;
                    sound(4, 0.55);
                }
            }
        }
    }
    pub fn coins(g: *const Game) []const Body {
        return g.bodies[coinStart..cupStart];
    }
    pub fn editCoins(g: *Game) []Body {
        return g.bodies[coinStart..cupStart];
    }
    pub fn props(g: *const Game) []const Body {
        return g.bodies[shardStart..logStart];
    }
    pub fn timbers(g: *const Game) []const Body {
        return g.bodies[logStart..];
    }
    pub fn nearest(g: *const Game, coin: usize) i32 {
        if (!g.coins()[coin].alive) return -1;
        const p = g.coins()[coin].pos();
        var best: f32 = 1.0e8;
        var result: i32 = -1;
        for (g.bodies[0..g.players], 0..) |b, i| {
            if (!b.alive) continue;
            const delta = (b.pos() - p) * v(1, 0, 1);
            const dist = d.dot(delta, delta);
            if (dist < best) {
                best = dist;
                result = @intCast(i);
            } else if (dist == best) result = -1;
        }
        return result;
    }
    pub fn anyCoin(g: *const Game) bool {
        for (g.coins()) |b| if (b.alive) return true;
        return false;
    }
    pub fn advance(g: *Game) void {
        if (g.training) {
            if (!g.bodies[g.player].alive or !g.anyCoin()) g.layout();
            g.enter(.aim);
            return;
        }
        // Spent crests still contest silver. Count those on the table, not turns.
        var survivors: usize = 0;
        for (g.bodies[0..g.players]) |b| survivors += @intFromBool(b.alive);
        if (survivors > 1 and g.anyCoin()) for (1..g.players + 1) |n| {
            const next = (g.player + n) % g.players;
            if (g.bodies[next].alive and g.shots[next] < 3) {
                g.player = next;
                g.enter(.aim);
                sound(0, 0.26);
                return;
            }
        };
        for (coinValues, 0..) |amount, i| {
            g.awarded[i] = g.nearest(i);
            if (g.awarded[i] >= 0) {
                const p: usize = @intCast(g.awarded[i]);
                g.gains[p] += amount;
                g.scores[p] += amount;
            }
        }
        g.enter(.settle);
        sound(5, 0.75);
        if (tracing()) _ = printf("round %d shots=%d/%d/%d awards=%d,%d,%d,%d totals=%d/%d/%d\n", @as(c_int, @intCast(g.round + 1)), @as(c_int, g.shots[0]), @as(c_int, g.shots[1]), @as(c_int, g.shots[2]), g.awarded[0], g.awarded[1], g.awarded[2], g.awarded[3], @as(c_int, g.scores[0]), @as(c_int, g.scores[1]), @as(c_int, g.scores[2]));
    }
    pub fn highScore(g: *const Game) u8 {
        var high: u8 = 0;
        for (g.scores[0..g.players]) |score| high = @max(high, score);
        return high;
    }
    pub fn winner(g: *const Game) i32 {
        const high = g.highScore();
        var win: i32 = -1;
        for (g.scores[0..g.players], 0..) |val, i| if (val == high) {
            if (win >= 0) return -1;
            win = @intCast(i);
        };
        return win;
    }
    pub fn fire(g: *Game, velocity: V) void {
        const b = g.bodies[g.player];
        if (!g.training) {
            g.shots[g.player] += 1;
            g.totalShots += 1;
        }
        body_launch(b.id, velocity[0], velocity[2], g.strike[0], g.strike[2]);
        g.shotVelocity = velocity;
        g.velocity = velocity;
        g.focus = b.pos();
        sound(1, 0.44 + @sqrt(d.dot(velocity, velocity)) * 0.041);
        g.enter(.rolling);
        if (tracing()) _ = printf("launch player=%d serial=%d contact=(%.3f,%.3f) speed=%.3f\n", @as(c_int, @intCast(g.player)), @as(c_int, @intCast(g.totalShots)), @as(f64, g.strike[0]), @as(f64, g.strike[2]), @as(f64, @sqrt(d.dot(velocity, velocity))));
    }
    pub fn move(g: *Game, dt: f32) void {
        g.tick += dt;
        while (g.tick >= 1.0 / @as(f32, stepsPerSecond)) {
            g.tick -= 1.0 / @as(f32, stepsPerSecond);
            const active = physics_step();
            g.refresh();
            const p = g.bodies[g.player].pose;
            g.velocity = v(p.vx, p.vy, p.vz);
            var batch: [8]d.Hit = undefined;
            const count: usize = @intCast(body_hits(&batch));
            for (batch[0..count]) |hit| {
                if (g.contactCount < g.contacts.len) {
                    g.contacts[g.contactCount] = hit;
                    g.contactCount += 1;
                }
                const weight = @min(1, hit.speed * 0.24);
                if (weight > g.hit) {
                    g.focus = hit.pos();
                    g.hit = weight;
                }
            }
            if (active == 0) {
                g.tick = 0;
                g.advance();
                return;
            }
        }
    }
};
pub fn toolbar(g: *Game, input: d.Input) bool {
    const press = input.pressed != 0;
    if (g.help) {
        if (press or input.keys & 11 != 0) g.help = false;
        return true;
    }
    const volume = press and ui.mute.hot(input);
    if (input.keys & 4 != 0 or volume) {
        g.muted = !g.muted;
        sound_mute(@intFromBool(g.muted));
        if (volume) return true;
    }
    if (input.keys & 8 != 0 or (press and ui.help.hot(input))) {
        g.help = true;
        if (g.phase == .aim and g.player == g.localPlayer()) inputDriver.cancel(g);
        sound(0, 0.5);
        return true;
    }
    return false;
}
fn crossed(g: *const Game, dt: f32, time: f32) bool {
    return g.time >= time and g.time - dt < time;
}
fn footsteps(g: *const Game, dt: f32, start: f32, end: f32) void {
    const step = (g.time - start) / 0.46;
    if (step >= 0 and g.time < end and @floor(step) > @floor(step - dt / 0.46)) sound(16, 0.43);
}
pub fn update(g: *Game, input: d.Input) void {
    const dt = input.dt;
    const press = input.pressed != 0;
    const confirm = input.keys & 2 != 0;
    g.clock += dt;
    g.contactCount = 0;
    if (g.phase == .opening or g.phase == .returning) {
        g.time += dt;
        if (g.phase == .opening) {
            for ([_]f32{ 0.18, 0.69, 1.02, 2.03, 2.50, 2.94, 3.38, 3.82 }) |t| if (crossed(g, dt, t)) sound(16, 0.41);
            if (crossed(g, dt, 1.18)) sound(12, 0.6);
            if (crossed(g, dt, 1.32)) sound(13, 0.52);
            if (crossed(g, dt, 2.38) or crossed(g, dt, 4.95)) sound(14, 0.44);

            if (g.time >= openSeconds) g.enter(.welcome);
        } else {
            const duration = g.returnDuration();
            if ((!g.turningBack() and crossed(g, dt, 0.4)) or crossed(g, dt, duration - 0.91)) sound(15, 0.52);
            footsteps(g, dt, if (g.turningBack()) 0 else 2.20, duration - 1.13);
            if (g.time >= duration) g.enter(.welcome);
        }
        return;
    }
    if (g.phase == .setting) {
        g.time += dt;
        for (g.bodies[0..g.n], 0..) |b, i| {
            if (!b.alive or b.kind == .cup or !crossed(g, dt, @import("staging.zig").land(g, i))) continue;
            switch (b.kind) {
                .shard => if (b.local == 0) sound(11, 0.85),
                .coin => sound(2, 0.46),
                .log => if (b.local == 0 or b.local == 5 or b.local == maps[g.table].timbers.len - 1) sound(3, 0.31),
                .crest => sound(9, 0.40),
                .cup => unreachable,
            }
        }
        if (g.time >= setSeconds) {
            g.enter(.aim);
            sound(0, 0.60);
        }
        return;
    }
    const menu = g.phase != .buy and g.phase != .choose;
    if (menu and toolbar(g, input)) return;
    const cancelled = inputDriver.cancelRequested(g, input);
    if (!cancelled and (input.keys & 1 != 0 or (g.phase != .welcome and menu and press and ui.back.hot(input)))) {
        if (g.phase == .welcome) {
            if (!g.inn.back()) d.scene.out.quit = 1;
            return;
        }
        g.enter(if (g.phase == .buy or g.phase == .choose) .welcome else .returning);
        sound(0, 0.55);
        return;
    }
    g.time += dt;
    g.hit = @max(0, g.hit - 3 * dt);
    g.drop = @max(0, g.drop - dt);
    switch (g.phase) {
        .opening, .returning, .setting => unreachable,
        .welcome => {
            if (press and ui.language.hot(input)) {
                g.language = g.locale().other();
                sound(0, 0.48);
                return;
            }
            @import("inn.zig").tick(g, input);
        },
        .buy => {
            for ([_]f32{ 0.79, 0.89, 0.96, 1.04, 1.53 }) |t| if (crossed(g, dt, t)) sound(7, 0.54);
            if (g.time >= 2.39 and g.time - dt < 2.39) sound(8, 0.30);
            if (g.time >= 3.85) g.enter(.choose);
        },
        .choose, .wait => {}, // Only the network layer can assign a seat or start a match.
        .walk => {
            footsteps(g, dt, 0.39, walkSeconds - 0.94);
            if (crossed(g, dt, walkSeconds - 0.9)) sound(15, 0.54);
            if (crossed(g, dt, placeTime)) {
                g.putDown(g.localPlayer());
                sound(8, 0.84);
            }
            if (g.time >= walkSeconds) g.enter(.wait);
        },
        .arrive => {
            if (crossed(g, dt, 0.85)) sound(15, 0.47);
            for (0..g.players) |i| {
                if (i == g.localPlayer()) continue;
                if (crossed(g, dt, arriveTime(g, i))) {
                    g.putDown(i);
                    sound(8, 0.67);
                }
            }
            if (g.time >= arriveSeconds) g.enter(.setting);
        },
        .aim => {
            if (g.player == g.localPlayer() and !cancelled and inputDriver.update(g, input)) {
                g.fire(g.aim * s(launchSpeed(g.power)));
            }
        },
        .rolling => g.move(dt),
        .settle => {
            if (g.time > 1.7 and (confirm or (press and ui.next.hot(input)))) {
                if (g.round == 2) {
                    g.enter(.finish);
                    sound(5, 0.85);
                } else {
                    g.round += 1;
                    g.layout();
                    g.enter(.aim);
                    sound(0, 0.7);
                }
            }
        },
        .finish => {
            if (confirm or (press and ui.rematch.hot(input))) {
                g.restart();
                sound(0, 0.8);
            } else if (press and ui.leave.hot(input)) {
                g.enter(.returning);
                sound(0, 0.45);
            }
        },
    }
}
