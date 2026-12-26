// Render-only feedback. The only source of awards is Game.advance.
const d = @import("draw.zig");
const r = @import("rules.zig");
const h = @import("hud.zig");
const controls = @import("controls.zig");
const path = @import("path.zig");
const staging = @import("staging.zig");
const fl = d.fl;
const v = d.v;
const s = d.s;
const ink = 0x191321;
const gold = 0xffc65a;
const white = 0xfff5ce;

const Timbre = struct { sound: c_int, hot: u32, cold: u32 };
fn timbre(kind: r.Kind) Timbre {
    return switch (kind) {
        .crest => .{ .sound = 9, .hot = 0xffec9a, .cold = 0xff9136 },
        .coin => .{ .sound = 2, .hot = 0xfffee7, .cold = 0x9dceff },
        .cup => .{ .sound = 8, .hot = 0xffefae, .cold = 0xe19330 },
        .log => .{ .sound = 3, .hot = 0xf5b769, .cold = 0x9a481f },
        .shard => .{ .sound = 11, .hot = 0xb6f6ff, .cold = 0x659aea },
    };
}
fn material(g: *const r.Game, a: c_int, b: c_int) r.Kind {
    const first = if (r.contactIndex(a)) |i| g.bodies[i].kind else .log;
    const second = if (r.contactIndex(b)) |i| g.bodies[i].kind else .log;
    // A wood block striking silver should ring even if the block made contact first.
    for ([_]r.Kind{ .coin, .shard, .cup, .log }) |k| if (first == k or second == k) return k;
    return .crest;
}
const Burst = struct {
    age: f32 = 1,
    center: d.V = d.zero,
    normal: d.V = d.zero,
    kind: r.Kind = .crest,
    force: f32 = 0,
};
pub const State = struct {
    bursts: [12]Burst = @splat(.{}),
    cursor: usize = 0,
    tail: [18]d.V = undefined,
    length: usize = 0,
    notch: usize = 0,
    pulse: [r.tokenCount]f32 = @splat(0),
    release: d.V = undefined,
    edge: ?d.Point = null,
};
pub fn step(g: *r.Game, dt: f32, shown: ?@import("motion.zig").Presentation) void {
    // Never draw a ribbon across a reconnect or keep the old shot's sparks.
    if (shown != null and shown.?.restart) g.effects = .{};
    if (g.net.paused) return;
    if (g.phase != .rolling) {
        if (g.help) return;
        const n: usize = if (g.phase == .aim and (g.drag or g.controls.precision)) @intFromFloat(g.power * 6) else 0;
        if (n > g.effects.notch) r.sound(10, g.power);
        g.effects.notch = n;
        return;
    }
    if (g.help and g.training) return;
    for (&g.effects.bursts) |*b| b.age += dt;
    for (&g.effects.pulse) |*p| p.* = @max(0, p.* - dt * 2.7);

    // Store the actual path, including deflections and the remote player's shots.
    const pawn = g.bodies[g.player];
    if (pawn.alive) {
        const p = pawn.pos();
        if (g.effects.length == 0) g.effects.release = p + g.strike + v(0, 0.15, 0);
        const delta = if (g.effects.length == 0) d.zero else p - g.effects.tail[g.effects.length - 1];
        if (g.effects.length == 0 or d.dot(delta, delta) > 0.0025) {
            if (g.effects.length == g.effects.tail.len) {
                for (1..g.effects.tail.len) |i| g.effects.tail[i - 1] = g.effects.tail[i];
                g.effects.length -= 1;
            }
            g.effects.tail[g.effects.length] = p;
            g.effects.length += 1;
        }
    }

    // One voice per material per frame, even when the whole stack collapses.
    var peaks: [5]f32 = @splat(0);
    if (shown != null and shown.?.dropped) r.sound(4, 0.55);
    const contacts = if (shown) |sample| sample.contacts else g.contacts[0..g.contactCount];
    for (contacts) |contact| {
        if (contact.speed < 0.54) continue;
        const kind = material(g, contact.a, contact.b);
        const strength = d.clamp(contact.speed / 7.8);
        for ([_]c_int{ contact.a, contact.b }) |id| {
            const i = r.contactIndex(id) orelse continue;
            if (i >= g.effects.pulse.len) continue;
            const p = &g.effects.pulse[i];
            p.* = @max(p.*, 0.5 + 0.5 * strength);
        }
        const idx = @backingInt(kind);
        if (peaks[idx] >= strength) continue;
        peaks[idx] = strength;
        g.effects.bursts[g.effects.cursor] = .{
            .age = 0,
            .center = contact.pos(),
            .normal = v(contact.nx, contact.ny, contact.nz),
            .kind = kind,
            .force = strength,
        };
        g.effects.cursor = (g.effects.cursor + 1) % g.effects.bursts.len;
    }
    for (peaks, 0..) |peak, i| if (peak > 0) {
        const k: r.Kind = @fromBackingInt(@intCast(i));
        r.sound(timbre(k).sound, 0.12 + 0.82 * @sqrt(peak));
    };
}

