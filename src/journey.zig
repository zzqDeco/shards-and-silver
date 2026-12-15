// Shared world-space marks for the travellers, door and first-person lens.
const std = @import("std");
const d = @import("draw.zig");
const staging = @import("staging.zig");
const r = @import("rules.zig");
const V = d.V;
const v = d.v;
const s = d.s;
const ease = d.ease;

pub fn door(g: *const r.Game) d.T {
    // +X runs from the left hinge to the latch. +Z is the outside face.
    const t = if (g.phase == .opening) g.time else 0;
    const swing = ease((t - 1.22) / 1.16) - ease((t - 3.25) / 1.70);
    return d.tr(8.45, -2.46, 18).yaw(1.52 * swing);
}

pub fn inward(i: usize) V {
    return ([_]V{ -d.Z, d.Z, -d.X })[i];
}

fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
fn span(t: f32, from: f32, to: f32) f32 {
    return ease((t - from) / (to - from));
}
fn pan(a: f32, b: f32, t: f32) f32 {
    return a + (@mod(b - a + d.pi, d.tau) - d.pi) * t;
}

// Pitch down is positive. Keeping yaw separate from pitch also lets us leave
// a vertical overhead view without guessing which way the player is facing.
pub const View = struct {
    eye: V,
    yaw: f32,
    pitch: f32,
    zoom: f32,
    bar: f32 = 0,
    pub fn toward(eye: V, look: V, zoom: f32) View {
        const p = look - eye;
        return .{ .eye = eye, .yaw = std.math.atan2(p[0], -p[2]), .pitch = std.math.atan2(-p[1], @sqrt(p[0] * p[0] + p[2] * p[2])), .zoom = zoom };
    }
    pub fn blend(a: View, b: View, t: f32) View {
        return .{ .eye = d.mix(a.eye, b.eye, t), .yaw = pan(a.yaw, b.yaw, t), .pitch = lerp(a.pitch, b.pitch, t), .zoom = lerp(a.zoom, b.zoom, t), .bar = lerp(a.bar, b.bar, t) };
    }
    pub fn show(self: View, g: *const r.Game, frame: *d.Frame) void {
        const right = v(@cos(self.yaw), 0, @sin(self.yaw));
        const forward = d.cross(d.Y, right) * s(@cos(self.pitch)) - d.Y * s(@sin(self.pitch));
        d.cameraRoll(frame, self.eye, self.eye + forward, self.zoom, g.clock, self.bar, if (g.phase == .welcome) 1 else 0, r.stage(g).p, right);
    }
};

fn atBar(eye: V, look: V, zoom: f32) View {
    var a = View.toward(eye, look, zoom);
    a.bar = 1;
    return a;
}
fn stool(clock: f32) View {
    const breath = v(0.036 * @sin(clock * 0.53), 0.016 * @sin(clock * 0.89), 0);
    return atBar(v(11.09, 2.02, 12.59) + breath, v(8.57, 1.12, 7.54), 1.65);
}

fn opening(g: *const r.Game) View {
    const p = g.time;
    const approach = span(p, 0, 1.36);
    const through = span(p, 1.44, 4.14);
    const sit = span(p, 3.59, r.openSeconds);
    const lean = 0.71 * (span(p, 1.14, 1.94) - span(p, 1.95, 3.10));
    const head = v(10.03 + 0.15 * approach + 0.83 * through, 2.35 - 0.17 * approach + 0.43 * through, 24.2 - 4.03 * approach - 6.91 * through - lean);
    const latch = v(10.56, 0.94, 17.86);
    const inside = v(9.02, 1.07, 7.52);
    const focus = d.mix(d.mix(v(10.10, 0.39, 18), latch, approach), inside, span(p, 1.48, 3.12));
    const bounce = 0.029 * @sin(p * d.tau / 0.46) * (@sin(approach * d.pi) + @sin(through * d.pi));
    const view = atBar(head + d.Y * s(bounce), focus, 1.58 + 0.13 * through);
    return view.blend(stool(g.clock), sit);
}

