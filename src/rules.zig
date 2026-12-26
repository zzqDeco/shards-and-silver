const ui = @import("ui.zig");
const shapes = @import("shapes.zig");
const room = @import("layout.zig");
const inputDriver = @import("controls.zig");
const d = @import("draw.zig");
const v = d.v;
const s = d.s;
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
// Protocol 11 reserves value 8 for the retired counter sequence.
pub const State = enum(c_int) { welcome, choose, walk, arrive, aim, rolling, settle, finish, wait = 9, opening, returning, setting };
pub const stepsPerSecond = 120;
pub const openSeconds = 5.0;
pub const walkSeconds = 0.70;
pub const returnSeconds = 1.08;
pub const guestSeconds = 1.60;
pub const guestStagger = 0.32;
pub const arriveSeconds = guestSeconds + (maxPlayers - 2) * guestStagger;
pub const setSeconds = 2.54;
pub const propTime = 1.25;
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
    // Every camera ray, marker and aim guide sees these same table-space solids.
    pub fn solids(b: Body) Solids {
        return .{ .frame = d.rigid(b.pose), .kind = b.kind, .dim = b.dim };
    }
    const Solids = struct {
        frame: d.T,
        kind: Kind,
        dim: V,
        index: usize = 0,

        pub fn next(it: *Solids) ?shapes.Part {
            const i = it.index;
            it.index += 1;
            const parts: []const shapes.Part = switch (it.kind) {
                .crest, .coin => return if (i == 0) .{ .frame = it.frame, .half = it.dim * v(1, 0.5, 1), .cylinder = true } else null,
                .log => return if (i == 0) .{ .frame = it.frame, .half = it.dim * s(0.5) } else null,
                .cup => &shapes.cup,
                .shard => &shapes.relic,
            };
            if (i >= parts.len) return null;
            var part = parts[i];
            part.frame = part.at(it.frame);
            return part;
        }
    };
};
pub const sides = [_]f32{ -1, 1 };
pub const colors = [_]u32{ 0x29d5bc, 0xff694e, 0x8e92ff, 0xffbf44 };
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
pub const maxPlayers = 4;
pub const fullMask = (1 << maxPlayers) - 1;
// South, north, east, west. The first two are opposite in a duel.
pub const bearings = [maxPlayers]f32{ 0, d.pi, d.pi / 2, -d.pi / 2 };
fn rotate(p: V, i: usize) V {
    return switch (i) {
        0 => p,
        1 => v(-p[0], p[1], -p[2]),
        2 => v(p[2], p[1], -p[0]),
        3 => v(-p[2], p[1], p[0]),
        else => unreachable,
    };
}
fn around(p: V) [maxPlayers]V {
    var a: [maxPlayers]V = undefined;
    for (&a, 0..) |*q, i| q.* = rotate(p, i);
    return a;
}
const innScene = @import("inn.zig");
pub const seats = around(v(0, room.floor, innScene.stoolOffset) / s(innScene.tableScale));
// Preserve the selected physical chair when a queue assigns a logical seat.
// Physics and input rays stay in the same unscaled board space.
pub fn stageYaw(g: *const Game) f32 {
    const yaw = if (g.inn.seat) |seat| seat.yaw else 0;
    return -yaw - bearings[g.physicalSeat(g.localPlayer())];
}
pub fn stage(g: *const Game) d.T {
    const desk = innScene.desks[@intFromBool(g.inn.mode == .lan)];
    return desk.stage.yaw(stageYaw(g));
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
pub const coinStart = maxPlayers;
pub const tokenCount = coinStart + coinValues.len;
const cupStart = tokenCount;
pub const shardStart = cupStart + maxPlayers;
pub const logStart = shardStart + maxPlayers;
pub const bodyCount = logStart + maps[0].timbers.len;
// Native and wire contacts reserve ID zero for the tabletop.
pub fn contactIndex(id: c_int) ?usize {
    if (id <= 0 or id > bodyCount) return null;
    return @intCast(id - 1);
}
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
    return bearings[i] + (if (table == 0) @as(f32, -0.24) else 0.19);
}
pub fn cupAnchor(table: usize, i: usize) d.T {
    return (d.T{ .p = maps[table].mugs[i] }).yaw(cupAngle(table, i));
}
pub const Joinery = enum { pier, arch, span };
pub const Timber = struct { p: V, dim: V, yaw: f32, style: Joinery };
fn timber(style: Joinery, x: f32, support: f32, z: f32, dim: V, yaw: f32) Timber {
    return .{ .style = style, .p = v(x, support + dim[1] / 2, z), .dim = dim, .yaw = yaw };
}
pub const SeatMap = struct {
    spawnRadius: f32,
    coins: [3][coinValues.len]V,
    timbers: [maxPlayers * 3]Timber,
    shards: [maxPlayers]V,
    mugs: [maxPlayers]V,
};