fn burst(t: d.T, b: Burst, seed: usize) void {
    const duration = 0.25 + b.force * 0.32;
    if (b.age >= duration) return;
    const palette = timbre(b.kind);
    const u = b.age / duration;
    const power = 0.38 + 0.62 * b.force;
    const at = t.move(b.center[0], b.center[1], b.center[2]);
    // Freshly broken fibres, spilling drops, or thin hot streaks. Split the
    // fan across the contact plane instead of the world origin of the shooter.
    const count: usize = @intFromFloat(5 + 12 * b.force);
    const flight = b.age + 0.034;
    for (0..count) |i| {
        const k = i + 37 * seed;
        const spread = d.circle(2.4 * fl(i) + d.rand(k));
        const dir = spread + b.normal * s(0.6 - d.rand(k + 15) * 1.2);
        const drift = dir * s((0.72 + 2.8 * d.rand(k + 11)) * flight * power);
        const rise = flight * ((1.8 + 2.8 * d.rand(k + 5)) * power - 6 * flight);
        const p = at.move(drift[0], rise + drift[1], drift[2]).yaw(fl(i) * 2.4).roll(flight * (8 + fl(i)));
        if (p.p[1] < 0.025) continue;
        const size = power * (1 - u) * (0.043 + 0.049 * d.rand(k + 21));
        const color = if (i % 3 == 0 or u > 0.57) palette.cold else palette.hot;
        switch (b.kind) {
            .cup => d.cyl(p, size * 0.65, size * 1.7, 6, color, .lit),
            .log => d.box(p, size * 2.55, size * 0.56, size * 0.9, color, .wood),
            else => d.box(p, size * 2.8, size * 0.54, size * 0.54, color, .ink),
        }
    }
    if (u < 0.51) {
        const ring = t.move(b.center[0], 0.026, b.center[2]);
        const flash = (1 - u / 0.51) * power;
        const radius = 0.36 + u * 2.1 * power;
        d.arc(ring, radius, radius, 32, palette.cold, .ink, @intFromFloat(115 * flash * flash), 0);
        d.arc(ring, radius, 0.06 * (1 - u), 32, palette.hot, .ink, @intFromFloat(225 * flash), 5);
    }
}

