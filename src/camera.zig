// Angles are measured clockwise from the far end of the table. Keeping the
// point of interest and the eye radius separate lets us turn *around* a crest.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const V = d.V;
const v = d.v;
const s = d.s;
const mix = d.mix;
const ease = d.ease;

fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
fn turn(from: f32, to: f32) f32 {
    return @mod(to - from + d.pi, d.tau) - d.pi;
}
fn facing(yaw: f32) V {
    return v(@sin(yaw), 0, -@cos(yaw));
}

// The pivot stays in table space, even during network play.
const Rig = struct {
    pivot: V,
    yaw: f32 = 0,
    back: f32,
    rise: f32,
    ahead: f32,
    zoom: f32,

    fn eye(self: Rig) V {
        return self.pivot + d.Y * s(self.rise) - facing(self.yaw) * s(self.back);
    }
    fn target(self: Rig) V {
        return self.pivot + facing(self.yaw) * s(self.ahead);
    }
    // Translate the lens in its image plane. The point of contact keeps
    // exactly the same screen coordinates while the eye turns and descends.
    fn pin(self: *Rig, hit: V, pixel: d.Point) void {
        const offset = hit - self.eye();
        const forward = d.norm(self.target() - self.eye());
        const right = v(@cos(self.yaw), 0, @sin(self.yaw));
        const up = d.cross(right, forward);
        const ray = forward + (right * s(pixel.x - 640) + up * s(360 - pixel.y)) / s(360 * self.zoom);
        self.pivot += offset - ray * s(d.dot(offset, forward));
    }
    fn blend(a: Rig, b: Rig, t: f32) Rig {
        return .{
            .pivot = mix(a.pivot, b.pivot, t),
            .yaw = a.yaw + turn(a.yaw, b.yaw) * t,
            .back = lerp(a.back, b.back, t),
            .rise = lerp(a.rise, b.rise, t),
            .ahead = lerp(a.ahead, b.ahead, t),
            .zoom = lerp(a.zoom, b.zoom, t),
        };
    }

    // Interpolate the optical axis by pitch, not a chord from a low eye to a
    // tall one. The first frames of a map transition should barely move.
    fn climb(self: Rig, t: f32) Rig {
        if (t == 0) return self;
        var top = map;
        top.yaw = mapBearing;
        // Keep the far rim below the view button without shrinking the map.
        top.pivot = facing(mapBearing) * s(0.325);
        if (t == 1) return top;
        const reach = self.back + self.ahead;
        const pitch = lerp(std.math.atan2(self.rise, reach), d.pi * 0.5, t);
        const range = lerp(@sqrt(self.rise * self.rise + reach * reach), map.rise, t);
        return .{ .pivot = mix(self.target(), top.pivot, t), .back = range * @cos(pitch), .rise = range * @sin(pitch), .yaw = lerp(self.yaw, mapBearing, t), .ahead = 0, .zoom = lerp(self.zoom, map.zoom, t) };
    }
};
const map = Rig{ .pivot = d.zero, .back = 0, .rise = 17.7, .ahead = 0, .zoom = 2.94 };
var rig = map;
var prior = r.State.welcome;
var previousTurn = map;
var topBlend: f32 = 0;
var mapBearing: f32 = 0;
const swapTime: f32 = 1.58;
var exchange: f32 = 0;

// A cancelled gesture may be followed by another before the eye has risen.
// Begin each move at the visible pose, including the previous lens offset.
var lean = struct {
    active: bool = false,
    pinned: bool = false,
    start: Rig = map,
    elapsed: f32 = 0,
    duration: f32 = 0,
    spin: f32 = 0,
}{};

// The first-person view advances once per tick. Drawing the hands only reads
// this pose, including the contact held through the first frames of a shot.
pub var gesture = struct {
    reach: f32 = 0,
    contact: V = d.zero,
    tension: f32 = 0,
}{};

fn seat(g: *const r.Game, player: usize) Rig {
    const p = g.bodies[player].pos();
    // Turn towards the new lie from the chair. Lean at most one unit
    // towards it, then let deliberate orbiting bring the eye in closer.
    const heading = if (player == 1) d.pi - 0.28 else 0.16;
    const moved = (p - r.spawn(g.table, player)) * v(1, 0, 1);
    const distance = @sqrt(d.dot(moved, moved));
    const seated = 1 - ease(@abs(turn(0, g.controls.yaw)) / 1.15);
    const sight = facing(heading) * s(3.53) + moved * s(seated * distance / (1 + distance));
    const back = @sqrt(d.dot(sight, sight));
    const yaw = g.controls.yaw + std.math.atan2(sight[0], -sight[2]);
    const right = v(@cos(yaw), 0, @sin(yaw));
    const over: f32 = if (player == 0) 0.53 else -0.45;
    return .{
        .pivot = v(p[0], 0.20, p[2]) + right * s(over),
        .yaw = yaw,
        .back = back,
        .rise = 2.21 + g.controls.pitch,
        .ahead = 3.34 - 0.47 * @max(0, g.controls.pitch),
        .zoom = 1.53 + (back - 3.53) * 0.22,
    };
}

