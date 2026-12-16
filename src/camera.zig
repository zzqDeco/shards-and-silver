// Angles are measured clockwise from the far end of the table. Keeping the
// point of interest and the eye radius separate lets us turn *around* a crest.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const journey = @import("journey.zig");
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
    fn climb(self: Rig, t: f32, side: bool) Rig {
        if (t == 0) return self;
        var top = map;
        top.yaw = mapBearing;
        // Keep the far rim below the view button without shrinking the map.
        if (side) top.zoom = 1.89;
        top.pivot = facing(mapBearing) * s(if (side) 0.39 else 0.325);
        if (t == 1) return top;
        const reach = self.back + self.ahead;
        const pitch = lerp(std.math.atan2(self.rise, reach), d.pi * 0.5, t);
        const range = lerp(@sqrt(self.rise * self.rise + reach * reach), map.rise, t);
        return .{ .pivot = mix(self.target(), top.pivot, t), .back = range * @cos(pitch), .rise = range * @sin(pitch), .yaw = lerp(self.yaw, mapBearing, t), .ahead = 0, .zoom = lerp(self.zoom, top.zoom, t) };
    }
};
const map = Rig{ .pivot = d.zero, .back = 0, .rise = 17.7, .ahead = 0, .zoom = 2.94 };
var rig = map;
var prior = r.State.opening;
var previousView: journey.View = undefined;
var setupStart: journey.View = undefined;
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
    const heading: f32 = switch (player) {
        0 => 0.16,
        1 => d.pi - 0.28,
        2 => -d.pi * 0.5 - r.spawn(g.table, 2)[2] * 0.19,
        else => unreachable,
    };
    const moved = (p - r.spawn(g.table, player)) * v(1, 0, 1);
    const distance = @sqrt(d.dot(moved, moved));
    const seated = 1 - ease(@abs(turn(0, g.controls.yaw)) / 1.15);
    const sight = facing(heading) * s(3.53) + moved * s(seated * distance / (1 + distance));
    const back = @sqrt(d.dot(sight, sight));
    const yaw = g.controls.yaw + std.math.atan2(sight[0], -sight[2]);
    const right = v(@cos(yaw), 0, @sin(yaw));
    const over: f32 = switch (player) {
        0 => 0.53,
        1 => -0.45,
        2 => r.spawn(g.table, 2)[2] * 0.39,
        else => unreachable,
    };
    return .{
        .pivot = v(p[0], 0.20, p[2]) + right * s(over),
        .yaw = yaw,
        .back = back,
        .rise = 2.21 + g.controls.pitch,
        .ahead = 3.34 - 0.47 * @max(0, g.controls.pitch),
        .zoom = 1.53 + (back - 3.53) * 0.22,
    };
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
        const side: f32 = switch (g.localPlayer()) {
            0 => bearing,
            1 => d.pi - bearing,
            2 => -d.pi * 0.5 + (if (g.player == 0) -bearing else bearing),
            else => unreachable,
        };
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
    const eye = d.eye;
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
        .opening, .welcome, .buy, .choose, .walk, .wait, .arrive, .setting => {
            if (g.phase == .setting) {
                // Rematches begin above the table. Follow the first presenter
                // from the actual score view instead of cutting to the chair.
                if (was != .setting) setupStart = if (was == .finish) previousView else journey.guests(g, r.arriveSeconds);
                rig = seat(g, g.localPlayer());
                const seated = journey.View.toward(rig.eye(), rig.target(), rig.zoom);
                previousView = journey.setting(g, setupStart).blend(seated, ease(1 - (r.setSeconds - g.time) / 1.15));
            } else previousView = journey.enter(g);
            previousView.show(g, f);
            exchange = 0;
            topBlend = 0;
            gesture = .{};
            return;
        },
        .returning => {
            // The first frame is the exact previous view, including a partial
            // climb to overhead or a walk interrupted before reaching a seat.
            journey.leave(g, previousView).show(g, f);
            return;
        },
        .aim => {
            if (was != .aim) {
                lean = .{};
                gesture = .{};
            }
            const touching = g.player == g.localPlayer() and !g.controls.cancelled and (g.drag or g.controls.precision);
            if (touching) {
                const hit = g.bodies[g.player].pos() + g.controls.contact;
                gesture.contact = if (gesture.reach == 0) hit else mix(gesture.contact, hit, 1 - @exp(-dt * 27));
                gesture.tension = g.power;
            }
            gesture.reach = d.clamp(gesture.reach + (if (touching) dt else -dt) / 0.24);
            if (was == .rolling or (was == .setting and g.player != g.localPlayer())) {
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
        const seatHeading = r.stageYaw(g);
        mapBearing = seatHeading + @round((rig.yaw - seatHeading) / d.tau) * d.tau;
    }
    topBlend = d.clamp(topBlend + (if (overview) dt else -dt) / 0.79);
    const shot = rig.climb(ease(topBlend), g.localPlayer() == 2);
    previousView = .{ .eye = shot.eye(), .yaw = shot.yaw, .pitch = std.math.atan2(shot.rise, shot.back + shot.ahead), .zoom = shot.zoom };
    previousView.show(g, f);
}