const takeAway = View{ .eye = v(8.76, 2.62, 11.62), .yaw = -0.34, .pitch = 0.22, .zoom = 1.64, .bar = 1 };
fn counter(g: *const r.Game) View {
    const pay = atBar(v(6.59, 2.20, 9.28) + r.counterShift, v(7.21, 1.02, 5.94) + r.counterShift, 1.88);
    if (g.time < 0.55) return stool(g.clock).blend(pay, ease(g.time / 0.55));
    const handoff = atBar(v(8.80, 2.23, 11.02), v(9.40, 1.22, 7.73), 1.65);
    return pay.blend(handoff, span(g.time, 1.42, 2.11)).blend(takeAway, span(g.time, 2.97, 3.85));
}

// Each client occupies this same south-side chair. Only the board is rotated.
fn board(g: *const r.Game, hall: View) View {
    var a = hall;
    a.eye = r.boardPoint(g, hall.eye);
    a.yaw += r.stageYaw(g);
    return a;
}

fn tray(g: *const r.Game) View {
    const i = g.localPlayer();
    const eye = r.boardPoint(g, v(-1.72, 2.13, 9.91));
    const center = (r.spawn(g.table, i) + r.cupAnchor(g.table, i).p) * s(0.5);
    return View.toward(eye, center + inward(i) * s(1.39), 1.52);
}

// Step back to clear the end of the oak screen with the tankard. Approach
// the right side of the pulled-out chair, then slide left in front of it.
const beside = r.placeTime - 0.77;
fn path(g: *const r.Game, p: f32, back: bool) View {
    const round = span(p, 0.49, 2.26);
    const step = span(p, 1.38, beside);
    const z = 11.62 + 1.98 * span(p, 0, 0.79) - 3.70 * step;
    const walk = span(p, 0, 0.31) * (1 - span(p, beside - 0.30, beside));
    const head = lerp(2.62, 2.94, span(p, 0, 1.02)) + 0.031 * @sin((p - 0.28) * d.tau / 0.46) * walk;
    const outward = -0.34 - 1.24 * span(p, 0, 0.92) + 0.97 * span(p, 0.98, 1.98);
    const home = -0.34 + 1.84 * span(p, 0, 0.81) + 0.74 * span(p, 1.13, 1.87);
    return board(g, .{
        .eye = v(lerp(takeAway.eye[0], 0.02, round), head, z),
        .yaw = if (back) home else outward,
        .pitch = 0.22 - 0.06 * round + 0.22 * step,
        .zoom = lerp(takeAway.zoom, 1.46, round),
        .bar = 1 - span(p, 0.83, 2.03),
    });
}

fn walkIn(g: *const r.Game, t: f32) View {
    const sit = span(t, beside, r.walkSeconds);
    var view = path(g, t, false).blend(tray(g), sit);
    view.eye[1] += 0.18 * @sin(sit * d.pi);
    view.pitch += 0.154 * @sin(sit * d.pi);
    return view;
}

// Look up from the cup to the two arriving silhouettes. Keep the far and
// side chairs inside the same frame while the knights pull them forward.
pub fn guests(g: *const r.Game, time: f32) View {
    const seat = tray(g);
    const i = g.localPlayer();
    var target = d.zero;
    for (0..g.players) |id| {
        if (id == i) continue;
        const right = d.cross(inward(id), d.Y);
        const age = time - d.fl(r.arrivalIndex(g, id)) * 0.32;
        target += r.seats[id] + right * s(2.10 * (1 - span(age, 0.40, 1.22)));
    }
    target /= s(d.fl(g.players - 1));
    target[1] = 0.53;
    const look = View.toward(seat.eye, target, 1.39);
    return seat.blend(look, span(time, 0, 0.76));
}