const Shot = struct {
    eye: V,
    look: V,
    zoom: f32,
    fn blend(a: Shot, b: Shot, t: f32) Shot {
        return .{ .eye = mix(a.eye, b.eye, t), .look = mix(a.look, b.look, t), .zoom = lerp(a.zoom, b.zoom, t) };
    }
};
// Stand clear of the bar's short return so its stools, the keeper and both
// tables share the frame. The step towards the counter starts at this pose.
fn entrance(clock: f32) Shot {
    return .{
        .eye = v(4.26 + 0.07 * @sin(clock * 0.43), 3.62 + 0.022 * @sin(clock * 0.87), 15.30),
        .look = v(2.71, 0.15, 1.43),
        .zoom = 1.51,
    };
}
const counter = Shot{ .eye = v(6.59, 2.20, 9.28) + r.counterShift, .look = v(7.21, 1.02, 5.94) + r.counterShift, .zoom = 1.88 };
const aisle = Shot{ .eye = v(3.75, 4.25, 12.5), .look = v(-6.875, 0, -0.375), .zoom = 1.68 };

fn arrival(g: *const r.Game) Shot {
    const origin = r.origin(g);
    const p = g.time;
    const guest = g.localPlayer() == 1;
    const side: f32 = if (guest) -1 else 1;
    const place = if (guest) r.spawn(g.table, 1)[0] else -0.04;
    const seatStart = Shot{ .eye = origin + v(place, 2.52, side * (r.halfL + 3.12)), .look = origin + v(-2.7 * side, 0.46, -2.5 * side), .zoom = 1.58 };
    // Watch the hand put the tankard down, then look up towards the arrivals.
    const seatedLook = origin + v(place + side * 0.62, 0.31, side * (r.halfL - 1.75));
    switch (g.phase) {
        .welcome => return entrance(g.clock),
        .buy => {
            if (p < 0.55) return entrance(g.clock - p).blend(counter, ease(p / 0.55));
            const t = ease((p - 2.5) / 0.75);
            var a = counter.blend(aisle, t);
            a.eye[2] += 0.46 * @sin(t * d.pi);
            return a;
        },
        .choose => return aisle,
        .walk => {
            // Cross the open aisle first, then pass above the chair back.
            const step = ease(p / 2.82);
            const sit = ease((p - 2.31) / 1.09);
            var a = aisle.blend(seatStart, ease(p / 3.4));
            if (guest) {
                // Both routes share the aisle between the two tables, away
                // from the counter. The guest then turns to face the host.
                const end: f32 = -r.halfW - 1.07;
                a.eye[0] = lerp(aisle.eye[0], end, ease(p / 1.43)) + (seatStart.eye[0] - end) * ease((p - 2.06) / 1.34);
                a.eye[2] = lerp(aisle.eye[2], seatStart.eye[2], ease((p - 0.49) / 2.13));
                // Look across the table before passing the side chair. A
                // late turn would dip the carried mug into its backrest.
                a.look = mix(aisle.look, seatStart.look, ease(p / 1.96));
            } else {
                a.eye[0] = lerp(aisle.eye[0], seatStart.eye[0], step);
                a.eye[2] = lerp(aisle.eye[2], seatStart.eye[2] + 1.81, step) - 1.81 * ease((p - 1.63) / 1.77);
            }
            a.eye[1] = 4.25 - 0.89 * ease(p / 1.15) - 0.84 * sit + 0.042 * @sin(p * 11.8) * @sin(step * d.pi);
            a.look = mix(a.look, seatedLook, ease((p - 2.03) / 1.11));
            return a;
        },
        .wait => {
            var a = seatStart;
            a.look = mix(seatedLook, seatStart.look, ease((p - 0.36) / 1.14));
            return a;
        },
        .arrive => {
            const follow = ease((p - 0.69) / 2.95);
            const settle = ease((p - 3.96) / 1.59);
            const seated = seat(g, g.localPlayer());
            var a = seatStart;
            a.eye += v(0.35 * follow * side, -0.18 * ease(p / 1.5), -0.54 * follow * side);
            a.look = mix(seatStart.look, origin + v(3.68, 0.65, -0.84 * side), follow);
            return a.blend(.{ .eye = origin + seated.eye(), .look = origin + seated.target(), .zoom = seated.zoom }, settle);
        },
        else => unreachable,
    }
}