fn aiming(g: *r.Game, t: d.T) void {
    g.effects.edge = null;
    if (g.controls.cancelled) return;
    const pawn = g.bodies[g.player];
    const color = r.colors[g.player];
    const at = t.move(pawn.pose.x, 0.034, pawn.pose.z);
    const cycle = g.clock * 1.35;
    d.arc(at, r.radius + 0.068, 0.024, 48, color, .ink, 214, 0);
    const active = g.drag or g.controls.precision or g.power > 0;
    for (0..4) |i| {
        const k = fl(i) * d.pi * 0.5;
        const tab = at.yaw(k + cycle * 0.15).move(0, 0, r.radius + 0.122 + 0.016 * @sin(cycle * 2)).yaw(d.pi / 4);
        d.box(tab, 0.076, 0.014, 0.076, if (active) white else color, .ink);
    }
    if (!active or g.power <= 0.03) return;
    const right = d.cross(d.Y, g.aim);
    // Clip the painted line to the first footprint a sliding crest reaches.
    // The tip projects a little beyond the centre toward the contact patch.
    const reach = 0.96 + r.halfW * g.power;
    const start = pawn.pos();
    const end = start + g.aim * s(reach);
    var stop = reach;
    for (g.bodies[0..g.n], 0..) |b, i| {
        if (i == g.player or !b.alive) continue;
        if (path.first(b, start, end, r.radius)) |hit| stop = @min(stop, reach * hit + r.radius * 0.65);
    }
    for ([_]f32{ g.aim[0], g.aim[2] }, [_]f32{ start[0], start[2] }, [_]f32{ r.halfW, r.halfL }) |dir, origin, size| {
        if (dir == 0) continue;
        const limit = ((if (dir > 0) size else -size) - origin) / dir;
        if (limit <= stop) {
            stop = limit;
            // At a low angle the crest hides a painted arrow on the rim.
            g.effects.edge = d.project(at.p + g.aim * s(stop) + v(0, 0.18, 0));
        }
    }
    var dist: f32 = r.radius + 0.16;
    while (dist < stop - 0.18) : (dist += 0.18) {
        const p = at.p + g.aim * s(dist);
        const dash = d.T{ .p = p, .x = right, .z = g.aim };
        const k = if (@mod(dist - g.clock * 0.68, 1) < 0.22) @as(f32, 1.48) else 1;
        d.box(dash, 0.043 * k, 0.011, 0.083 * k, white, .ink);
    }
    // Broad, split arrowhead, projected in the same plane as the rigid body.
    if (g.effects.edge != null) return;
    const head = d.T{ .p = at.p + g.aim * s(stop), .x = right, .z = g.aim };
    for (r.sides) |side| {
        const wing = head.move(side * 0.107, 0.009, -0.132).yaw(-side * 0.66);
        d.box(wing, 0.105, 0.018, 0.377, ink, .ink);
        d.box(wing.move(0, 0.016, 0), 0.059, 0.018, 0.337, gold, .ink);
    }
}

fn onTable(p: d.V) bool {
    return p[1] >= 0 and @abs(p[0]) <= r.halfW and @abs(p[2]) <= r.halfL;
}

// Touchdowns share the same frame as the sound cue and take their position
// directly from the destination body. The wood sheds a few warm flecks.
fn landings(g: *const r.Game) void {
    for (g.bodies[0..g.n], 0..) |b, i| {
        if (!b.alive or b.kind == .cup) continue;
        const u = (g.time - staging.land(g, i)) / 0.31;
        if (u < 0 or u >= 1) continue;
        const color = switch (b.kind) {
            .shard => @import("relic.zig").glow(b.local),
            .coin => timbre(.coin).cold,
            .crest => r.colors[b.local],
            .log => timbre(.log).hot,
            .cup => unreachable,
        };
        if (b.kind == .shard) {
            const shapes = @import("shapes.zig");
            const entry = shapes.base(d.rigid(b.pose)).move(shapes.breachX, 0.012, 0);
            for (0..6) |chip| {
                const seed = d.rand(chip + i * 17);
                const distance = (0.17 + 0.64 * seed) * d.ease(u);
                const arc = entry.yaw(fl(chip) * 2.4).move(distance, (1.23 + seed) * u * (1 - u), 0);
                const size = (1 - u) * 0.032;
                d.box(arc.roll(u * (4 + 6 * seed)), 3.8 * size, size, 1.6 * size, if (chip % 2 == 0) 0xe5a156 else 0x85442d, .wood);
            }
        }
        const wood = b.kind == .log;
        const scatter: f32 = if (wood) 0.27 else if (b.kind == .shard) 0.51 else b.dim[0];
        const base = d.tr(b.pose.x, if (wood) b.pose.y else 0.028, b.pose.z);
        const spread = scatter + 0.48 * d.ease(u);
        if (!wood) d.arc(base, spread, 0.055 * (1 - u), 32, color, .ink, @intFromFloat(209 * (1 - u)), 4);
        const count: usize = if (wood) 4 else 9;
        for (0..count) |j| {
            const mark = base.yaw(d.tau * fl(j) / fl(count) + fl(i));
            const height = 4 * u * (1 - u) * (0.064 + 0.29 * d.rand(12 * i + j));
            const spark = mark.move(spread, height, 0).roll(1.1 - 2 * u);
            const size = 0.035 * (1 - u);
            d.box(spark, size * 2.7, size, size, color, if (wood) .wood else .ink);
        }
    }
}

