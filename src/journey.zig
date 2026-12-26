const layout = @import("layout.zig");
const inn = @import("inn.zig");
const bar = @import("bar.zig");
const lesson = @import("lesson.zig");
const table = @import("table.zig");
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
const barEye: f32 = 4.48;
fn stool(clock: f32) View {
    const breath = v(0.036 * @sin(clock * 0.53), 0.016 * @sin(clock * 0.89), 0);
    return atBar(r.barSeat.p + v(0, barEye, 0) + breath, r.bar.at(v(-2.45, 1.20, -1.24)), 1.58);
}

fn atCounter(g: *const r.Game) View {
    const calendar = stool(g.clock);
    // Start turning towards the empty tankard while sitting down. The
    // entrance clock can be minutes old by the time we reach the bar.
    const t = switch (g.lesson.step) {
        .entrance => @as(f32, 0),
        .bar => g.lesson.time,
        else => return calendar,
    };
    const pour = span(t, 0.08, bar.pourStart) - span(t, bar.slideEnd - 0.16, 2.79);
    const aside = span(t, 4.47, 5.03) - span(t, 5.96, 6.55);
    const eye = calendar.eye + r.bar.dir(v(-0.09 * aside, -0.07 * pour, -0.16 * pour));
    const mug = bar.drink(t).move(0, 0.23, 0).p;
    const keeper = r.bar.at(v(-0.22, 1.08, -1.19));
    const server = r.bar.at(v(-2.04, 1.84, -1.56));
    const mark = d.mix(d.mix(keeper, mug, pour), server, aside);
    const view = atBar(eye, mark, 1.69 + 0.07 * pour - 0.11 * aside);
    return view.blend(calendar, span(t, 7.02, lesson.barSeconds));
}

fn standing(a: @import("inn.zig").State) View {
    const head = a.pos + v(0.028 * @cos(a.gait) * a.stride, 0.044 * @sin(2 * a.gait) * a.stride, 0);
    return View{ .eye = head, .yaw = a.yaw, .pitch = a.pitch, .bar = 1, .zoom = 1.28 };
}
fn roam(g: *const r.Game) View {
    const a = g.inn;
    const walk = standing(a);
    if (a.seat) |seat| {
        const eyeY: f32 = if (seat.mode == .stool) barEye else inn.seatedEye;
        const seated = View{ .eye = seat.pos + v(0, eyeY, 0), .yaw = seat.yaw, .pitch = 0.46, .zoom = 1.35, .bar = 1 };
        return walk.blend(seated, ease(a.sit));
    }
    return walk.blend(atCounter(g), ease(a.sit));
}

fn opening(g: *const r.Game) View {
    const p = g.time;
    const approach = span(p, 0, 1.36);
    const through = span(p, 1.52, 3.62);
    const turn = span(p, 3.88, r.openSeconds);
    const lean = 0.71 * (span(p, 1.14, 1.94) - span(p, 1.95, 3.10));
    // Once clear of the swinging leaf, step to the aisle side of the stools.
    const aisle = span(p, 3.35, 4.59);
    const outside = layout.door.move(-0.07 + 0.15 * approach, 2.35 - 0.17 * approach + 0.57 * through, 6.2 - 4.03 * approach).p;
    const head = v(lerp(outside[0], g.inn.pos[0], aisle), outside[1], lerp(outside[2], g.inn.pos[2], through) - lean);
    const latch = layout.door.move(0.46, 0.94, -0.14).p;
    const focus = d.mix(d.mix(layout.door.move(0, 0.39, 0).p, latch, approach), r.bar.at(v(-0.27, 0.34, -0.24)), span(p, 1.48, 3.12));
    const bounce = 0.029 * @sin(p * d.tau / 0.46) * (@sin(approach * d.pi) + @sin(through * d.pi));
    var view = atBar(head + d.Y * s(bounce), focus, 1.58 - 0.23 * through);
    // Keep the knocker on the open side of the account screen, then
    // centre on the latch as the player steps forward.
    view.eye[2] += 1.28 * (1 - approach);
    view.zoom -= 0.15 * (1 - approach);
    view.yaw += 0.42 * (1 - approach);
    return view.blend(standing(inn.State.arrival(g.lesson.step)), turn);
}

fn board(g: *const r.Game, hall: View) View {
    var a = hall;
    a.eye = r.boardPoint(g, hall.eye);
    a.yaw += r.stageYaw(g);
    return a;
}

// A lesson skips the mug-carrying walk. Preserve the actual stool and
// heading as the coordinate system changes from the hall to the board.
pub fn tableStart(g: *const r.Game) View {
    return board(g, roam(g));
}

fn tray(g: *const r.Game) View {
    const i = g.localPlayer();
    const eye = r.seats[i] + v(0, inn.seatedEye / inn.tableScale, 0);
    const center = (r.spawn(g.table, i) + r.cupAnchor(g.table, i).p) * s(0.5);
    return View.toward(eye, center + inward(i) * s(1.39), 1.52);
}