fn aimFromSeat(g: *const r.Game, seated: Rig, dt: f32) Rig {
    const c = g.controls;
    // Touching without pulling holds the current view. This also lets a
    // second press stop the return trip without moving under the finger.
    if (g.drag and !c.cancelled and g.power == 0) return rig;
    const active = !c.cancelled and (g.drag or c.precision);
    if (lean.active != active) {
        lean = .{
            .active = active,
            .pinned = topBlend == 0,
            .start = rig,
            .duration = 0.48 + @abs(seated.back - 3.53) * 0.034,
        };
        if (!active) lean.duration = @max(lean.duration, @abs(turn(rig.yaw, seated.yaw)) * 0.39);
    }
    if (!active and lean.elapsed == lean.duration) return rig.blend(seated, 1 - @exp(-dt * 8));
    lean.elapsed = @min(lean.duration, lean.elapsed + dt);
    const t = ease(lean.elapsed / lean.duration);
    if (!active) return if (t == 1) seated else lean.start.blend(seated, t);

    const p = g.bodies[g.player].pos();
    // A near-edge grab needs a little room below the finger for the rim
    // when the camera orbits to the other side of the crest.
    const room = ease((g.start.y - 474) / 92);
    const low = Rig{ .pivot = v(p[0], 0.17, p[2]), .rise = 0.67, .back = 1.98 + 0.48 * room, .ahead = 2.96, .zoom = 2.28 - 0.18 * room };
    var a = lean.start.blend(low, t);
    const yaw = std.math.atan2(g.aim[0], -g.aim[2]);
    const rate = @min(3.42, 10 / a.back);
    const speed = std.math.clamp(turn(rig.yaw, yaw) * 8, -rate, rate);
    lean.spin = lerp(lean.spin, speed, 1 - @exp(-dt * 22));
    a.yaw = rig.yaw + lean.spin * dt * ease(lean.elapsed / 0.17);
    if (lean.pinned) a.pin(p + c.contact, g.start);
    return a;
}

fn aimed(g: *const r.Game, dt: f32) Rig {
    const p = g.bodies[g.player].pos();
    const live = g.player == g.localPlayer();
    var a: Rig = undefined;
    if (live) {
        a = seat(g, g.player);
        if (exchange == 0) return aimFromSeat(g, a, dt);
    } else {
        // Spectating keeps left and right consistent. Approach a three-quarter
        // view of the active piece, leading its shot as the power builds.
        const looking = ease(g.power * 1.7);
        const bearing: f32 = if (g.player == 2) 0.90 else 0.38;
        const side: f32 = if (g.localPlayer() == 1) d.pi - bearing else bearing;
        a = .{ .pivot = v(p[0], 0.16, p[2]) + g.aim * s(0.74 * looking), .yaw = side, .back = 3.90 - 0.88 * looking, .rise = 3.32 - 0.98 * looking, .ahead = 1.46, .zoom = 1.61 + 0.08 * looking };
    }
    if (exchange > 0) {
        exchange = @max(0, exchange - dt);
        const t = ease(1 - exchange / swapTime);
        const arc = @sin(t * d.pi);
        var b = previousTurn.blend(a, t);
        b.rise += 4.58 * arc;
        b.back += 1.54 * arc;
        b.zoom -= 0.31 * arc;
        return b;
    }
    return rig.blend(a, 1 - @exp(-dt * 8));
}

fn tracking(g: *const r.Game, dt: f32) Rig {
    const pawn = g.bodies[g.player];
    const p = pawn.pos();
    const travel = v(g.velocity[0], 0, g.velocity[2]);
    const fast = if (pawn.alive) d.clamp(@sqrt(d.dot(travel, travel)) / 8.6) else 0;
    const focus = v(g.focus[0], 0.18, g.focus[2]);
    var target = mix(v(p[0], 0.18, p[2]), focus, g.hit * 0.32);
    if (pawn.alive) {
        // Ease in the lead after the lens has started to rise. At low
        // frame rates an early push would crop the near edge of the crest.
        target += travel * s(0.115 * ease(g.time / 0.24));
    } else {
        // A fallen crest is retired immediately. Remain over the table while
        // the secondary impacts complete, rather than diving below the rim.
        target = mix(target, d.zero, 0.24);
    }
    // Keep the release bearing through rebounds. The boom widens on fast
    // shots, retracts as the puck settles and leads by about a tenth of a second.
    const a = Rig{ .pivot = target, .yaw = rig.yaw, .rise = 1.55 + 2.98 * fast + 0.42 * g.hit, .back = 2.47 + 1.80 * fast, .ahead = 0.58, .zoom = 1.93 - 0.54 * fast };
    var b = rig.blend(a, 1 - @exp(-dt * 6.0 * ease(g.time / 0.20)));
    b.pivot = mix(rig.pivot, a.pivot, 1 - @exp(-dt * 13.5));
    return b;
}