pub fn world(g: *r.Game, t: d.T) void {
    if (g.phase == .setting) return landings(g);
    if (g.phase == .aim) aiming(g, t);
    if (g.phase != .rolling) return;
    if (g.effects.length > 0 and g.time < 0.16) {
        const at = d.T{ .p = t.p + g.effects.release, .x = d.scene.right, .y = d.scene.up, .z = -d.scene.front };
        const fade = 1 - g.time / 0.16;
        for (0..7) |i| {
            const ray = at.roll(fl(i) * 0.49 + 0.11);
            const reach = 0.067 + 0.071 * d.rand(19 + i);
            d.box(ray.move(0.18 - 0.14 * fade + reach * 0.5, 0, 0), reach * fade, 0.018 * fade, 0.011, if (i % 2 == 0) gold else white, .ink);
        }
    }
    for (g.bodies[0..g.effects.pulse.len], 0..) |body, i| {
        if (!body.alive or g.effects.pulse[i] == 0) continue;
        const rim = t.move(body.pose.x, 0.036, body.pose.z);
        const color = if (body.kind == .coin) timbre(.coin).cold else r.colors[body.local];
        d.arc(rim, body.dim[0] + 0.145 - g.effects.pulse[i] * 0.09, 0.054 * g.effects.pulse[i], 36, color, .ink, @intFromFloat(g.effects.pulse[i] * 255), 6);
    }
    const pawn = g.bodies[g.player];
    const speed = d.clamp(pawn.pose.speed * 0.4);
    if (pawn.alive and g.effects.length > 1 and speed > 0.03) for (1..g.effects.length) |i| {
        const a = g.effects.tail[i - 1];
        const b = g.effects.tail[i];
        if (!onTable(a) or !onTable(b)) continue;
        const k = fl(i) / fl(g.effects.length);
        const pos = t.p + (a + b) * s(0.5);
        const p = v(pos[0], 0.033, pos[2]);
        const dir = (b - a) * v(1, 0, 1);
        const span = @sqrt(d.dot(dir, dir));
        if (span < 0.001) continue;
        const axis = dir / s(span);
        const ribbon = d.T{ .p = p, .z = axis, .x = d.cross(d.Y, axis) };
        d.box(ribbon, 0.087 * k * speed, 0.012, span * 0.77, r.colors[g.player], .ink);
    };
    for (g.effects.bursts, 0..) |b, i| burst(t, b, i);
}

// Project each solid onto the two axes across the coin's sight line.
// All three layers of a wood stack contribute to the height of the leader.
fn obstruction(g: *const r.Game, idx: usize) ?f32 {
    const eye = d.scene.eye;
    const ray = g.bodies[idx].pos() - eye;
    const right = d.norm(d.cross(ray, d.scene.up));
    const up = d.norm(d.cross(right, ray));
    var hidden = false;
    var roof: f32 = d.viewport.height;
    for (g.bodies[0..g.n], 0..) |b, i| {
        if (i == idx or !b.alive) continue;
        var parts = b.solids();
        while (parts.next()) |part| {
            const delta = part.frame.p - eye;
            const depth = d.dot(delta, ray);
            if (depth <= 0 or depth >= d.dot(ray, ray)) continue;
            if (@abs(d.dot(delta, right)) > part.extent(right)) continue;
            if (path.intersect(part, eye, g.bodies[idx].pos(), 0) != null) hidden = true;
            const top = part.frame.p + up * s(part.extent(up));
            roof = @min(roof, d.project(top).y);
        }
    }
    return if (hidden) roof else null;
}

