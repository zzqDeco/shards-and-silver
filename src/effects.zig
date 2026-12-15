// Render-only feedback. The only source of awards is Game.advance.
const d = @import("draw.zig");
const r = @import("rules.zig");
const h = @import("hud.zig");
const controls = @import("controls.zig");
const path = @import("path.zig");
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
    const first = if (a == 0) .log else g.bodies[@intCast(a - 1)].kind;
    const second = if (b == 0) .log else g.bodies[@intCast(b - 1)].kind;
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
var bursts: [12]Burst = @splat(.{});
var cursor: usize = 0;
var tail: [18]d.V = undefined;
var length: usize = 0;
var notch: usize = 0;
var pulse: [6]f32 = @splat(0);
var release: d.V = undefined;
var edge: ?d.Point = null;

pub fn step(g: *r.Game, dt: f32) void {
    if (g.help) return;
    if (g.phase != .rolling) {
        length = 0;
        for (&bursts) |*b| b.age = 1;
        pulse = @splat(0);
        const n: usize = if (g.phase == .aim and (g.drag or g.controls.precision)) @intFromFloat(g.power * 6) else 0;
        if (n > notch) r.sound(10, g.power);
        notch = n;
        return;
    }
    for (&bursts) |*b| b.age += dt;
    for (&pulse) |*p| p.* = @max(0, p.* - dt * 2.7);

    // Store the actual path, including deflections and the remote player's shots.
    const pawn = g.bodies[g.player];
    if (pawn.alive) {
        const p = pawn.pos();
        if (length == 0) release = p + g.strike + v(0, 0.15, 0);
        const delta = if (length == 0) d.zero else p - tail[length - 1];
        if (length == 0 or d.dot(delta, delta) > 0.0025) {
            if (length == tail.len) {
                for (1..tail.len) |i| tail[i - 1] = tail[i];
                length -= 1;
            }
            tail[length] = p;
            length += 1;
        }
    }

    // One voice per material per frame, even when the whole stack collapses.
    var peaks: [5]f32 = @splat(0);
    for (g.contacts[0..g.contactCount]) |contact| {
        if (contact.speed < 0.54) continue;
        const kind = material(g, contact.a, contact.b);
        const strength = d.clamp(contact.speed / 7.8);
        for ([_]c_int{ contact.a, contact.b }) |id| if (id >= 1 and id <= 6) {
            const p = &pulse[@intCast(id - 1)];
            p.* = @max(p.*, 0.5 + 0.5 * strength);
        };
        const idx = @backingInt(kind);
        if (peaks[idx] >= strength) continue;
        peaks[idx] = strength;
        bursts[cursor] = .{
            .age = 0,
            .center = contact.pos(),
            .normal = v(contact.nx, contact.ny, contact.nz),
            .kind = kind,
            .force = strength,
        };
        cursor = (cursor + 1) % bursts.len;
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

fn aiming(g: *const r.Game, t: d.T) void {
    edge = null;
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
            edge = d.project(at.p + g.aim * s(stop) + v(0, 0.18, 0));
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
    if (edge != null) return;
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

pub fn world(g: *const r.Game, t: d.T) void {
    if (g.phase == .aim) aiming(g, t);
    if (g.phase != .rolling) return;
    if (length > 0 and g.time < 0.16) {
        const at = d.T{ .p = t.p + release, .x = d.right, .y = d.up, .z = -d.front };
        const fade = 1 - g.time / 0.16;
        for (0..7) |i| {
            const ray = at.roll(fl(i) * 0.49 + 0.11);
            const reach = 0.067 + 0.071 * d.rand(19 + i);
            d.box(ray.move(0.18 - 0.14 * fade + reach * 0.5, 0, 0), reach * fade, 0.018 * fade, 0.011, if (i % 2 == 0) gold else white, .ink);
        }
    }
    for (g.bodies[0..3], 0..) |body, i| {
        if (!body.alive or pulse[i] == 0) continue;
        const rim = t.move(body.pose.x, 0.036, body.pose.z);
        d.arc(rim, r.radius + 0.145 - pulse[i] * 0.09, 0.054 * pulse[i], 36, r.colors[i], .ink, @intFromFloat(pulse[i] * 255), 6);
    }
    const pawn = g.bodies[g.player];
    const speed = d.clamp(pawn.pose.speed * 0.4);
    if (pawn.alive and length > 1 and speed > 0.03) for (1..length) |i| {
        const a = tail[i - 1];
        const b = tail[i];
        if (!onTable(a) or !onTable(b)) continue;
        const k = fl(i) / fl(length);
        const pos = t.p + (a + b) * s(0.5);
        const p = v(pos[0], 0.033, pos[2]);
        const dir = (b - a) * v(1, 0, 1);
        const span = @sqrt(d.dot(dir, dir));
        if (span < 0.001) continue;
        const axis = dir / s(span);
        const ribbon = d.T{ .p = p, .z = axis, .x = d.cross(d.Y, axis) };
        d.box(ribbon, 0.087 * k * speed, 0.012, span * 0.77, r.colors[g.player], .ink);
    };
    for (bursts, 0..) |b, i| burst(t, b, i);
}

// Project each rigid body onto the two axes across the coin's sight line.
// All three layers of a wood stack contribute to the height of the leader.
fn halfExtent(b: r.Body, t: d.T, axis: d.V) f32 {
    const q = @abs(v(d.dot(axis, t.x), d.dot(axis, t.y), d.dot(axis, t.z)));
    return switch (b.kind) {
        .log, .shard => d.dot(q, b.dim) * 0.5,
        .crest, .cup, .coin => b.dim[0] * @sqrt(q[0] * q[0] + q[2] * q[2]) + b.dim[1] * 0.5 * q[1],
    };
}

fn obstruction(g: *const r.Game, idx: usize) ?f32 {
    const eye = d.eye - r.origin(g);
    const ray = g.bodies[idx].pos() - eye;
    const right = d.norm(d.cross(ray, d.up));
    const up = d.norm(d.cross(right, ray));
    var hidden = false;
    var roof: f32 = 720;
    for (g.bodies[0..g.n], 0..) |b, i| {
        if (i == idx or !b.alive) continue;
        const delta = b.pos() - eye;
        const depth = d.dot(delta, ray);
        if (depth <= 0 or depth >= d.dot(ray, ray)) continue;
        const t = d.rigid(b.pose);
        if (@abs(d.dot(delta, right)) > halfExtent(b, t, right)) continue;
        const height = halfExtent(b, t, up);
        if (path.blocks(b, eye, g.bodies[idx].pos(), 0)) hidden = true;
        const top = r.origin(g) + b.pos() + up * s(height);
        roof = @min(roof, d.project(top).y);
    }
    return if (hidden) roof else null;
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

// A pin lives above the physical coin, clear of its engraved face. Colour
// shows the current nearest crest. Show a signed value only after settlement.
fn coins(g: *const r.Game) void {
    var pinned: [3]d.Point = undefined;
    var n: usize = 0;
    for (0..3) |i| {
        const body = g.bodies[3 + i];
        if (!body.alive) continue;
        const p = r.origin(g) + body.pos() + v(0, 0.083, 0);
        if (!d.visible(p)) continue;
        const anchor = d.project(p);
        const settling = g.phase == .settle;
        const owner = if (settling) g.awarded[i] else g.nearest(i);
        const awarded = settling and owner >= 0 and g.time > 0.3 + 0.14 * fl(i);
        const color: u32 = if (owner < 0) 0xc5bfaf else r.colors[@intCast(owner)];
        const k = d.ease(g.time - 0.3 - 0.14 * fl(i));
        const radius = 0.283 * d.focal * 360 / d.dot(d.front, p - d.eye);
        const clearance = @min(63, radius * @abs(d.front[1])) + 24;
        var x = anchor.x;
        // Keep the same side of the coin throughout the rise. The first
        // row near the score strip needs room below its anchor.
        const above = anchor.y - clearance > (if (settling) @as(f32, 161) else 103);
        const rise = if (awarded) k * 58 else pulse[3 + i] * 10;
        var y = @round(if (above) anchor.y - clearance - rise else anchor.y + clearance + rise * 0.55);
        var tip = d.Point{ .x = anchor.x, .y = anchor.y - (if (above) clearance - 22 else 22 - clearance) };
        if (obstruction(g, 3 + i)) |roof| {
            const center = d.project(r.origin(g) + body.pos());
            const facing = @abs(d.dot(d.norm(p - d.eye), d.rigid(body.pose).y));
            const height = radius * (facing + body.dim[1] * 0.5 / body.dim[0]);
            ghostCoin(center, radius, height);
            tip = .{ .x = center.x, .y = center.y - height };
            // Keep the leader on one side as the camera pans across centre.
            x += if (i == 0) @as(f32, -58) else 58;
            y = @round(@max(106, @min(roof - 27, tip.y - 72) - rise));
        }
        x = @round(@min(1220, @max(60, x)));
        y = aboveCancel(g, x, y, 20);
        // With three coins there are at most two occupied rows to skip.
        const gap: f32 = if (settling) 95 else 37;
        const stride: f32 = if (y > 186) -39 else 39;
        for (0..n) |_| {
            for (pinned[0..n]) |other| {
                if (@abs(x - other.x) < gap and @abs(y - other.y) < 38) {
                    y = other.y + stride;
                    break;
                }
            } else break;
        }
        pinned[n] = .{ .x = x, .y = y };
        n += 1;
        if (y > 673 or y < 88) continue;
        d.line(x, y, tip.x, tip.y, 5, ink, 189);
        d.line(x, y, tip.x, tip.y, 2.5, color, 255);
        h.diamond(tip.x, tip.y, 1.3, color);
        const w: f32 = if (awarded) 84 else 29;
        const a = pulse[3 + i] * 6;
        h.cut(x, y + 2, w + 4 + a, 34 + a, ink, 211);
        h.cut(x, y, w + a, 30 + a, color, 255);
        if (awarded) {
            h.cut(x, y, w - 4, 26, ink, 255);
            h.icon(x - 22, y, @intCast(owner), 1.78, color);
            h.text(x + 3, y, 20, gold, "+");
            h.num(x + 23, y - 1, 24, white, i + 1);
            const glint = 1 - @abs(2 * k - 1);
            if (glint > 0.12) h.diamond(x + w / 2 - 3, y - 11, 2.4 * glint, white);
        } else {
            h.cut(x, y, 24, 25, ink, 250);
            h.num(x, y - 1, 22, white, i + 1);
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
    const base = r.origin(g) + body.pos();
    const center = base + v(0, 0.1, 0);
    const local = g.player == g.localPlayer();
    const color = r.colors[g.player];
    const dragging = g.drag and local;
    if (dragging) rubber(g, input, color);
    const hit = if (dragging or g.controls.precision) base + g.controls.contact else center + g.strike;
    if (!d.visible(hit)) return;
    const pos = d.project(center);
    const pin = d.project(hit);
    const radius = r.radius * d.focal * 360 / d.dot(center - d.eye, d.front);
    if (!(g.drag or g.controls.precision or g.power > 0.02)) {
        if (local) {
            const y = pos.y - @max(21, radius * @abs(d.front[1]) + 13) + 3 * @sin(g.clock * 4);
            for (r.sides) |side| {
                d.line(pos.x, y, pos.x + side * 10, y - 9, 6, ink, 220);
                d.line(pos.x, y, pos.x + side * 10, y - 9, 3, color, 255);
            }
        }
        return;
    }
    if (edge) |tip| {
        const forward = d.norm(v(tip.x - pos.x, tip.y - pos.y, 0));
        const right = v(-forward[1], forward[0], 0);
        for (r.sides) |sign| {
            const wing = right * s(14 * sign) - forward * s(16);
            d.line(tip.x, tip.y, tip.x + wing[0], tip.y + wing[1], 11, ink, 225);
            d.line(tip.x, tip.y, tip.x + wing[0], tip.y + wing[1], 6, 0xff573d, 255);
        }
    }
    reticle(pin, dragging and @abs(pin.x - g.start.x) < 36 and @abs(pin.y - g.start.y) < 36);
    if (!local or g.power == 0) return;

    // Keep the readout beside the crest, away from both the touch and the aim.
    const side: f32 = if (pos.x < 260 or (pos.x < 1020 and g.drag and g.start.x < 640)) 1 else -1;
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
    if (g.help or g.controls.cancelled) return;
    if (g.phase == .settle and g.time < 1.5) {
        coins(g);
        return;
    }
    if (g.phase != .aim and g.phase != .rolling) return;
    coins(g);
    if (g.phase == .aim) aimCue(g, input);
    if (g.drop > 0) {
        const crest = g.lost < 3;
        const y = 676 - 11 * d.ease(1 - g.drop);
        h.cut(640, y, 203, 35, ink, 206);
        if (crest) {
            h.icon(569, y, g.lost, 1.8, r.colors[g.lost]);
            h.text(660, y, 20, white, "家徽出界");
        } else {
            h.num(568, y, 22, gold, g.lost - 2);
            h.text(661, y, 20, white, "银币落桌");
        }
    }
}