// Intersect the finite eye-to-crest segment with a local model envelope.
fn crosses(eye: V, ray: V, body: d.T, extent: V) bool {
    var enter: f32 = 0;
    var leave: f32 = 1;
    for ([_]V{ body.x, body.y, body.z }, @as([3]f32, extent)) |axis, half| {
        const x = d.dot(eye - body.p, axis);
        const along = d.dot(ray, axis);
        const radius = half + 0.06;
        if (@abs(along) < 0.0001) {
            if (@abs(x) > radius) return false;
        } else {
            const t0 = (-radius - x) / along;
            const t1 = (radius - x) / along;
            enter = @max(enter, @min(t0, t1));
            leave = @min(leave, @max(t0, t1));
            if (enter > leave) return false;
        }
    }
    return true;
}

pub fn obstructs(g: *const r.Game, index: usize) bool {
    if ((g.phase != .aim and g.phase != .rolling) or index == g.player) return false;
    const b = g.bodies[index];
    const body = d.rigid(b.pose);
    const eye = d.eye - r.origin(g);
    const ray = g.bodies[g.player].pos() - eye;
    // Match the projecting handle and crossguard separately. A single wide
    // box would make the whole piece fade when aiming past the base.
    return switch (b.kind) {
        .crest, .coin => crosses(eye, ray, body, b.dim * v(1, 0.5, 1)),
        .log => crosses(eye, ray, body, b.dim * s(0.5)),
        .cup => crosses(eye, ray, body, b.dim * v(1, 0.5, 1)) or
            crosses(eye, ray, body.move(0.49, 0, 0), v(0.11, 0.27, 0.05)),
        .shard => crosses(eye, ray, body, v(b.dim[0] * 0.5, 0.99, b.dim[2] * 0.5)) or
            crosses(eye, ray, body.move(0, 0.49, 0), v(0.44, 0.33, 0.50)),
    };
}

pub fn update(g: *const r.Game, f: *d.Frame, dt: f32) void {
    const was = prior;
    prior = g.phase;
    switch (g.phase) {
        .welcome, .buy, .choose, .walk, .wait, .arrive => {
            const a = arrival(g);
            const weight: f32 = switch (g.phase) {
                .walk => 1 - ease(g.time / 2.6),
                .wait, .arrive => 0,
                else => 1,
            };
            d.camera(f, a.eye, a.look, a.zoom, g.clock, weight, if (g.phase == .welcome) 1 else 0, r.shift[g.table]);
            rig = if (g.phase == .arrive) seat(g, g.localPlayer()) else map;
            exchange = 0;
            topBlend = 0;
            gesture = .{};
            return;
        },
        .aim => {
            if (was != .aim) {
                lean = .{};
                gesture = .{};
            }
            const touching = g.player == g.localPlayer() and !g.controls.cancelled and (g.drag or g.controls.precision);
            if (touching) {
                const hit = r.origin(g) + g.bodies[g.player].pos() + g.controls.contact;
                gesture.contact = if (gesture.reach == 0) hit else mix(gesture.contact, hit, 1 - @exp(-dt * 27));
                gesture.tension = g.power;
            }
            gesture.reach = d.clamp(gesture.reach + (if (touching) dt else -dt) / 0.24);
            if (was == .rolling or (was == .arrive and g.player != g.localPlayer())) {
                previousTurn = rig;
                exchange = swapTime;
            }
            rig = aimed(g, dt);
        },
        .rolling => {
            // Fire submits an impulse, but Jolt has not advanced on this
            // frame. Hold the very last aiming pose through that instant.
            if (was == .rolling) rig = tracking(g, dt);
        },
        .settle, .finish => {},
    }
    const overview = g.controls.top or g.phase == .settle or g.phase == .finish;
    if (topBlend == 0 or topBlend == 1) {
        const seatHeading: f32 = if (g.localPlayer() == 1) d.pi else 0;
        mapBearing = seatHeading + @round((rig.yaw - seatHeading) / d.tau) * d.tau;
    }
    topBlend = d.clamp(topBlend + (if (overview) dt else -dt) / 0.79);
    const shot = rig.climb(ease(topBlend));
    d.cameraRoll(f, r.origin(g) + shot.eye(), r.origin(g) + shot.target(), shot.zoom, g.clock, 0, 0, r.shift[g.table], v(@cos(shot.yaw), 0, @sin(shot.yaw)));
}