test "coin sight lines and the camera distinguish protruding handles and guards from clear paths" {
    const expect = @import("std").testing.expect;
    const shapes = @import("shapes.zig");
    const camera = @import("camera.zig");
    defer d.scene = .{};
    var g = r.Game{ .phase = .aim, .n = 2 };
    const pose = d.Pose{ .x = 0, .y = 0, .z = 0, .qx = 0, .qy = 0, .qz = 0, .qw = 1, .speed = 0 };
    g.bodies[0] = .{ .kind = .crest, .id = 1, .pose = pose, .dim = v(r.radius, 2 * r.crestHalf, r.radius) };
    for ([_]r.Kind{ .cup, .shard }) |kind| {
        const cup = kind == .cup;
        const dim = if (cup) v(shapes.cupRadius, 2 * shapes.cupBase, shapes.cupRadius) else v(shapes.width, shapes.height, shapes.depth);
        const obstacle = &g.bodies[1];
        obstacle.* = .{ .kind = kind, .id = 2, .dim = dim, .pose = pose };
        obstacle.pose.y = dim[1] / 2;
        // Aim at the outermost handle or guard part, independent of table order.
        const outside = if (cup) d.X else d.Z;
        const parts: []const shapes.Part = if (cup) &shapes.cup else &shapes.relic;
        var at = obstacle.pos();
        for (parts) |part| {
            const p = part.at(d.rigid(obstacle.pose)).p;
            if (d.dot(p, outside) > d.dot(at, outside)) at = p;
        }
        const delta = (if (cup) d.Z else d.X) * s(2) + d.Y * s(at[1] - r.coinHalf);
        for ([_]bool{ true, false }) |hit| {
            const center = if (hit) at else at + outside * s(0.55);
            d.scene.eye = center + delta;
            d.scene.front = d.norm(-delta);
            const target = center - delta;
            g.bodies[0].pose.x = target[0];
            g.bodies[0].pose.y = target[1];
            g.bodies[0].pose.z = target[2];
            try expect(camera.obstructs(&g, 1) == hit);
            try expect((obstruction(&g, 0) != null) == hit);
        }
        if (cup) {
            // Same shot as tests/bounce.cpp. The crest clears the barrel and clips a lug.
            try expect(path.first(obstacle.*, v(0.78, 0, 2), v(0.78, 0, -2), r.radius) != null);
            try expect(path.first(obstacle.*, v(1.05, 0, 2), v(1.05, 0, -2), r.radius) == null);
        } else {
            // Just outside the base, a crest still passes beneath the high guard.
            const z = shapes.depth / 2 + r.radius + 0.03;
            try expect(path.first(obstacle.*, v(2, 0, z), v(-2, 0, z), r.radius) == null);
        }
    }
}

fn ghostCoin(center: d.Point, rx: f32, ry: f32) void {
    const silver = 0xd2e8ff;
    for (0..7) |i| {
        const x = (fl(i) - 3) * rx * 0.22;
        const y = (if (i == 0 or i == 6) 0.59 else @as(f32, 0.81)) * ry;
        d.line(center.x + x - 0.13 * rx, center.y + y, center.x + x + 0.13 * rx, center.y - y, 2, silver, 133);
    }
    var a = d.X;
    for (1..21) |i| {
        const b = d.circle(fl(i) * d.tau / 20);
        const x = center.x + a[0] * rx;
        const y = center.y + a[2] * ry;
        const x2 = center.x + b[0] * rx;
        const y2 = center.y + b[2] * ry;
        d.line(x, y, x2, y2, 5, ink, 166);
        if (i % 4 != 0) d.line(x, y, x2, y2, 2.4, silver, 245);
        a = b;
    }
}

fn aboveCancel(g: *const r.Game, x: f32, y: f32, halfWidth: f32) f32 {
    if (!(g.drag or g.controls.precision) or g.player != g.localPlayer()) return y;
    const pad = controls.cancelZone(g);
    if (@abs(x - pad.x) < controls.cancelWidth / 2 + halfWidth and @abs(y - pad.y) < controls.cancelHeight / 2 + 24)
        return pad.y - controls.cancelHeight / 2 - 24;
    return y;
}

// Faces stay unsigned during play. The score reveal reads the authoritative
// per-coin award once, including equal-distance ties and unclaimed silver.
const Pin = struct {
    at: d.Point,
    coin: usize,
    color: u32,
    owner: i32,
    rise: f32,
};