// A complete gate or an oblique span in each approach. Keep a clear line
// under each bridge to the crown silver. The four banking edges screen
// adjacent crests along the diagonals, including when chairs are empty.
fn bridges(style: Joinery, depth: f32, yaw: f32) [maxPlayers * 3]Timber {
    const h: f32 = if (style == .arch) 0.56 else 0.50;
    const spacing: f32 = if (style == .arch) 1.03 else 1.23;
    const offset = v(spacing * @cos(yaw), 0, -spacing * @sin(yaw));
    const center = v(0, 0, depth);
    var out: [maxPlayers * 3]Timber = undefined;
    for (bearings, 0..) |angle, i| {
        for (sides, 0..) |side, j| {
            const p = rotate(center + offset * s(side), i);
            out[3 * i + j] = timber(.pier, p[0], 0, p[2], v(0.46, h, 0.52), yaw + angle);
        }
        const p = rotate(center, i);
        out[3 * i + 2] = timber(style, p[0], h, p[2], v(2 * spacing + 0.78, 0.22, 0.56), yaw + angle);
    }
    return out;
}
fn bumpers(distance: f32) [maxPlayers]V {
    var out = around(v(distance / 2, 0, distance / 2));
    for (&out, bearings) |*p, angle| p.*[1] = angle - d.pi / 4;
    return out;
}
const gateRadius = 5.80;
const spanRadius = 6.06;
// Three singles cannot form a complete fourfold orbit. Two opposing
// diagonals give every chair an equally close outer silver. Keep the extra
// on a shared bisector too, so no four-seat opening awards an idle crest.
const crown = v(0, coinHalf, 0);
pub const maps = [2]SeatMap{
    .{
        .spawnRadius = gateRadius,
        .coins = .{
            .{ v(-4.54, coinHalf, 4.54), v(1.15, coinHalf, 1.15), crown, v(4.54, coinHalf, -4.54) },
            .{ v(-4.54, coinHalf, -4.54), v(-1.15, coinHalf, -1.15), crown, v(4.54, coinHalf, 4.54) },
            .{ v(-4.70, coinHalf, -4.70), v(5.70, coinHalf, 5.70), crown, v(4.70, coinHalf, 4.70) },
        },
        .mugs = around(v(-2.85, shapes.cupBase, 6.41)),
        .shards = bumpers(gateRadius),
        .timbers = bridges(.arch, 2.18, 0),
    },
    .{
        .spawnRadius = spanRadius,
        .coins = .{
            .{ v(4.49, coinHalf, 4.49), v(1.13, coinHalf, 1.13), crown, v(-4.49, coinHalf, -4.49) },
            .{ v(4.49, coinHalf, -4.49), v(-1.13, coinHalf, -1.13), crown, v(-4.49, coinHalf, 4.49) },
            .{ v(4.49, coinHalf, -4.49), v(-4.49, coinHalf, 4.49), crown, v(-1.13, coinHalf, 1.13) },
        },
        .mugs = around(v(-3.05, shapes.cupBase, 6.60)),
        .shards = bumpers(spanRadius),
        .timbers = bridges(.span, 2.37, 0.32),
    },
};
pub fn spawn(table: usize, i: usize) V {
    return rotate(v(0, crestHalf, maps[table].spawnRadius), i);
}
pub const Game = struct {
    failure: ?[*:0]const u8 = null,
    camera: @import("camera.zig").State = .{},
    effects: @import("effects.zig").State = .{},
    inn: @import("inn.zig").State = .{},
    lesson: @import("lesson.zig").State = .{},
    training: bool = false,
    practiceSeat: usize = 0,
    windup: @import("knights.zig").Windup = .{},
    net: @import("online.zig").State = .{},
    role: u8 = 0, // 0 at the bar, otherwise seat + 1
    players: usize = maxPlayers,
    phase: State = .opening,
    time: f32 = 0,
    clock: f32 = 0,
    table: usize = 0,
    choice: usize = 0,
    variant: ?usize = null,
    mahjong: @import("riichi.zig").State = .{},

    round: usize = 0,
    player: usize = 0,
    shots: [maxPlayers]u8 = @splat(0),
    scores: [maxPlayers]u8 = @splat(0),
    awarded: [coinValues.len]i32 = @splat(-1),
    gains: [maxPlayers]u8 = @splat(0),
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
    pub fn physicalSeat(g: *const Game, id: usize) usize {
        const winds = [_]usize{ 0, 2, 1, 3 };
        return if (g.riichi()) winds[id] else id;
    }

    pub fn tableKey(g: *const Game) usize {
        return g.variant orelse g.table;
    }
    pub fn riichi(g: *const Game) bool {
        return @import("table_catalog.zig").isRiichi(g.tableKey());
    }

    pub fn localPlayer(g: *const Game) usize {
        return if (g.training) g.practiceSeat else if (g.role == 0) 0 else g.role - 1;
    }
    pub fn locale(g: *const Game) i18n.Language {
        return g.language orelse .en;
    }
    pub fn words(g: *const Game) *const i18n.Copy {
        return g.locale().copy();
    }
    // Only player preferences and the ambient clock cross all transitions.
    // Each destination opts into its own seat, network and tavern state.
    pub fn resetPreserving(g: *const Game) Game {
        return .{ .clock = g.clock, .muted = g.muted, .language = g.language };
    }
    pub fn enter(g: *Game, state: State) void {
        if (state == .welcome) {
            var hall = g.resetPreserving();
            if (g.phase == .opening) hall.lesson = g.lesson;
            hall.inn = if (g.phase == .returning) g.inn.standing() else if (g.phase == .opening) innScene.State.arrival(g.lesson.step) else g.inn;
            hall.net = g.net;
            hall.phase = .welcome;
            hall.nextTable = g.nextTable;
            hall.choice = g.choice;
            g.* = hall;
            return;
        }
        if (state == .returning) {
            g.leftFrom = g.phase;
            g.leftAt = g.time;
        }
        // A peer can fire on the same tick that the last shot settled.
        // Only the hands carry through the release of their own shot.
        g.effects = .{};
        if (state == .rolling) g.contactCount = 0;
        if (state != .rolling or g.phase != .aim) g.windup = .{};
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
    fn add(g: *Game, kind: Kind, p: V, size: V, yaw: f32, mass: f32, fr: f32, re: f32) bool {
        const shape: c_int = switch (kind) {
            .crest, .coin => 1,
            .cup => 2,
            .shard => 3,
            else => 0,
        };
        const id: c_int = if (g.remote()) @intCast(g.n + 1) else body_add(shape, p[0], p[1], p[2], size[0], size[1], size[2], yaw, mass, fr, re);
        if (id < 0) {
            g.failure = "Jolt could not create a game piece";
            return false;
        }
        g.bodies[g.n] = .{ .id = id, .kind = kind, .local = g.n - groupStart(kind), .dim = size, .pose = .{ .x = p[0], .y = p[1], .z = p[2], .qx = 0, .qy = @sin(yaw * 0.5), .qz = 0, .qw = @cos(yaw * 0.5), .speed = 0 } };
        g.n += 1;
        return true;
    }
    pub fn prepare(g: *Game) void {
        if (!g.remote()) physics_clear();
        g.n = 0;
        g.placed = 0;
        g.tick = 0;
        g.drop = 0;
        g.hit = 0;
        g.contactCount = 0;
        g.shots = @splat(0);
        g.player = if (g.training) g.localPlayer() else g.round % g.players;
        g.gains = @splat(0);
        g.awarded = @splat(-1);
        if (!g.remote() and body_add(0, 0, -0.20, 0, halfW * 2, 0.40, halfL * 2, 0, 0, 0.34, 0.02) < 0) {
            g.failure = "Jolt could not create the table";
            return;
        }
        const map = maps[g.table];
        for (0..maxPlayers) |i| {
            if (!g.add(.crest, spawn(g.table, i), v(radius, 2 * crestHalf, radius), 0, 1.15, 0.195, 0.53)) return;
        }
        for (map.coins[g.round], coinRadii) |p, rad| {
            if (!g.add(.coin, p, v(rad, 2 * coinHalf, rad), 0, 0.50 * rad * rad / (0.283 * 0.283), 0.29, 0.42)) return;
        }
        for (map.mugs, 0..) |p, i| {
            if (!g.add(.cup, p, v(shapes.cupRadius, 2 * shapes.cupBase, shapes.cupRadius), cupAngle(g.table, i), 0.98, 0.45, 0.26)) return;
        }
        for (map.shards) |p| {
            if (!g.add(.shard, v(p[0], shapes.height / 2, p[2]), v(shapes.width, shapes.height, shapes.depth), p[1], 0, 0.17, 0.91)) return;
        }
        for (map.timbers) |wood| {
            const size = wood.dim;
            const volume = size[0] * size[1] * size[2];
            if (!g.add(.log, wood.p, size, wood.yaw, volume * 2.0, 0.48, 0.25)) return;
        }
    }
    pub fn layout(g: *Game) void {
        g.prepare();
        if (g.failure != null) return;

        // Keep stable body indices on the wire. Only occupied seats have a
        // crest and a dynamic cup, both ready before the first setup frame.
        for (0..maxPlayers) |id| {
            const occupied = if (g.training) id == g.localPlayer() else id < g.players;
            if (occupied) {
                g.placed |= @as(u32, 1) << @intCast(id);
                if (!g.remote()) {
                    const cup = &g.bodies[cupIndex(id)];
                    const pos = cup.pos();
                    body_place(cup.id, pos[0], pos[1], pos[2], cupAngle(g.table, id));
                }
                continue;
            }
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
        g.layout();
        if (g.failure != null) return;
        g.enter(.arrive);
        sound(5, 0.42);
    }
    pub fn puzzle(g: *Game) void {
        const board = @import("puzzles.zig").layout(g.lesson.step) orelse return;
        g.training = true;
        g.role = 0;
        g.practiceSeat = 0;
        g.players = 2;
        g.table = 0;
        g.variant = null;
        g.round = 0;
        g.net = .{};
        g.totalShots = 0;
        g.scores = @splat(0);
        g.effects = .{};
        // Use the ordinary shapes, masses, friction and restitution. Drop
        // unused bodies from Jolt as well as hiding them from the renderer.
        g.prepare();
        if (g.failure != null) return;
        for (&g.bodies, board) |*b, placement| {
            const at = placement orelse {
                body_drop(b.id);
                b.alive = false;
                continue;
            };
            body_place(b.id, at.p[0], at.p[1], at.p[2], at.yaw);
            body_read(b.id, &b.pose);
            if (b.kind == .cup) g.placed |= @as(u32, 1) << @intCast(b.local);
        }
    }
    pub fn puzzleWon(g: *const Game) bool {
        if (!g.lesson.onBoard() or g.phase != .settle or g.failure != null or g.n != bodyCount or !g.bodies[0].alive) return false;
        var margin: i32 = 0;
        for (coinValues, 0..) |amount, i| {
            switch (g.nearest(i)) {
                0 => margin += amount,
                1 => margin -= amount,
                else => {},
            }
        }
        return margin > 0;
    }
    pub fn restart(g: *Game) void {
        if (g.inn.mode != .online) g.table = 1 - g.table;
        if (g.nextTable < 2) g.nextTable = 1 - g.table;
        g.round = 0;
        g.totalShots = 0;
        g.scores = @splat(0);
        g.layout();
        if (g.failure != null) return;
        g.enter(.setting);
    }
    pub fn reset(g: *Game, table: usize) void {
        var match = g.resetPreserving();
        match.inn = g.inn;
        match.net = g.net;
        match.role = g.role;
        match.table = table;
        match.choice = g.choice;
        match.nextTable = if (g.nextTable < 2) 1 - table else g.nextTable;
        match.players = g.players;
        g.* = match;
        g.prepare();
        if (g.failure != null) return;
        g.enter(.walk);
        @import("camera.zig").seed(g);
    }
    pub fn seated(g: *const Game, i: usize) bool {
        return g.placed & (@as(u32, 1) << @intCast(i)) != 0;
    }
    fn refresh(g: *Game) void {
        for (g.bodies[0..g.n], 0..) |*b, i| {
            if (!b.alive or b.id < 0) continue;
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
        if (g.lesson.onBoard()) {
            // Show the ordinary award markers without recording match points.
            for (&g.awarded, 0..) |*award, i| award.* = g.nearest(i);
            g.enter(.settle);
            return;
        }
        if (g.training) {
            if (!g.bodies[g.player].alive or !g.anyCoin()) g.layout();
            if (g.failure != null) return;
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
        if (tracing()) _ = printf("round %d shots=%d/%d/%d/%d awards=%d,%d,%d,%d totals=%d/%d/%d/%d\n", @as(c_int, @intCast(g.round + 1)), @as(c_int, g.shots[0]), @as(c_int, g.shots[1]), @as(c_int, g.shots[2]), @as(c_int, g.shots[3]), g.awarded[0], g.awarded[1], g.awarded[2], g.awarded[3], @as(c_int, g.scores[0]), @as(c_int, g.scores[1]), @as(c_int, g.scores[2]), @as(c_int, g.scores[3]));
    }
    pub fn rankedActive(g: *const Game) bool {
        return g.net.matchID != 0 and g.phase != .finish;
    }
    pub fn awaitingBoard(g: *const Game) bool {
        return g.rankedActive() and !g.net.live and (g.net.paused or (g.riichi() and g.mahjong.phase == 0));
    }
    pub fn forfeited(g: *const Game, i: usize) bool {
        return g.net.receipt[3] & (@as(u32, 1) << @intCast(i)) != 0;
    }
    pub fn highScore(g: *const Game) u8 {
        var high: u8 = 0;
        for (g.scores[0..g.players], 0..) |score, i| {
            if (!g.forfeited(i)) high = @max(high, score);
        }
        return high;
    }
    pub fn winner(g: *const Game) i32 {
        const high = g.highScore();
        var win: i32 = -1;
        for (g.scores[0..g.players], 0..) |val, i| if (!g.forfeited(i) and val == high) {
            if (win >= 0) return -1;
            win = @intCast(i);
        };
        return win;
    }
    pub fn fire(g: *Game, velocity: V) void {
        if (g.failure != null or g.player >= g.n) return;
        const b = g.bodies[g.player];
        if (b.id < 0) return;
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
        if (g.failure != null) return;
        g.tick += dt;
        while (g.tick >= 1.0 / @as(f32, stepsPerSecond)) {
            g.tick -= 1.0 / @as(f32, stepsPerSecond);
            const active = physics_step();
            if (active < 0) {
                g.failure = "Jolt could not finish the physics step";
                return;
            }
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
pub const resultsAt = 1.7;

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
    if (!g.riichi() and (input.keys & 8 != 0 or (press and ui.help.hot(input)))) {
        g.help = true;
        if (g.phase == .aim and g.player == g.localPlayer()) inputDriver.cancel(g);
        sound(0, 0.5);
        return true;
    }
    return false;
}
fn crossed(prev: f32, now: f32, time: f32) bool {
    return prev < time and now >= time;
}
pub fn update(g: *Game, raw: d.Input) void {
    if (g.failure != null) return;
    const dt = raw.dt;
    const prev = g.time;
    g.clock += dt;
    g.contactCount = 0;
    if (g.phase == .opening or g.phase == .returning) {
        g.time += dt;
        if (g.phase == .opening) {
            for ([_]f32{ 0.18, 0.69, 1.02, 2.03, 2.50, 2.94, 3.38, 3.82 }) |t| if (crossed(prev, g.time, t)) sound(16, 0.41);
            if (crossed(prev, g.time, 1.18)) sound(12, 0.6);
            if (crossed(prev, g.time, 1.32)) sound(13, 0.52);
            if (crossed(prev, g.time, 2.38) or crossed(prev, g.time, 4.95)) sound(14, 0.44);

            if (g.time >= openSeconds) g.enter(.welcome);
        } else {
            if (crossed(prev, g.time, 0.36)) sound(15, 0.52);
            if (g.time >= returnSeconds) g.enter(.welcome);
        }
        return;
    }
    if (g.phase == .setting) {
        // The practice board already shows its toolbar during setup.
        if (g.training and toolbar(g, raw)) return;
        g.time += dt;
        for (g.bodies[0..g.n], 0..) |b, i| {
            if (!b.alive or b.kind == .cup or !crossed(prev, g.time, @import("staging.zig").land(g, i))) continue;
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
    const menu = g.phase != .choose;
    const consumed = menu and toolbar(g, raw);
    if (consumed and g.net.mode != .host and g.net.mode != .guest) return;
    // Help owns local input, but the other seats still need the clock,
    // arrival cues and authoritative physics to keep running.
    const input = if (consumed) d.Input{ .dt = dt, .x = 0, .y = 0, .keys = 0, .down = 0, .pressed = 0, .released = 0, .cancel = 0 } else raw;
    const press = input.pressed != 0;
    const confirm = input.keys & 2 != 0;
    const cancelled = inputDriver.cancelRequested(g, input);
    if (!g.rankedActive() and !cancelled and (input.keys & 1 != 0 or (g.phase != .welcome and g.phase != .finish and menu and press and ui.back.hot(input)))) {
        if (g.phase == .welcome) {
            g.inn.back();
            return;
        }
        g.enter(if (g.phase == .choose) .welcome else .returning);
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
        .choose, .wait => {}, // Only the network layer can assign a seat or start a match.
        .walk => {
            if (crossed(prev, g.time, 0.36)) sound(15, 0.54);
            if (g.time >= walkSeconds) g.enter(.wait);
        },
        .arrive => {
            if (crossed(prev, g.time, 0.85)) sound(15, 0.47);
            if (g.time >= arriveSeconds) g.enter(.setting);
        },
        .aim => {
            if (g.player == g.localPlayer() and !cancelled and inputDriver.update(g, input)) {
                g.fire(g.aim * s(launchSpeed(g.power)));
            }
        },
        .rolling => g.move(dt),
        .settle => {
            if (g.time >= resultsAt and (confirm or (press and ui.next.hot(input)))) {
                if (g.round == 2) {
                    g.enter(.finish);
                    sound(5, 0.85);
                } else {
                    g.round += 1;
                    g.layout();
                    if (g.failure != null) return;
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