// The camera follows the owner of each prop, not its index in screen space.
// A local draw looks down at the belt, then follows the hand over the rim.
pub fn setting(g: *const r.Game, initial: View) View {
    const local = g.localPlayer();
    const now = g.time;
    const seat = tray(g);
    var view = initial;
    const forward = inward(local);
    for (r.maps[g.table].shards, 0..) |piece, i| {
        const t = now - r.propTime(i);
        if (t <= -2.23) break;
        const owner = staging.owner(g, i);
        const hook = staging.hook(g, i).p;
        const localDraw = owner == local;
        const grip = if (localDraw) hook else v(hook[0], 0.85, hook[2]);
        // Keep the chair as a fixed reference. Lean towards the other
        // knight and narrow the field of view to read the hand movement.
        const lean = if (localDraw) d.zero else d.norm((grip - seat.eye) * v(1, 0, 1)) * s(1.13);
        const eye = if (localDraw) r.seats[local] * v(1, 0, 1) - forward * s(0.69) + d.Y * s(2.10) else seat.eye + lean;
        const raise = span(t, -1.54, -0.89);
        const lift = v(hook[0], 1.01, hook[2]) + inward(owner) * s(1.67);
        const place = v(piece[0], 0.46, piece[2]);
        const follow = d.mix(d.mix(grip, lift, raise), place, span(t, -0.90, -0.04));
        const release = span(t, -0.50, 0.10);
        const lens = d.mix(eye, seat.eye + lean * s(1 - release) + d.Y * s(0.74), raise);
        const zoom = if (localDraw) lerp(1.44, 1.65, raise) else lerp(2.30, 1.77, release);
        const turn = View.toward(lens, follow, zoom);
        view = view.blend(turn, span(t, -2.23, -1.69));
    }
    const last = r.propTime(2);
    // The first silver is already between the fingers as the last piece
    // lands. Leave enough room below the board center to see it launch.
    const wide = View.toward(seat.eye + d.Y * s(2.18), d.Y * s(0.17) - forward * s(0.65), 1.27);
    return view.blend(wide, span(now, last - 0.37, last + 0.42));
}

pub fn enter(g: *const r.Game) View {
    return switch (g.phase) {
        .opening => opening(g),
        .welcome => stool(g.clock),
        .buy => counter(g),
        .choose => takeAway,
        .walk => walkIn(g, g.time),
        .wait => tray(g),
        .arrive => guests(g, g.time),
        else => unreachable,
    };
}

// Lift a fallen mug beside the right leg of the chair, clear of the seat.
// The wrist and the first-person view share its trajectory.
pub fn droppedCup(i: usize, time: f32) V {
    const f = inward(i);
    const height = 0.485 + 2.695 * span(time, 1.32, 1.69);
    return r.seats[i] + f * s(0.18) + d.cross(f, d.Y) * s(1.87) + d.Y * s(height);
}

fn retrieve(g: *const r.Game) View {
    const i = g.localPlayer();
    const seat = tray(g);
    if (g.bodies[r.cupIndex(i)].alive) return seat;
    const f = inward(i);
    const crouch = span(g.time, 0.69, 1.08) - span(g.time, 1.45, 1.89);
    const eye = seat.eye - f * s(0.43) + d.cross(f, d.Y) * s(0.56) - d.Y * s(1.30 * crouch);
    return View.toward(eye, droppedCup(i, g.time), 1.42);
}

pub fn leave(g: *const r.Game, from: View) View {
    const p = g.time;
    var view: View = undefined;
    if (g.turningBack()) {
        // An interrupted walk still has the tankard in hand.
        view = walkIn(g, @max(0, g.leftAt - p));
    } else {
        const age = beside * (1 - d.clamp((p - 2.20) / (r.returnSeconds - 3.33)));
        const stand = span(p, 1.48, 2.20);
        const reach = from.blend(retrieve(g), span(p, 0, 0.84));
        const step = path(g, age, true);
        view = reach.blend(step, stand);
        view.eye[1] += 0.31 * @sin(d.pi * stand);
        view.yaw = pan(reach.yaw, step.yaw, span(p, 1.74, 2.69));
        view.pitch += 0.179 * @sin(d.pi * stand);
    }
    const duration = g.returnDuration();
    return view.blend(board(g, stool(g.clock)), span(p, duration - 0.85, duration));
}