fn placePin(g: *const r.Game, pins: []const Pin, preferred: d.Point) ?d.Point {
    const finite = @import("std").math.isFinite;
    if (!finite(preferred.x) or !finite(preferred.y)) return null;
    const half: f32 = if (g.phase == .settle) 47 else 23;
    var x = preferred.x;
    // A coin can stop immediately behind another player's crest. Leave
    // that crest visible and move the little flag to the nearer side.
    for (g.bodies[0..g.players]) |b| {
        if (!b.alive) continue;
        const p = b.pos();
        if (!d.visible(p)) continue;
        const crest = d.project(p);
        const scale = d.scene.focal * d.viewport.cy / @max(0.01, d.dot(d.scene.front, p - d.scene.eye));
        // Ease back towards the leader as the award rises past the crest.
        var parts = b.solids();
        const clear = @abs(crest.y - preferred.y) - parts.next().?.extent(d.scene.up) * scale - 22;
        const gap = (r.radius * scale + half) * (1 - d.ease(clear / 32));
        if (@abs(x - crest.x) < gap) x = crest.x + if (x < crest.x) -gap else gap;
    }
    x = @round(@min(1220, @max(60, x)));
    const floor: f32 = if (g.drop > 0 and @abs(x - d.viewport.cx) < 104 + half) 620 else 671;
    const ceiling: f32 = if (g.controls.precision and @abs(x - 646) < 402 + half) 206 else 103;
    const initial = @round(@min(floor, @max(ceiling, preferred.y)));
    // Search at most a screenful in each direction, nearest row first.
    // Omit the label this frame if even the last row is obstructed.
    const spacing = 42;
    row: for (0..1 + 2 * @divTrunc(d.viewport.height, spacing)) |row_index| {
        const dy = fl((row_index + 1) / 2) * spacing;
        const y = initial + if (row_index % 2 == 0) dy else -dy;
        if (y < ceiling or y > floor or aboveCancel(g, x, y, half) != y) continue;
        for (pins) |other| {
            if (@abs(x - other.at.x) < 2 * half and @abs(y - other.at.y) < spacing) continue :row;
        }
        return .{ .x = x, .y = y };
    }
    return null;
}

test "coin pins skip non-finite positions and fully obstructed columns" {
    const std = @import("std");
    const g = r.Game{ .players = 0 };
    const top = d.Point{ .x = 300, .y = 103 };
    try std.testing.expect(placePin(&g, &.{}, .{ .x = top.x, .y = std.math.nan(f32) }) == null);
    try std.testing.expect(placePin(&g, &.{}, .{ .x = std.math.inf(f32), .y = top.y }) == null);
    var pins: [14]Pin = undefined;
    for (&pins, 0..) |*pin, i| pin.* = .{ .at = .{ .x = top.x, .y = top.y + fl(i) * 42 }, .coin = 0, .owner = -1, .color = 0, .rise = 0 };
    try std.testing.expect(placePin(&g, pins[0..2], top).?.y == top.y + 84);
    try std.testing.expect(placePin(&g, &pins, top) == null);
}

