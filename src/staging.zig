const shapes = @import("shapes.zig");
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

// One shared beat for the whole party. In a pair the unclaimed ornament
// rises with the architecture, with no extra hand or spectator.
pub fn land(g: *const r.Game, index: usize) f32 {
    const b = g.bodies[index];
    return switch (b.kind) {
        .crest => 3.86 + fl(b.local) * 0.105,
        .coin => 3.42 + fl(b.local) * 0.21,
        .cup => 0,
        .shard => if (b.local < g.players) r.propTime else 2.83,
        .log => r.propTime + 0.11 + 0.63 * (b.pose.y + b.dim[1] * 0.5),
    };
}

// +X is the wearer's right, +Z faces into the table.
pub fn belt(id: usize) T {
    const forward = @import("journey.zig").inward(id);
    const seat = T{ .p = r.seats[id], .x = d.cross(forward, d.Y), .z = forward };
    return seat.move(0.78, 1.90, 0.55);
}

fn attach(frame: T, width: f32, at: V) T {
    var held = frame;
    held.p += at - relic.anchor(frame, width);
    return held;
}

fn hanging(at: T, width: f32) T {
    const side: f32 = if (shapes.small(width)) -1 else 1;
    const x = at.x * s(side);
    const t = T{ .x = x, .z = d.cross(x, d.Y) };
    return attach(t.roll(side * 0.76), width, at.p);
}

// During the spectral entrance these models fade with their owner.
pub fn wear(id: usize, base: T, standing: f32) void {
    // Keep the belt behind the hip while passing the table edge.
    const hip = base.yaw(-2.03 * standing);
    const waist = T{ .p = hip.at(v(-0.78, 1.90 + 0.459 * standing, 0.55)), .x = -hip.x, .z = hip.z };
    const width = r.shardWidths[id];
    relic.draw(hanging(waist, width), id, false);
}

pub const Hand = struct { wrist: T, reach: f32, grip: f32 };
const grasp = v(0, -0.117, 0.29);
const coinFlight: f32 = 0.65;

// Time is relative to placement. Lift clear of the apron first, then
// sweep towards the actual destination. The glove and jewel share one path.
fn carry(g: *const r.Game, i: usize, time: f32) T {
    const start = belt(i);
    const rise = ease((time + 1.69) / 0.615);
    const push = ease((time + 1.205) / 0.91);
    const seat = r.seats[i] * v(1, 0, 1);
    const direction = d.norm((g.bodies[r.propIndex(i)].pos() - seat) * v(1, 0, 1));
    const forward = d.norm(d.mix(start.z, direction, 0.64));
    var lift = start.p + start.x * s(0.081 * @sin(d.pi * rise)) + d.Y * s(1.534 * rise);
    // The long ornament clears the sallet on its way past the far seat.
    if (i == 1) lift += start.dir(v(0.48, 0, 0.27)) * s(ease((rise - 0.32) / 0.68));
    // The third route passes over a tankard in both seating arrangements.
    const liftHeight: f32 = if (i == 2) 1.80 else 1.036;
    const extension = seat + start.x * s(0.41) + forward * s(2.55) + d.Y * s(liftHeight);
    const arc = 0.145 + 0.063 * fl(i);
    var contact = d.mix(lift, extension, push) + d.Y * s(arc * @sin(d.pi * push));
    // A small anticipation, followed by a quick landing. The hand and
    // its prop use the same contact point throughout the arc.
    const windup = ease((time + 0.63) / 0.38);
    const fall = d.clamp(1 + time / 0.252);
    const lower = fall * fall;
    contact += d.Y * s((0.13 + 0.043 * fl(i)) * windup);
    const end = d.rigid(g.bodies[r.propIndex(i)].pose);
    const place = relic.anchor(end, r.shardWidths[i]);
    const across = ease((time + 0.583) / 0.513);
    contact += (place - contact) * v(across, lower, across);
    // The prop has stopped but the wrist continues through the release.
    const release = ease(time / 0.276);
    contact += (d.Y * s(0.122) - forward * s(0.175)) * s(release);
    const fingers = d.norm(d.mix(start.z, forward, push));
    var wrist = (T{ .x = d.cross(fingers, d.Y), .z = fingers }).pitch(0.61 * (1 - rise) - 0.137 * @sin(push * d.pi) + 0.53 * lower);
    wrist = wrist.roll((fl(i) - 0.7) * (0.18 * @sin(d.pi * push) + 0.11 * release));
    wrist.p = contact - wrist.dir(grasp);
    return wrist;
}

fn flick(g: *const r.Game, i: usize, time: f32) T {
    const seat = belt(i % g.players);
    const lift = ease((time + 0.11) / 0.159);
    return seat.move(-0.36, 1.01 + 0.325 * lift, 0.75 + 0.27 * lift).pitch(0.06 - 0.61 * lift);
}

pub fn hand(g: *const r.Game, id: usize) ?Hand {
    const age = g.time - r.propTime;
    if (age < 0.31) return .{
        .wrist = carry(g, id, age),
        .reach = ease((age + 2.23) / 0.49) * (1 - ease((age - 0.035) / 0.275)),
        .grip = ease((age + 1.81) / 0.12) * (1 - ease(age / 0.126)),
    };
    for (r.coinValues, 0..) |_, i| {
        if (i % g.players != id) continue;
        const time = g.time - land(g, r.coinIndex(i)) + coinFlight;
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
    const start = hanging(belt(i), width);
    if (time <= -1.69) return start;
    const at = carry(g, i, time).at(grasp);
    // Rotate about the inset jewel, taking the short arc to the final yaw.
    const side: f32 = if (shapes.small(width)) -1 else 1;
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
    const arc = 0.71 + 0.07 * fl(i);
    var t = end.yaw((u - 1) * d.pi).pitch((u - 1) * d.tau);
    t.p = d.mix(from, end.p, u) + d.Y * s(arc * 4 * u * (1 - u));
    return t.scale(ease(1 + elapsed / 0.106));
}

// Reveal the silhouette from the table up. Lower faces stay on their
// supports, even where the host has settled an uneven stack.
fn emerge(end: T, amount: f32, base: f32) T {
    var frame = end;
    frame.y *= s(amount);
    frame.p[1] = base + (end.p[1] - base) * amount;
    return frame;
}

pub fn pose(g: *const r.Game, index: usize, time: f32) ?T {
    const body = g.bodies[index];
    const end = d.rigid(body.pose);
    const t = time - land(g, index);
    if (t >= 0) return end;
    return switch (body.kind) {
        .shard => if (body.local < g.players)
            placing(g, body.local, end, t)
        else if (t > -0.49) emerge(end, ease(1 + t / 0.49), 0) else null,
        .coin => toss(g, body.local, end, t),
        .crest => blk: {
            if (t <= -0.42) return null;
            const u = ease(1 + t / 0.42);
            var crest = end.yaw((u - 1) * 1.21).scale(u);
            crest.p[1] *= u;
            break :blk crest;
        },
        .log => blk: {
            const height = body.dim[1];
            const u = 1 + t / (0.63 * height);
            if (u <= 0) return null;
            break :blk emerge(end, ease(u), end.p[1] - height * 0.5);
        },
        .cup => end,
    };
}
