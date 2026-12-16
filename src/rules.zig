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
pub const State = enum(c_int) { welcome, choose, walk, arrive, aim, rolling, settle, finish, buy, wait };
pub const Kind = enum { crest, coin, cup, log, shard };
pub const Body = struct {
    id: c_int,
    kind: Kind,
    dim: V,
    pose: d.Pose,
    alive: bool = true,
    pub fn pos(b: Body) V {
        return b.pose.pos();
    }
};
pub const sides = [_]f32{ -1, 1 };
pub const colors = [_]u32{ 0x29d5bc, 0xff694e, 0x8e92ff };
pub const names = [_][]const u8{ "苍鹿", "赤隼", "暮鸦" };
pub const shift = [_]f32{ 0, -17.25 };
pub const counterShift = v(1.8, 0, 1.5);
pub const radius = 0.36;
pub const halfW = 7.125;
pub const halfL = 4.525;
pub const seats = [_]V{ v(0, -2.46, halfL + 1.32), v(0, -2.46, -halfL - 1.37), v(halfW + 1.12, -2.46, 0) };
pub fn origin(g: *const Game) V {
    return v(shift[g.table], 0, 0);
}
pub fn launchSpeed(power: f32) f32 {
    return 0.7 + 11.0 * power;
}
pub var tracing = false;
pub const cupStart = 6;
pub const logStart = cupStart + 3 + 2;
pub const bodyCount = logStart + maps[0].timbers.len;
pub fn cupIndex(i: usize) usize {
    return cupStart + i;
}
pub fn cupAngle(table: usize, i: usize) f32 {
    return switch (i) {
        0 => if (table == 0) -0.24 else 0.19,
        1 => 2.65,
        2 => if (table == 0) 1.1 else -1.1,
        else => unreachable,
    };
}
pub fn cupAnchor(table: usize, i: usize) d.T {
    return (d.T{ .p = maps[table].mugs[i] }).yaw(cupAngle(table, i));
}
pub const Timber = struct { p: V, dim: V, yaw: f32 };
fn timber(p: V, dim: V, yaw: f32) Timber {
    return .{ .p = p, .dim = dim, .yaw = yaw };
}
pub const SeatMap = struct {
    // Offset from each player's own chair onto the playing surface.
    start: [3]V,
    coins: [3][3]V,
    timbers: [12]Timber,
    shards: [2]V,
    mugs: [3]V,
};
pub const maps = [2]SeatMap{
    .{
        .start = .{ v(-0.55, 0, -2.21), v(-0.48, 0, 2.29), v(-2.07, 0, 0.95) },
        .coins = .{
            .{ v(-5.49, 0.08, -0.39), v(0.92, 0.08, -0.57), v(-0.55, 0.08, -2.05) },
            .{ v(5.58, 0.08, 2.70), v(1.343, 0.08, 0.33), v(-1.57, 0.08, -2.19) },
            .{ v(-0.44, 0.08, -1.75), v(4.67, 0.08, -1.37), v(-3.88, 0.08, 1.57) },
        },
        .mugs = .{ v(1.93, 0.485, 3.815), v(-1.76, 0.485, -3.845), v(6.415, 0.485, -1.34) },
        .shards = .{ v(-3.15, -0.53, 0.12), v(2.68, 0.37, -2.37) },
        .timbers = .{
            // Gatehouse. The lower beam clears the direct lane to the far seat.
            timber(v(-1.62, 0.28, -0.15), v(0.46, 0.56, 0.56), -0.13),
            timber(v(0.57, 0.28, 0.23), v(0.47, 0.56, 0.59), -0.23),
            timber(v(-0.52, 0.67, 0.04), v(3.27, 0.22, 0.61), -0.175),
            timber(v(-1.55, 0.95, -0.14), v(0.42, 0.34, 0.46), -0.09),
            timber(v(0.52, 0.95, 0.22), v(0.36, 0.34, 0.45), -0.27),
            timber(v(-0.71, 1.22, 0.01), v(2.99, 0.20, 0.38), -0.13),
            // The east tower steps sideways as it rises.
            timber(v(3.48, 0.15, 1.30), v(0.96, 0.30, 0.67), 0.44),
            timber(v(4.48, 0.15, 0.84), v(0.85, 0.30, 0.74), 0.34),
            timber(v(4.00, 0.42, 1.05), v(2.34, 0.24, 0.58), 0.43),
            timber(v(4.22, 0.675, 0.95), v(1.47, 0.27, 0.51), 0.54),
            timber(v(3.91, 0.94, 1.10), v(0.48, 0.26, 0.41), 0.62),
            timber(v(4.61, 0.94, 0.72), v(0.43, 0.26, 0.38), 0.33),
        },
    },
    .{
        .start = .{ v(0.28, 0, -2.18), v(0.95, 0, 2.31), v(-2.08, 0, -0.74) },
        .coins = .{
            .{ v(5.27, 0.08, 0.87), v(0.05, 0.08, -1.40), v(-2.45, 0.08, -1.39) },
            .{ v(3.137, 0.08, 1.20), v(-4.51, 0.08, 2.19), v(2.23, 0.08, -1.50) },
            .{ v(-0.22, 0.08, -1.69), v(-4.20, 0.08, -1.07), v(4.94, 0.08, 1.32) },
        },
        .mugs = .{ v(2.23, 0.485, 3.895), v(-1.41, 0.485, -3.855), v(6.415, 0.485, 1.38) },
        .shards = .{ v(-4.93, 0.36, 0.45), v(3.93, -0.78, -2.08) },
        .timbers = .{
            // Two oblique spans rest on one common pier. Either side is open.
            timber(v(-2.34, 0.25, 1.12), v(0.52, 0.50, 0.64), 0.75),
            timber(v(0.04, 0.25, -0.37), v(0.94, 0.50, 0.55), 0.03),
            timber(v(-1.48, 0.60, 0.535), v(3.10, 0.20, 0.58), 0.60),
            timber(v(2.50, 0.25, 0.71), v(0.49, 0.50, 0.57), -0.35),
            timber(v(1.586, 0.60, 0.29), v(3.05, 0.20, 0.61), -0.43),
            timber(v(-2.27, 0.83, 1.08), v(0.83, 0.26, 0.42), -0.90),
            timber(v(0.05, 0.83, -0.22), v(0.99, 0.26, 0.55), -0.08),
            timber(v(2.40, 0.83, 0.66), v(0.96, 0.26, 0.41), 1.12),
            // A broken landing on the far bank.
            timber(v(-4.56, 0.19, -1.85), v(0.88, 0.38, 0.49), -1.16),
            timber(v(-3.57, 0.19, -2.22), v(0.79, 0.38, 0.52), -1.31),
            timber(v(-4.02, 0.51, -2.04), v(2.18, 0.26, 0.62), 0.36),
            timber(v(-3.64, 0.765, -2.17), v(0.96, 0.25, 0.40), 0.17),
        },
    },
};
pub fn spawn(table: usize, i: usize) V {
    const position = seats[i] + maps[table].start[i];
    return v(position[0], 0.11, position[2]);
}
pub const Game = struct {
    role: u8 = 0, // 0 local, 1 table host, 2 remote guest
    phase: State = .welcome,
    time: f32 = 0,
    clock: f32 = 0,
    table: usize = 0,
    round: usize = 0,
    player: usize = 0,
    shots: [3]u8 = .{ 0, 0, 0 },
    scores: [3]u8 = .{ 0, 0, 0 },
    awarded: [3]i32 = .{ -1, -1, -1 },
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
    friends: bool = false,
    nextTable: usize = 0,
    seed: usize = 0,
    totalShots: usize = 0,
    pub fn localPlayer(g: *const Game) usize {
        return if (g.role == 2) 1 else 0;
    }
    pub fn enter(g: *Game, state: State) void {
        if (state == .welcome) {
            g.* = .{ .clock = g.clock, .muted = g.muted, .nextTable = g.nextTable };
            return;
        }
        g.phase = state;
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
    fn add(g: *Game, kind: Kind, p: V, size: V, yaw: f32, mass: f32, fr: f32, re: f32) void {
        const shape: c_int = switch (kind) {
            .crest, .coin => 1,
            .cup => 2,
            .shard => 3,
            else => 0,
        };
        const id = body_add(shape, p[0], p[1], p[2], size[0], size[1], size[2], yaw, mass, fr, re);
        g.bodies[g.n] = .{ .id = id, .kind = kind, .dim = size, .pose = undefined };
        g.n += 1;
    }
    fn addCup(g: *Game, i: usize) void {
        g.add(.cup, maps[g.table].mugs[i], v(0.392, 0.97, 0.392), cupAngle(g.table, i), 0.98, 0.45, 0.26);
    }
    fn prepare(g: *Game) void {
        physics_clear();
        g.n = 0;
        g.placed = 0;
        g.tick = 0;
        g.drop = 0;
        g.hit = 0;
        g.contactCount = 0;
        g.shots = .{ 0, 0, 0 };
        g.player = g.round % 3;
        g.gains = .{ 0, 0, 0 };
        g.awarded = .{ -1, -1, -1 };
        _ = body_add(0, 0, -0.20, 0, halfW * 2, 0.40, halfL * 2, 0, 0, 0.34, 0.02);
        const map = maps[g.table];
        for (0..3) |i| g.add(.crest, spawn(g.table, i), v(radius, 0.20, radius), 0, 1.15, 0.195, 0.53);
        for (map.coins[g.round]) |p| g.add(.coin, p, v(0.283, 0.132, 0.283), 0, 0.5, 0.29, 0.42);
        for (0..3) |i| g.addCup(i);
        for (map.shards, 0..) |p, i| g.add(.shard, v(p[0], 0.095, p[2]), v(if (i == 0) 1.52 else 1.78, 0.19, 0.32), p[1], 0, 0.17, 0.91);
        for (map.timbers) |wood| {
            const size = wood.dim;
            const volume = size[0] * size[1] * size[2];
            g.add(.log, wood.p, size, wood.yaw, volume * 2.0, 0.48, 0.25);
        }
        for (0..180) |_| {
            if (physics_step() == 0) break;
        }
        g.refresh();
    }
    pub fn layout(g: *Game) void {
        g.prepare();
        for (0..3) |i| g.putDown(i);
    }
    pub fn reset(g: *Game, table: usize) void {
        g.* = .{ .clock = g.clock, .role = g.role, .table = table, .nextTable = 1 - table, .muted = g.muted, .seed = g.seed };
        g.prepare();
        g.enter(.walk);
    }
    pub fn seated(g: *const Game, i: usize) bool {
        return g.placed & (@as(u32, 1) << @intCast(i)) != 0;
    }
    fn putDown(g: *Game, i: usize) void {
        const cup = &g.bodies[cupIndex(i)];
        const at = maps[g.table].mugs[i];
        const yaw = cupAngle(g.table, i);
        body_place(cup.id, at[0], at[1], at[2], yaw);
        body_read(cup.id, &cup.pose);
        g.placed |= @as(u32, 1) << @intCast(i);
        const delta = cup.pos() - at;
        if (tracing) _ = printf("cup landing table=%d seat=%d body=%d positionError=%.6f yaw=%.3f\n", @as(c_int, @intCast(g.table)), @as(c_int, @intCast(i)), cup.id, @as(f64, @sqrt(d.dot(delta, delta))), @as(f64, yaw));
    }
    fn refresh(g: *Game) void {
        for (g.bodies[0..g.n], 0..) |*b, i| {
            if (!b.alive) continue;
            body_read(b.id, &b.pose);
            if (b.pose.y < -0.5 or @abs(b.pose.x) > halfW + 0.55 or @abs(b.pose.z) > halfL + 0.55) {
                b.alive = false;
                body_drop(b.id);
                if (i < 6) {
                    g.lost = i;
                    g.drop = 1.35;
                    sound(4, 0.55);
                }
            }
        }
    }
    pub fn nearest(g: *const Game, coin: usize) i32 {
        if (!g.bodies[3 + coin].alive) return -1;
        const p = g.bodies[3 + coin].pos();
        var best: f32 = 1.0e8;
        var result: i32 = -1;
        for (g.bodies[0..3], 0..) |b, i| {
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
        return g.bodies[3].alive or g.bodies[4].alive or g.bodies[5].alive;
    }
    pub fn advance(g: *Game) void {
        // Spent crests still contest silver. Count those on the table, not turns.
        var survivors: usize = 0;
        for (g.bodies[0..3]) |b| survivors += @intFromBool(b.alive);
        if (survivors > 1 and g.anyCoin()) for (1..4) |n| {
            const next = (g.player + n) % 3;
            if (g.bodies[next].alive and g.shots[next] < 3) {
                g.player = next;
                g.enter(.aim);
                sound(0, 0.26);
                return;
            }
        };
        for (0..3) |i| {
            g.awarded[i] = g.nearest(i);
            if (g.awarded[i] >= 0) {
                const p: usize = @intCast(g.awarded[i]);
                const amount: u8 = @intCast(i + 1);
                g.gains[p] += amount;
                g.scores[p] += amount;
            }
        }
        g.enter(.settle);
        sound(5, 0.75);
        if (tracing) _ = printf("round %d shots=%d/%d/%d awards=%d,%d,%d totals=%d/%d/%d\n", @as(c_int, @intCast(g.round + 1)), @as(c_int, g.shots[0]), @as(c_int, g.shots[1]), @as(c_int, g.shots[2]), g.awarded[0], g.awarded[1], g.awarded[2], @as(c_int, g.scores[0]), @as(c_int, g.scores[1]), @as(c_int, g.scores[2]));
    }
    pub fn winner(g: *const Game) i32 {
        const high = @max(g.scores[0], g.scores[1], g.scores[2]);
        var win: i32 = -1;
        for (g.scores, 0..) |val, i| if (val == high) {
            if (win >= 0) return -1;
            win = @intCast(i);
        };
        return win;
    }
    pub fn opponent(g: *const Game) V {
        const shooterPos = g.bodies[g.player].pos();
        var best: f32 = -1.0e8;
        var target: V = d.zero;
        for (0..3) |i| {
            const coin = g.bodies[i + 3];
            if (!coin.alive) continue;
            const dir = (coin.pos() - shooterPos) * v(1, 0, 1);
            const dist = @sqrt(d.dot(dir, dir));
            const own = g.nearest(i) == @as(i32, @intCast(g.player));
            var score = fl(i) * 1.45 - dist * 0.32 + (if (own) @as(f32, -2.2) else 0);
            for (g.bodies[0..g.n], 0..) |b, j| {
                if (!b.alive or j == i + 3 or j == g.player) continue;
                if (!@import("path.zig").blocks(b, shooterPos, coin.pos(), radius)) continue;
                score -= switch (b.kind) {
                    .shard => @as(f32, 4.0),
                    .cup => 1.6,
                    .log => 0.85,
                    .crest, .coin => 0.28,
                };
            }
            score += d.rand(541 * g.totalShots + 37 * i + g.seed);
            if (score > best) {
                target = dir;
                best = score;
            }
        }
        const dist = @sqrt(d.dot(target, target));
        const n = d.norm(target);
        // Narrow the angular error across long outside lanes.
        const spread = (d.rand(g.totalShots * 913 + g.seed + 17) - 0.5) * 0.31 / (1 + 0.08 * dist);
        const direction = d.norm(n + v(n[2], 0, -n[0]) * s(spread));
        const speed = @min(launchSpeed(0.93), @sqrt(@max(0.17, dist - 0.32) * 7.0) + 0.44 * dist + 0.34);
        return direction * s(speed);
    }
    pub fn fire(g: *Game, velocity: V) void {
        const b = g.bodies[g.player];
        g.shots[g.player] += 1;
        g.totalShots += 1;
        body_launch(b.id, velocity[0], velocity[2], g.strike[0], g.strike[2]);
        g.shotVelocity = velocity;
        g.velocity = velocity;
        g.focus = b.pos();
        sound(1, 0.44 + @sqrt(d.dot(velocity, velocity)) * 0.041);
        g.enter(.rolling);
        if (tracing) _ = printf("launch player=%d serial=%d contact=(%.3f,%.3f) speed=%.3f\n", @as(c_int, @intCast(g.player)), @as(c_int, @intCast(g.totalShots)), @as(f64, g.strike[0]), @as(f64, g.strike[2]), @as(f64, @sqrt(d.dot(velocity, velocity))));
    }
    pub fn move(g: *Game, dt: f32) void {
        g.tick += dt;
        while (g.tick >= 1.0 / 120.0) {
            g.tick -= 1.0 / 120.0;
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
            if (active == 0 and g.time > 0.16) {
                g.tick = 0;
                g.advance();
                return;
            }
        }
    }
};
pub fn inside(input: d.Input, x: f32, y: f32, w: f32, h: f32) bool {
    const px = if (input.pressed != 0) input.pressX else input.x;
    const py = if (input.pressed != 0) input.pressY else input.y;
    return @abs(px - x) < w / 2 and @abs(py - y) < h / 2;
}
pub fn toolbar(g: *Game, input: d.Input) bool {
    const press = input.pressed != 0;
    if (g.help) {
        if (press or input.keys & 11 != 0) g.help = false;
        return true;
    }
    const volume = press and inside(input, 1216, 54, 60, 56);
    if (input.keys & 4 != 0 or volume) {
        g.muted = !g.muted;
        sound_mute(@intFromBool(g.muted));
        if (volume) return true;
    }
    if (input.keys & 8 != 0 or (press and inside(input, 1146, 54, 61, 56))) {
        g.help = true;
        if (g.phase == .aim and g.player == g.localPlayer()) inputDriver.cancel(g);
        sound(0, 0.5);
        return true;
    }
    return false;
}
pub fn update(g: *Game, input: d.Input) void {
    const dt = input.dt;
    const press = input.pressed != 0;
    const confirm = input.keys & 2 != 0;
    g.clock += dt;
    g.contactCount = 0;
    const menu = g.phase != .buy and (g.phase != .choose or g.friends);
    if (menu and toolbar(g, input)) return;
    const changedView = inputDriver.view(g, input);
    if (!changedView and (input.keys & 1 != 0 or (g.phase != .welcome and menu and press and inside(input, 76, 54, 100, 55)))) {
        if (g.phase == .welcome) {
            d.out.quit = 1;
            return;
        }
        g.enter(.welcome);
        sound(0, 0.55);
        return;
    }
    g.time += dt;
    g.hit = @max(0, g.hit - 3 * dt);
    g.drop = @max(0, g.drop - dt);
    switch (g.phase) {
        .welcome => {
            g.friends = press and inside(input, 442, 614, 170, 62);
            if (g.friends or confirm or (press and inside(input, 196, 614, 282, 72))) {
                if (input.keys & 64 != 0) g.nextTable = 1;
                g.seed = @intFromFloat(@mod(g.clock * 100, 65536));
                g.enter(.buy);
                sound(0, 0.54);
            }
        },
        .buy => {
            for ([_]f32{ 0.79, 0.89, 0.96, 1.04, 1.53 }) |t| if (g.time >= t and g.time - dt < t) sound(7, 0.54);
            if (g.time >= 2.39 and g.time - dt < 2.39) sound(8, 0.30);
            if (g.time >= 3.25) g.enter(.choose);
        },
        .choose => {
            if ((!g.friends or g.role == 1) and g.time >= 0.8) g.reset(g.nextTable);
        },
        .walk => {
            if (g.time >= 3.08 and !g.seated(0)) {
                g.putDown(0);
                if (g.role == 1) g.putDown(1);
                sound(8, 0.84);
            }
            if (g.time >= 3.4) g.enter(.wait);
        },
        .wait => {
            if (g.time >= 0.75 and g.time - dt < 0.75) sound(5, 0.42);
            if (g.time >= 1.5) g.enter(.arrive);
        },
        .arrive => {
            if (@floor(g.time * 4) > @floor((g.time - dt) * 4) and g.time < 4.1 and (g.role == 0 or g.time > 1.35)) sound(6, 0.32);
            for ([_]f32{ 2.92, 4.27 }, 1..) |t, i| {
                if (g.time >= t and !g.seated(i)) {
                    g.putDown(i);
                    sound(8, 0.67);
                }
            }
            if (g.time >= 5.55) {
                g.enter(.aim);
                sound(0, 0.6);
            }
        },
        .aim => {
            if (g.player == 1 and g.role == 1) return;
            if (g.player != 0) {
                const velocity = g.opponent();
                g.aim = d.norm(velocity);
                g.power = d.ease((g.time - 0.92) / 0.85) * @sqrt(d.dot(velocity, velocity)) / launchSpeed(1);
                if (g.time > 2.05) g.fire(velocity);
            } else if (!changedView and inputDriver.update(g, input)) {
                g.fire(g.aim * s(launchSpeed(g.power)));
            }
        },
        .rolling => g.move(dt),
        .settle => {
            if (g.time > 1.7 and (confirm or (press and inside(input, 640, 541, 310, 72)))) {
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
            if (confirm or (press and inside(input, 640, 520, 320, 70))) {
                g.reset(g.table);
                for (0..3) |i| g.putDown(i);
                g.enter(.aim);
                sound(0, 0.8);
            } else if (press and inside(input, 640, 595, 260, 60)) {
                g.enter(.welcome);
                sound(0, 0.45);
            }
        },
    }
}