fn coins(g: *const r.Game) void {
    const settling = g.phase == .settle;
    var pins: [r.coinValues.len]Pin = undefined;
    var n: usize = 0;
    for (r.coinValues, 0..) |_, i| {
        const index = r.coinIndex(i);
        const body = g.bodies[index];
        if (!body.alive) continue;
        const p = body.pos();
        const depth = d.dot(d.scene.front, p - d.scene.eye);
        if (depth <= 0.06) continue;
        const center = d.project(p);
        if (!(center.x >= 0 and center.x <= d.viewport.width and center.y >= 0 and center.y <= d.viewport.height)) continue;
        const owner = if (settling) g.awarded[i] else g.nearest(i);
        const color: u32 = if (owner < 0) 0xc5bfaf else r.colors[@intCast(owner)];
        const rise = if (settling and owner >= 0) d.ease((g.time - 0.29 - 0.12 * fl(i)) / 0.74) else 0;
        const lift = if (settling) rise * 58 else g.effects.pulse[index] * 10;

        // Project the current orientation, so a tipped or larger coin keeps
        // its outline and leader at the edge of its actual die.
        var parts = body.solids();
        const coin = parts.next().?;
        const scale = d.scene.focal * d.viewport.cy / depth;
        const ry = coin.extent(d.scene.up) * scale;
        const above = center.y - ry > (if (settling) @as(f32, 184) else 128);
        var tip = d.Point{ .x = center.x, .y = if (above) center.y - ry else center.y + ry };
        var x = center.x;
        var y = if (above) tip.y - 26 - lift else tip.y + 26 + lift * 0.55;
        if (obstruction(g, index)) |roof| {
            const rx = coin.extent(d.scene.right) * scale;
            ghostCoin(center, rx, ry);
            tip.y = center.y - ry;
            x += if (i % 2 == 0) @as(f32, -58) else 58;
            y = @min(roof - 27, tip.y - 72) - lift;
        }
        // Draw every leader before the badges so a line cannot cover a digit.
        const at = placePin(g, pins[0..n], .{ .x = x, .y = y }) orelse continue;
        pins[n] = .{ .at = at, .coin = i, .color = color, .owner = owner, .rise = rise };
        n += 1;
        d.line(at.x, at.y, tip.x, tip.y, 5, ink, 189);
        d.line(at.x, at.y, tip.x, tip.y, 2.5, color, 255);
        h.diamond(tip.x, tip.y, 1.3, color);
    }
    for (pins[0..n]) |pin| {
        const x = pin.at.x;
        const y = pin.at.y;
        const value = r.coinValues[pin.coin];
        const awarded = pin.rise > 0;
        const w: f32 = if (awarded) 84 else if (value == 3) 35 else 29;
        const bump = g.effects.pulse[r.coinIndex(pin.coin)] * 6;
        h.cut(x, y + 2, w + 4 + bump, 34 + bump, ink, 211);
        h.cut(x, y, w + bump, 30 + bump, pin.color, 255);
        h.cut(x, y, w - 5, 25, ink, 250);
        if (awarded) {
            h.icon(x - 22, y, @intCast(pin.owner), 1.78, pin.color);
            h.text(x + 3, y, 20, gold, "+");
            h.num(x + 23, y - 1, 24, white, value);
            const glint = 1 - @abs(2 * pin.rise - 1);
            h.diamond(x + w / 2 - 3, y - 11, 2.4 * glint, white);
        } else {
            h.num(x, y - 1, 22, if (value == 3) gold else white, value);
        }
    }
}

fn reticle(p: d.Point, compact: bool) void {
    h.diamond(p.x, p.y, 3.22, ink);
    h.diamond(p.x, p.y, 2.13, gold);
    h.diamond(p.x, p.y, 1.07, white);
    if (compact) return;
    for (r.sides) |sign| {
        d.fill(p.x + sign * 13 - 4, p.y - 2, 8, 5, ink, 255);
        d.fill(p.x - 2, p.y + sign * 13 - 4, 5, 8, ink, 255);
        d.fill(p.x + sign * 13 - 2, p.y - 1, 4, 2, white, 255);
        d.fill(p.x - 1, p.y + sign * 13 - 2, 2, 4, white, 255);
    }
}

fn rubber(g: *const r.Game, input: d.Input, color: u32) void {
    // The ring is the exact input dead zone. Neither endpoint follows the
    // camera or the avatar's hand while the view drops toward the table.
    const a = v(g.start.x, g.start.y, 0);
    const b = v(input.x, input.y, 0);
    const tone: u32 = if (g.power == 0) white else if (g.power >= 0.9) gold else color;
    for (0..8) |i| {
        const angle = fl(i) * d.pi / 4;
        const arc = d.circle(angle - 0.30) * s(controls.returnRadius);
        const end = d.circle(angle + 0.30) * s(controls.returnRadius);
        d.line(a[0] + arc[0], a[1] + arc[2], a[0] + end[0], a[1] + end[2], 5, ink, 216);
        d.line(a[0] + arc[0], a[1] + arc[2], a[0] + end[0], a[1] + end[2], 2.5, tone, 245);
    }
    h.diamond(a[0], a[1], 2, ink);
    h.diamond(a[0], a[1], 1.15, white);
    if (g.power == 0) return;
    const pull = d.norm(b - a);
    const side = v(pull[1], -pull[0], 0);
    const spread = 7 - 4 * g.power;
    for (r.sides) |sign| {
        const p = a + pull * s(controls.returnRadius - 1) + side * s(sign * spread);
        d.line(p[0], p[1], input.x, input.y, 5, ink, 193);
        d.line(p[0], p[1], input.x, input.y, 2.5, tone, 245);
    }
    h.diamond(input.x, input.y, 3.2, ink);
    h.diamond(input.x, input.y, 2, gold);
}

