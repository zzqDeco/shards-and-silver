// The table is dressed in canonical board space. Each path ends at the
// settled rigid body's pose, including the small tilt of stacked timbers.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const relic = @import("relic.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const fl = d.fl;
const ease = d.ease;

pub fn land(index: usize) f32 {
    if (index < r.coinStart) return 9.05 + fl(index) * 0.24;
    if (index < r.cupStart) return 8.16 + fl(index - r.coinStart) * 0.22;
    if (index < r.shardStart) return 0; // Cups are already on the table.
    if (index < r.logStart) return r.propTime(index - r.shardStart);
    // Both maps list the supporting timbers before their spans.
    return 9.04 + fl(index - r.logStart) * 0.129;
}

pub fn owner(g: *const r.Game, i: usize) usize {
    return if (i < g.players) i else 0;
}

// +X is the wearer's right, +Z faces into the table.
pub fn belt(id: usize) T {
    const forward = @import("journey.zig").inward(id);
    const seat = T{ .p = r.seats[id], .x = d.cross(forward, d.Y), .z = forward };
    return seat.move(0.78, 1.90, 0.55);
}

fn loop(g: *const r.Game, i: usize, waist: T) T {
    return if (i < g.players) waist else waist.move(0.35, 0, 0.3);
}

pub fn hook(g: *const r.Game, i: usize) T {
    return loop(g, i, belt(owner(g, i)));
}

fn attach(frame: T, width: f32, at: V) T {
    var held = frame;
    held.p += at - relic.anchor(frame, width);
    return held;
}

fn hanging(at: T, width: f32) T {
    const side: f32 = if (width < 1.6) -1 else 1;
    const x = at.x * s(side);
    const t = T{ .x = x, .z = d.cross(x, d.Y) };
    return attach(t.roll(side * 0.76), width, at.p);
}

// During the spectral entrance these models fade with their owner.
pub fn wear(g: *const r.Game, id: usize, base: T, standing: f32) void {
    // Keep the belt behind the hip while passing the table edge.
    const hip = base.yaw(-2.03 * standing);
    const waist = T{ .p = hip.at(v(-0.78, 1.90 + 0.459 * standing, 0.55)), .x = -hip.x, .z = hip.z };
    for (r.shardWidths, 0..) |width, i| {
        if (owner(g, i) == id) relic.draw(hanging(loop(g, i, waist), width), i, false);
    }
}

pub const Hand = struct { wrist: T, reach: f32, grip: f32 };
const tossRelease: f32 = -0.42;
const grasp = v(0, -0.117, 0.29);
const coinFlight: f32 = 1.06;

// Time is relative to placement. Lift clear of the apron first, then
// sweep towards the actual destination. The glove and jewel share one path.
fn carry(g: *const r.Game, i: usize, time: f32) T {
    const start = hook(g, i);
    const rise = ease((time + 1.69) / 0.615);
    const push = ease((time + 1.205) / 0.91);
    const seat = r.seats[owner(g, i)] * v(1, 0, 1);
    const direction = d.norm((g.bodies[r.shardStart + i].pos() - seat) * v(1, 0, 1));
    const forward = d.norm(d.mix(start.z, direction, 0.64));
    var lift = start.p + start.x * s(0.081 * @sin(d.pi * rise)) + d.Y * s(1.534 * rise);
    // The long ornament clears the sallet on its way past the far seat.
    if (i == 1) lift += start.dir(v(0.48, 0, 0.27)) * s(ease((rise - 0.32) / 0.68));
    // The third route passes over a tankard in both seating arrangements.
    const liftHeight: f32 = if (i == 2) 1.80 else 1.036;
    const extension = seat + start.x * s(0.41) + forward * s(2.55) + d.Y * s(liftHeight);
    const arc = 0.145 + 0.063 * fl(i);
    var contact = d.mix(lift, extension, push) + d.Y * s(arc * @sin(d.pi * push));
    const lower = ease((time + 0.341) / 0.341);
    if (i < g.players) {
        // Reach across first and then lower the piece into the oak.
        const end = d.rigid(g.bodies[r.shardStart + i].pose);
        const place = relic.anchor(end, r.shardWidths[i]);
        const across = ease((time + 0.583) / 0.513);
        contact += (place - contact) * v(across, lower, across);
    }
    const fingers = d.norm(d.mix(start.z, forward, push));
    var wrist = (T{ .x = d.cross(fingers, d.Y), .z = fingers }).pitch(0.61 * (1 - rise) - 0.137 * @sin(push * d.pi) + 0.53 * lower);
    wrist.p = contact - wrist.dir(grasp);
    return wrist;
}

