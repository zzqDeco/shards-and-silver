const d = @import("draw.zig");
const v = d.v;
const s = d.s;
const fl = d.fl;
const V = d.V;
extern fn physics_clear() void;
extern fn body_add(c_int, f32, f32, f32, f32, f32, f32, f32, f32, f32, f32) c_int;
extern fn body_read(c_int, *d.Pose) void;
extern fn body_drop(c_int) void;
extern fn body_launch(c_int, f32, f32) void;
extern fn physics_step() c_int;
extern fn impact() f32;
pub extern fn sound(c_int, f32) void;
pub extern fn sound_mute(c_int) void;
extern fn printf([*:0]const u8, ...) c_int;
pub const State = enum(c_int) { welcome, choose, walk, arrive, aim, rolling, settle, finish };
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
pub const shift = [_]f32{ 0, -13.8 };
pub const radius = 0.405;
pub const halfW = 5.7;
pub const halfL = 3.62;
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
    bodies: [40]Body = undefined,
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
    ring: V = d.zero,
    flash: f32 = 0,
    trail: [32]V = undefined,
    trailCount: usize = 0,
    trailStep: usize = 0,
    seed: usize = 0,
    totalShots: usize = 0,
    deals: usize = 0,
    pub fn pull(g: *Game, input: d.Input) void {
        const drag = v(g.start.x - input.x, 0, (g.start.y - input.y) * 1.18);
        const length = @sqrt(d.dot(drag, drag));
        g.aim = d.norm(drag);
        g.power = d.clamp((length - 8) / 166);
    }
    pub fn enter(g: *Game, state: State) void {
        g.phase = state;
        g.time = 0;
        g.drag = false;
        g.power = 0;
        g.aim = d.zero;
    }
    fn add(g: *Game, kind: Kind, p: V, size: V, yaw: f32, mass: f32, fr: f32, re: f32) void {
        const round = kind == .crest or kind == .coin or kind == .cup;
        const id = body_add(@intFromBool(round), p[0], p[1], p[2], size[0], size[1], size[2], yaw, mass, fr, re);
        g.bodies[g.n] = .{ .id = id, .kind = kind, .dim = size, .pose = undefined };
        body_read(id, &g.bodies[g.n].pose);
        g.n += 1;
    }
    pub fn layout(g: *Game) void {
        physics_clear();
        g.n = 0;
        g.tick = 0;
        g.drop = 0;
        g.hit = 0;
        g.flash = 0;
        g.trailCount = 0;
        g.shots = .{ 0, 0, 0 };
        g.player = g.round % 3;
        g.gains = .{ 0, 0, 0 };
        g.awarded = .{ -1, -1, -1 };
        _ = body_add(0, 0, -0.20, 0, halfW * 2, 0.40, halfL * 2, 0, 0, 0.34, 0.02);
        const sign: f32 = if ((g.round + g.table) % 2 == 0) 1 else -1;
        for ([_]V{ v(-0.55 * sign, 0.11, 2.73), v(-1.55 * sign, 0.11, -2.7), v(4.75, 0.11, 0.95) }) |p|
            g.add(.crest, p, v(radius, 0.20, radius), 0, 1.15, 0.195, 0.53);
        const points = [3][3]V{
            .{ v(-3.55, 0.08, 0.72), v(2.97, 0.08, -1.21), v(-0.02, 0.08, -0.57) },
            .{ v(3.72, 0.08, 1.47), v(-3.0, 0.08, -0.97), v(0.21, 0.08, 0.43) },
            .{ v(-2.98, 0.08, -1.78), v(3.05, 0.08, 0.65), v(-0.48, 0.08, -0.25) },
        };
        for (points[g.round]) |p| g.add(.coin, p * v(sign, 1, 1), v(0.283, 0.132, 0.283), 0, 0.5, 0.29, 0.42);
        g.add(.cup, v(-4.25 * sign, 0.49, -1.75), v(0.392, 0.97, 0.392), 0, 0.98, 0.45, 0.26);
        g.add(.cup, v(3.33 * sign, 0.49, 2.11), v(0.392, 0.97, 0.392), 0.26, 0.98, 0.45, 0.26);
        g.add(.shard, v(-2.46 * sign, 0.125, 1.6), v(1.52, 0.25, 0.32), -0.61 * sign, 0, 0.17, 0.91);
        g.add(.shard, v(1.17 * sign, 0.125, -2.14), v(1.78, 0.25, 0.33), 0.51 * sign, 0, 0.17, 0.91);
        for (0..2) |j| {
            const x = (if (j == 0) @as(f32, -1.79) else 1.72) * sign;
            const z = if (j == 0) @as(f32, -0.43) else 0.62;
            for (0..3) |k| for (sides) |dir| {
                const alternate = k % 2 == 1;
                const off = if (alternate) v(dir * 0.186, 0, 0) else v(0, 0, dir * 0.186);
                g.add(.log, v(x, 0.161 + fl(k) * 0.321, z) + off, v(0.88, 0.32, 0.335), if (alternate) d.pi / 2 else 0, 0.26, 0.52, 0.25);
            };
        }
        for (0..180) |_| {
            if (physics_step() == 0) break;
        }
        _ = impact();
        g.refresh();
    }
    pub fn reset(g: *Game, table: usize) void {
        const muted = g.muted;
        const time = g.clock;
        const seed = g.seed;
        g.* = .{ .clock = time, .role = g.role, .table = table, .muted = muted, .seed = seed };
        g.layout();
        g.enter(.walk);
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
        g.trailCount = 0;
        if (g.anyCoin()) for (1..4) |n| {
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
        g.deals += 1;
        g.enter(.settle);
        sound(5, 0.75);
        _ = printf("round %d shots=%d/%d/%d awards=%d,%d,%d totals=%d/%d/%d\n", @as(c_int, @intCast(g.round + 1)), @as(c_int, g.shots[0]), @as(c_int, g.shots[1]), @as(c_int, g.shots[2]), g.awarded[0], g.awarded[1], g.awarded[2], @as(c_int, g.scores[0]), @as(c_int, g.scores[1]), @as(c_int, g.scores[2]));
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
        const origin = g.bodies[g.player].pos();
        var best: f32 = -1.0e8;
        var target: V = d.zero;
        for (0..3) |i| {
            const coin = g.bodies[i + 3];
            if (!coin.alive) continue;
            const dir = (coin.pos() - origin) * v(1, 0, 1);
            const dist = @sqrt(d.dot(dir, dir));
            const own = g.nearest(i) == @as(i32, @intCast(g.player));
            var score = fl(i) * 1.45 - dist * 0.32 + (if (own) @as(f32, -2.2) else 0);
            for (g.bodies[0..g.n], 0..) |b, j| {
                if (!b.alive or j == i + 3 or j == g.player) continue;
                const delta = (b.pos() - origin) * v(1, 0, 1);
                const along = d.clamp(d.dot(dir, delta) / @max(0.01, dist * dist));
                const separation = delta - dir * s(along);
                if (d.dot(separation, separation) < 0.42 and along > 0.01) score -= if (b.kind == .shard) @as(f32, 3.5) else 0.36;
            }
            score += d.rand(541 * g.totalShots + 37 * i + g.seed);
            if (score > best) {
                target = dir;
                best = score;
            }
        }
        const dist = @sqrt(d.dot(target, target));
        const n = d.norm(target);
        const spread = (d.rand(g.totalShots * 913 + g.seed + 17) - 0.5) * 0.31;
        const direction = d.norm(n + v(n[2], 0, -n[0]) * s(spread));
        const speed = @min(9.7, @sqrt(@max(0.17, dist - 0.32) * 7.0) + 0.44 * dist + 0.34);
        return direction * s(speed);
    }
    pub fn fire(g: *Game, velocity: V) void {
        if (g.phase != .aim or !g.bodies[g.player].alive or g.shots[g.player] >= 3) return;
        const b = g.bodies[g.player];
        g.shots[g.player] += 1;
        g.totalShots += 1;
        body_launch(b.id, velocity[0], velocity[2]);
        g.ring = b.pos();
        g.flash = 1;
        g.trailCount = 0;
        g.trailStep = 0;
        sound(1, 0.44 + @sqrt(d.dot(velocity, velocity)) * 0.041);
        g.enter(.rolling);
    }
    pub fn move(g: *Game, dt: f32) void {
        g.tick += dt;
        while (g.tick >= 1.0 / 120.0) {
            g.tick -= 1.0 / 120.0;
            const active = physics_step();
            g.refresh();
            g.trailStep += 1;
            if (g.trailStep % 3 == 0 and g.bodies[g.player].alive) {
                if (g.trailCount == 32) {
                    for (1..32) |i| g.trail[i - 1] = g.trail[i];
                    g.trailCount -= 1;
                }
                g.trail[g.trailCount] = g.bodies[g.player].pos();
                g.trailCount += 1;
            }
            const strike = impact();
            if (strike > 0.95 and g.hit < 0.48) {
                sound(if (strike > 2.6) 2 else 3, @min(0.86, strike * 0.15));
                g.hit = @min(1, strike * 0.25);
                g.ring = g.bodies[g.player].pos();
                g.flash = 1;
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
    return @abs(input.x - x) < w / 2 and @abs(input.y - y) < h / 2;
}
pub fn update(g: *Game, input: d.Input) void {
    const dt = input.dt;
    const press = input.pressed != 0;
    const back = input.keys & 1 != 0;
    const confirm = input.keys & 2 != 0;
    const mute = input.keys & 4 != 0;
    const help = input.keys & 8 != 0;
    g.clock += dt;
    if (mute or (press and inside(input, 1216, 54, 60, 56))) {
        g.muted = !g.muted;
        sound_mute(@intFromBool(g.muted));
        return;
    }
    if (g.help) {
        if (press or back or confirm or help) g.help = false;
        return;
    }
    if (help or (press and inside(input, 1146, 54, 61, 56))) {
        g.help = true;
        g.drag = false;
        g.power = 0;
        sound(0, 0.5);
        return;
    }
    if (back or (g.phase != .welcome and press and inside(input, 76, 54, 100, 55))) {
        if (g.drag) {
            g.drag = false;
            g.power = 0;
            return;
        }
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
    g.flash = @max(0, g.flash - 3.3 * dt);
    g.drop = @max(0, g.drop - dt);
    switch (g.phase) {
        .welcome => {
            if (confirm or (press and inside(input, 346, 488, 340, 78))) {
                g.seed = @intFromFloat(@mod(g.clock * 100, 65536));
                g.enter(.choose);
                sound(0, 0.7);
            }
        },
        .choose => {
            if (confirm or (press and inside(input, 882, 391, 418, 254))) {
                g.reset(0);
                sound(0, 0.8);
            } else if (input.keys & 16 != 0 or (press and inside(input, 398, 391, 418, 254))) {
                g.reset(1);
                sound(0, 0.8);
            }
        },
        .walk => {
            if (g.time > 3.4 or confirm) {
                g.enter(.arrive);
                sound(5, 0.42);
            }
        },
        .arrive => {
            const tick = @as(usize, @intFromFloat(g.time * 4));
            if (tick != @as(usize, @intFromFloat((g.time - dt) * 4)) and g.time < 4.1) sound(6, 0.32);
            if (g.time > 5.55 or confirm) {
                g.enter(.aim);
                sound(0, 0.6);
            }
        },
        .aim => {
            if (g.player == 1 and g.role == 1) return;
            if (g.player != 0) {
                const velocity = g.opponent();
                g.aim = d.norm(velocity);
                g.power = d.ease((g.time - 0.2) / 0.72) * @sqrt(d.dot(velocity, velocity)) / 10.5;
                if (g.time > 1.13) g.fire(velocity);
            } else {
                if (input.cancel != 0) {
                    g.drag = false;
                    g.power = 0;
                    return;
                }
                if (press) {
                    g.start = .{ .x = input.pressX, .y = input.pressY };
                    g.drag = true;
                }
                if (g.drag) {
                    g.pull(input);
                    if (input.released != 0) {
                        if (g.power > 0.035) g.fire(g.aim * s(0.7 + 9.8 * g.power));
                        g.drag = false;
                        g.power = 0;
                    }
                }
            }
        },
        .rolling => g.move(dt),
        .settle => {
            if (g.time > 0.55 and (confirm or (press and inside(input, 640, 541, 310, 72)))) {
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
                const table = g.table;
                g.reset(table);
                g.enter(.arrive);
                sound(0, 0.8);
            } else if (press and inside(input, 640, 595, 260, 60)) {
                g.enter(.welcome);
                sound(0, 0.45);
            }
        },
    }
}