fn aimCue(g: *const r.Game, input: d.Input) void {
    const body = g.bodies[g.player];
    const base = body.pos();
    const center = base + v(0, 0.1, 0);
    const local = g.player == g.localPlayer();
    const color = r.colors[g.player];
    const dragging = g.drag and local;
    if (dragging) rubber(g, input, color);
    const hit = center + g.strike;
    if (!d.visible(hit)) return;
    const pos = d.project(center);
    const pin = d.project(hit);
    const radius = r.radius * d.scene.focal * d.viewport.cy / @max(0.01, d.dot(center - d.scene.eye, d.scene.front));
    if (!(g.drag or g.controls.precision or g.power > 0.02)) {
        if (local) {
            const y = pos.y - @max(21, radius * @abs(d.scene.front[1]) + 13) + 3 * @sin(g.clock * 4);
            for (r.sides) |side| {
                d.line(pos.x, y, pos.x + side * 10, y - 9, 6, ink, 220);
                d.line(pos.x, y, pos.x + side * 10, y - 9, 3, color, 255);
            }
        }
        return;
    }
    if (g.effects.edge) |tip| {
        const forward = d.norm(v(tip.x - pos.x, tip.y - pos.y, 0));
        const right = v(-forward[1], forward[0], 0);
        for (r.sides) |sign| {
            const wing = right * s(14 * sign) - forward * s(16);
            d.line(tip.x, tip.y, tip.x + wing[0], tip.y + wing[1], 11, ink, 225);
            d.line(tip.x, tip.y, tip.x + wing[0], tip.y + wing[1], 6, 0xff573d, 255);
        }
    }
    reticle(pin, dragging and @abs(pin.x - g.start.x) < 36 and @abs(pin.y - g.start.y) < 36);
    if (!local or g.power == 0 or g.controls.precision) return;

    // Keep the readout beside the crest, away from both the touch and the aim.
    const side: f32 = if (pos.x < 260 or (pos.x < 1020 and g.drag and g.start.x < d.viewport.cx)) 1 else -1;
    const x = @round(pos.x + side * (@min(radius, 124) + 85));
    var y = pos.y - 22 - 0.16 * radius;
    if (dragging) {
        y = @min(y, g.start.y - 52);
        if (@abs(input.x - x) < 98 and @abs(input.y - y) < 55) y = input.y - 58;
    }
    y = @round(@max(112, @min(652, aboveCancel(g, x, y, 72))));
    h.cut(x, y + 3, 129, 37, ink, 192);
    h.cut(x, y, 126, 33, 0x4d382b, 230);
    h.cut(x, y, 123, 30, ink, 240);
    for (0..10) |i| {
        const on = g.power * 10 > fl(i);
        const shade = if (!on) @as(u32, 0x51404a) else if (i >= 9) @as(u32, 0xff7646) else if (i >= 7) gold else color;
        const height = 9 + fl(i);
        d.fill(x - 53 + 5 * fl(i), y + 8 - height, 3, height, shade, 255);
    }
    h.num(x + 29, y - 1, 21, white, @intFromFloat(@round(g.power * 100)));
}

pub fn overlay(g: *const r.Game, input: d.Input) void {
    if (g.help or g.controls.cancelled or g.awaitingBoard() or g.lesson.step == .ending or g.lesson.step == .choice) return;
    if (g.phase == .settle and g.time < 1.5) {
        coins(g);
        return;
    }
    if (g.phase != .aim and g.phase != .rolling) return;
    coins(g);
    if (g.phase == .aim) aimCue(g, input);
    if (g.drop > 0) {
        const lost = g.bodies[g.lost];
        const y = 676 - 11 * d.ease(1 - g.drop);
        h.cut(d.viewport.cx, y, 203, 35, ink, 206);
        if (lost.kind == .crest) {
            h.icon(569, y, lost.local, 1.8, r.colors[lost.local]);
            h.text(660, y, 20, white, g.words().lost_crest);
        } else {
            h.num(568, y, 22, gold, r.coinValues[lost.local]);
            h.text(661, y, 20, white, g.words().lost_coin);
        }
    }
}