fn walkIn(g: *const r.Game, t: f32) View {
    const reach = span(t, 0, r.walkSeconds);
    var view = tableStart(g).blend(tray(g), reach);
    view.pitch += 0.08 * @sin(reach * d.pi);
    return view;
}

// Follow the actual approach of all guests, including both side stools.
pub fn guests(g: *const r.Game, time: f32) View {
    const seat = tray(g);
    const i = g.localPlayer();
    if (g.training) return seat;
    var target = d.zero;
    for (0..g.players) |id| {
        if (id == i) continue;
        const age = time - d.fl(r.arrivalIndex(g, id)) * r.guestStagger;
        const guest = table.approach(table.seat(g, id), age);
        target += r.boardPoint(g, guest.move(0, 3.56, 0).p);
    }
    target /= s(d.fl(g.players - 1));
    const look = View.toward(seat.eye, target, if (g.players == 2) 1.39 else 1.22);
    return seat.blend(look, span(time, 0, 0.76));
}

// Stay on the chair side. Follow the server's tray before settling behind the crest.
pub fn setting(g: *const r.Game, initial: View) View {
    const home = tray(g);
    // Frame the tray at the left and our hilt at the right. Follow the
    // throw back to the blade rather than leaving the right hand offscreen.
    const sweep = span(g.time, 0.66, 1.26);
    const close = span(g.time, 0.04, 0.62) * (1 - sweep);
    const forward = inward(g.localPlayer());
    const right = d.cross(forward, d.Y);
    const eye = home.eye + d.Y * s(1.35) - forward * s(2.10) - right * s(0.32 * close);
    const mark = @import("staging.zig").serviceMark(g);
    const hilt = right * s(1.35) - forward * s(4.25) + d.Y * s(0.93);
    const look = d.mix(d.mix(hilt, mark + d.Y * s(2.12), 0.47), hilt, sweep);
    const view = View.toward(eye, d.mix(look, d.zero, span(g.time, 1.24, 1.88)), 1.13 + sweep * 0.28);
    return initial.blend(view, span(g.time, 0, 0.59));
}

// Back in the player's chair, glance between the two speakers. Their marks
// are room-sized offsets from the table centre, rotated with the chosen seat.
pub fn farewell(g: *const r.Game, initial: View) View {
    const t = if (g.lesson.step == .choice) lesson.endingSeconds + g.lesson.time else g.lesson.time;
    const aside = span(t, 2.51, 3.17) - span(t, 4.63, 5.18);
    const glare = span(t, 4.76, 5.21) - span(t, 5.44, 6.26);
    const scale = s(1.0 / inn.tableScale);
    const lean = v(-0.10 * aside, 0.018 * @sin(g.clock * 0.97), -0.18 - 0.09 * glare);
    const eye = r.seats[0] + (v(0, inn.seatedEye, 0) + lean) * scale;
    const keeper = v(1.44, 1.01, -3.60);
    const server = v(-3.79, 1.78, -2.20);
    const mark = d.mix(keeper, server, 0.21 + 0.56 * aside - 0.09 * glare);
    const view = View.toward(eye, mark * scale, 1.91 + 0.24 * glare - 0.17 * span(t, 5.56, 6.30));
    const back = span(t, 0, 1.06);
    var shot = initial.blend(view, back);
    // Lift clear of the stack when the last shot ends across the table.
    const travel = eye - initial.eye;
    const arc = 4 * back * (1 - back) * ease(d.dot(travel, travel) / 80);
    shot.eye[1] += 1.74 * arc;
    shot.pitch += 0.13 * arc;
    const edge = v(0, 0, r.seats[0][2] - 4.65);
    return shot.blend(View.toward(shot.eye, edge, 1.82), ease(g.lesson.lookingDown()));
}

pub fn enter(g: *const r.Game) View {
    return switch (g.phase) {
        .opening => opening(g),
        .welcome, .choose => roam(g),

        .walk => walkIn(g, g.time),
        .wait => tray(g),
        .arrive => if (g.camera.fromRange) |from| from.blend(guests(g, g.time), span(g.time, 0, 0.56)) else guests(g, g.time),
        else => unreachable,
    };
}

pub fn returnStand(g: *const r.Game) f32 {
    return span(span(g.time, 0, r.returnSeconds), 0.31, 1);
}

pub fn returnSeated(g: *const r.Game) bool {
    return span(g.time, 0, r.returnSeconds) >= 0.62;
}

pub fn leave(g: *const r.Game, from: View) View {
    const t = span(g.time, 0, r.returnSeconds);
    const seat = tableStart(g);
    const aisle = board(g, standing(g.inn.standing()));
    return from.blend(seat, span(t, 0, 0.62)).blend(aisle, returnStand(g));
}