// In a two-seat game the host has just thrown the extra ornament, so
// the other seat starts the silver tosses. Each wrist gets a full cycle.
fn thrower(g: *const r.Game, i: usize) usize {
    return (owner(g, r.shardWidths.len - 1) + 1 + i) % g.players;
}

fn flick(g: *const r.Game, i: usize, time: f32) T {
    const seat = belt(thrower(g, i));
    const lift = ease((time + 0.11) / 0.159);
    return seat.move(-0.36, 1.01 + 0.325 * lift, 0.75 + 0.27 * lift).pitch(0.06 - 0.61 * lift);
}

pub fn hand(g: *const r.Game, id: usize) ?Hand {
    for (r.shardWidths, 0..) |_, i| {
        if (owner(g, i) != id) continue;
        const time = g.time - r.propTime(i);
        const release: f32 = if (i == g.players) tossRelease else 0;
        if (time < -2.23 or time >= release + 0.31) continue;
        return .{
            .wrist = carry(g, i, time),
            .reach = ease((time + 2.23) / 0.49) * (1 - ease((time - release - 0.035) / 0.275)),
            .grip = ease((time + 1.81) / 0.12) * (1 - ease((time - release) / 0.126)),
        };
    }
    for (r.coinValues, 0..) |_, i| {
        if (thrower(g, i) != id) continue;
        const time = g.time - land(r.coinStart + i) + coinFlight;
        if (time < -0.198 or time >= 0.211) continue;
        return .{
            .wrist = flick(g, i, time),
            .reach = ease((time + 0.198) / 0.09) * (1 - ease((time - 0.044) / 0.167)),
            .grip = ease((time + 0.198) / 0.09) * (1 - ease(time / 0.076)),
        };
    }
    return null;
}

fn placing(g: *const r.Game, i: usize, end: T, time: f32) T {
    const width = r.shardWidths[i];
    const start = hanging(hook(g, i), width);
    if (time <= -1.69) return start;
    // Only the extra piece in a two-seat game lies beyond arm's reach.
    const carried = if (i < g.players) time else @min(time, tossRelease);
    var at = carry(g, i, carried).at(grasp);
    if (time > carried) {
        const u = (time - carried) / -tossRelease;
        at = d.mix(at, relic.anchor(end, width), u) + d.Y * s(2.36 * u * (1 - u));
    }

    // Rotate about the inset jewel, taking the short arc to the final yaw.
    const side: f32 = if (width < 1.6) -1 else 1;
    const yaw = std.math.atan2(d.dot(start.z, end.x), d.dot(start.z, end.z));
    const straighten = ease((time + 1.69) / 1.69);
    const axis = end.yaw(yaw * (1 - straighten)).roll(side * 0.76 * (1 - straighten));
    return attach(axis, width, at);
}

fn toss(g: *const r.Game, i: usize, end: T, time: f32) ?T {
    const elapsed = time + coinFlight;
    if (elapsed <= -0.106) return null;
    const from = flick(g, i, @min(elapsed, 0)).at(grasp);
    const u = @max(elapsed, 0) / coinFlight;
    const arc = 1.62 + 0.09 * fl(i);
    var t = end.yaw((u - 1) * d.pi).pitch((u - 1) * d.tau);
    t.p = d.mix(from, end.p, u) + d.Y * s(arc * 4 * u * (1 - u));
    return t.scale(ease(1 + elapsed / 0.106));
}

fn build(index: usize, end: T, time: f32) ?T {
    if (time <= -0.56) return null;
    const u = 1 + time / 0.56;
    const sign: f32 = if (index % 2 == 0) 1 else -1;
    const remaining = 1 - ease(u);
    var t = end.yaw(sign * 0.517 * remaining);
    t.p += v(0.29 * sign, 1.16, 0) * s(remaining);
    return t.scale(ease(u / 0.46));
}

pub fn pose(g: *const r.Game, index: usize, time: f32) ?T {
    const body = g.bodies[index];
    const end = d.rigid(body.pose);
    const t = time - land(index);
    if (t >= 0) return end;
    return switch (body.kind) {
        .shard => placing(g, index - r.shardStart, end, t),
        .coin => toss(g, index - r.coinStart, end, t),
        .crest => blk: {
            if (t <= -0.485) return null;
            const p = ease(-t / 0.485);
            var crest = end.yaw(-p * 2.72);
            crest.p += d.Y * s(0.68 * p);
            break :blk crest.scale(1 - p);
        },
        .log => build(index, end, t),
        .cup => end,
    };
}
