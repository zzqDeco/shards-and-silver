const layout = @import("layout.zig");
// Shared world-space marks for the travellers, door and first-person lens.
const std = @import("std");
const d = @import("draw.zig");

const r = @import("rules.zig");
const V = d.V;
const v = d.v;
const s = d.s;
const ease = d.ease;

pub fn door(g: *const r.Game) d.T {
    // +X runs from the left hinge to the latch. +Z is the outside face.
    const t = if (g.phase == .opening) g.time else 0;
    const swing = ease((t - 1.22) / 1.16) - ease((t - 3.62) / 1.33);
    return layout.door.move(-1.65, layout.floor, 0).yaw(1.52 * swing);
}

pub fn inward(i: usize) V {
    return ([_]V{ -d.Z, d.Z, -d.X, d.X })[i];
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
    return atBar(r.barSeat.p + v(0, 4.48, 0) + breath, r.bar.at(v(-0.46, 1.04, -1.24)), 1.52);
}

fn roam(g: *const r.Game) View {
    const a = g.inn;
    const head = a.pos + v(0.028 * @cos(a.gait) * a.stride, 0.044 * @sin(2 * a.gait) * a.stride, 0);
    const walk = View{ .eye = head, .yaw = a.yaw, .pitch = a.pitch, .bar = 1, .zoom = 1.28 };
    if (a.seat) |seat| {
        const seated = View{ .eye = seat.pos + v(0, 3.96, 0), .yaw = seat.yaw, .pitch = 0.46, .zoom = 1.35, .bar = 1 };
        return walk.blend(seated, ease(a.sit));
    }
    return walk.blend(stool(g.clock), ease(a.sit));
}

fn opening(g: *const r.Game) View {
    const p = g.time;
    const approach = span(p, 0, 1.36);
    const through = span(p, 1.52, 3.62);
    const turn = span(p, 3.88, r.openSeconds);
    const lean = 0.71 * (span(p, 1.14, 1.94) - span(p, 1.95, 3.10));
    // Once clear of the swinging leaf, step to the aisle side of the stools.
    const aisle = span(p, 3.35, 4.59);
    const head = v(lerp(10.03 + 0.15 * approach, g.inn.pos[0], aisle), 2.35 - 0.17 * approach + 0.57 * through, lerp(24.2 - 4.03 * approach, g.inn.pos[2], through) - lean);
    const latch = v(10.56, 0.94, 17.86);
    const focus = d.mix(d.mix(layout.door.move(0, 0.39, 0).p, latch, approach), r.bar.at(v(-0.27, 0.34, -0.24)), span(p, 1.48, 3.12));
    const bounce = 0.029 * @sin(p * d.tau / 0.46) * (@sin(approach * d.pi) + @sin(through * d.pi));
    const view = atBar(head + d.Y * s(bounce), focus, 1.58 - 0.23 * through);
    return view.blend(roam(g), turn);
}

const takeAway = View{ .eye = v(9.74, 2.62, 8.92), .yaw = 1.09, .pitch = 0.22, .zoom = 1.64, .bar = 1 };
fn counter(g: *const r.Game) View {
    const pay = atBar(r.bar.at(v(-0.76, 2.20, 2.63)), r.bar.at(v(-0.14, 1.02, -0.71)), 1.88);
    if (g.time < 0.55) return stool(g.clock).blend(pay, ease(g.time / 0.55));
    const handoff = atBar(r.bar.at(v(-0.35, 2.23, 2.87)), r.bar.at(v(0.25, 1.22, -0.42)), 1.65);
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
    const eye = if (g.inn.mode == .online) r.seats[i] + v(0, 5.36, 0) else r.boardPoint(g, layout.tableEdge.move(0, 2.13 - layout.tableEdge.p[1], 1.36).p);
    const center = (r.spawn(g.table, i) + r.cupAnchor(g.table, i).p) * s(0.5);
    return View.toward(eye, center + inward(i) * s(1.39), 1.52);
}

// Pivot out of the stool, walk behind the near edge, then enter the
// pulled-out chair from its right. The return follows the same aisle.
const beside = 2.26;
fn path(g: *const r.Game, p: f32, back: bool) View {
    const step = span(p, 0, beside);
    const aisle = span(p, 0, 0.97);
    const z = if (g.inn.mode == .online) lerp(takeAway.eye[2], 14.43, step) else takeAway.eye[2] + 0.86 * aisle - 0.37 * span(p, 1.54, beside);
    const walk = span(p, 0, 0.31) * (1 - span(p, beside - 0.30, beside));
    const head = lerp(2.62, 2.94, aisle) + 0.031 * @sin((p - 0.28) * d.tau / 0.46) * walk;
    const outward = takeAway.yaw - 2.49 * span(p, 0, 1.40) + 0.79 * span(p, 1.38, beside);
    const home = takeAway.yaw + 0.65 * span(p, 0, 1.31);
    return board(g, .{
        .eye = v(lerp(takeAway.eye[0], if (g.inn.mode == .online) 5.58 else 0.02, step), head, z),
        .yaw = if (back) home else outward,
        .pitch = 0.22 - 0.049 * aisle + 0.209 * span(p, 1.48, beside),
        .zoom = lerp(takeAway.zoom, 1.46, step),
        .bar = 1 - step,
    });
}

fn walkIn(g: *const r.Game, t: f32) View {
    const sit = span(t, 1.04, r.walkSeconds);
    const to = tray(g);
    const aisle = to.eye + d.cross(inward(g.localPlayer()), d.Y) * s(2.13) + d.Y * s(1.35);
    const near = View.toward(aisle, d.zero, 1.4);
    const from = board(g, roam(g));
    var view = from.blend(near, span(t, 0, 1.27)).blend(to, sit);
    view.eye[1] += 0.18 * @sin(sit * d.pi);
    view.pitch += 0.154 * @sin(sit * d.pi);
    return view;
}

// Look up from the cup to the two arriving silhouettes. Keep the far and
// side chairs inside the same frame while the knights pull them forward.
pub fn guests(g: *const r.Game, time: f32) View {
    const seat = tray(g);
    const i = g.localPlayer();
    if (g.training) return seat;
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

// Stay on the chair side. Follow the server's tray before settling behind the crest.
pub fn setting(g: *const r.Game, initial: View) View {
    const home = tray(g);
    const eye = home.eye + d.Y * s(1.32) - inward(g.localPlayer()) * s(0.75);
    const look = d.mix(@import("staging.zig").serviceMark(g), d.zero, span(g.time, 0.55, 1.48));
    const close = span(g.time, 0.04, 0.64) * (1 - span(g.time, 0.76, 1.56));
    return initial.blend(View.toward(eye, look, 1.24 + 0.71 * close), span(g.time, 0, 0.60));
}

pub fn enter(g: *const r.Game) View {
    return switch (g.phase) {
        .opening => opening(g),
        .welcome, .choose => roam(g),
        .buy => counter(g),

        .walk => walkIn(g, g.time),
        .wait => tray(g),
        .arrive => if (g.camera.fromRange) |from| from.blend(guests(g, g.time), span(g.time, 0, 0.56)) else guests(g, g.time),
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
