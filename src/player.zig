const shapes = @import("shapes.zig");
// Hands and tankard are in the same world coordinates as the counter,
// chairs and playing pieces. A hand follows the handle, never the reverse.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const hand = @import("hands.zig").hand;
const journey = @import("journey.zig");
const m = @import("models.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const mix = d.mix;
const ease = d.ease;
const counter = r.bar.move(-0.87, 0.765, 0.17).yaw(-0.28);

fn palm(p: V, right: V) T {
    return .{ .p = p, .x = right, .z = d.cross(d.Y, right) };
}
fn near(x: f32, y: f32, z: f32) V {
    return d.scene.eye + d.scene.right * s(x) + d.scene.up * s(y) + d.scene.front * s(z);
}

fn pushDoor(g: *const r.Game) void {
    const reach = ease((g.time - 0.63) / 0.59) - ease((g.time - 1.85) / 0.50);
    if (reach == 0) return;
    // The fleshy pad just behind the knuckles plants on the moving panel.
    // Keep the thumb towards the hinge and the fingers pointing up.
    const panel = journey.door(g).move(2.23, 3.31, 0.11);
    const face = (T{ .p = panel.p, .x = panel.x, .y = panel.z, .z = panel.y }).yaw(-0.12);
    var wrist = face.pitch(0.79 * (1 - reach));
    const target = face.move(0, 0.077, -0.136).p;
    wrist.p = mix(near(0.93, -1.47, 1.03), target, reach) + panel.z * s(0.21 * @sin(d.pi * reach));
    hand(wrist, near(1.13, -1.31, 0.29), 1, .{ .flat = true });
}

fn barPalm(side: f32) T {
    const at = r.bar.at(v(0.73 + side * 0.78, 0.413, 0.74));
    return palm(at, r.bar.x).yaw(-0.19 - 0.24 * side);
}

fn barHand(side: f32, secondsLeft: f32, home: T) void {
    const reach = ease(1 - (secondsLeft + 0.05 * side - 0.06) / 0.61);
    if (reach == 0) return;
    var wrist = home;
    const k = home.y[1];
    wrist.p = mix(near(side * 1.25 * k, -1.58 * k, 1.13 * k), wrist.p, reach) + home.y * s(0.28 * @sin(reach * d.pi));
    hand(wrist, near(1.37 * side * k, -1.21 * k, 0.58 * k), side, .{ .curl = 0.17 * (1 - reach) });
}
fn sitAtBar(secondsLeft: f32) void {
    m.mug(counter);
    for (r.sides) |side| barHand(side, secondsLeft, barPalm(side));
}

fn rest(g: *const r.Game, side: f32) T {
    const i = g.localPlayer();
    const inward = journey.inward(i);
    const across = d.cross(inward, d.Y);
    const edge: f32 = if (i == 2) r.halfW else r.halfL;
    // On the side seat the mug is on opposite sides in the two layouts.
    const x: f32 = switch (i) {
        0 => if (side < 0) -1.17 else if (g.table == 0) 0.72 else 1.12,
        1 => if (side < 0) -1.86 else 0.28,
        else => if (d.dot(r.cupAnchor(g.table, i).p, across) * side > 0) 0.42 * side else 1.45 * side,
    };
    const pivot = -inward * s(edge + 0.02) + across * s(x) + d.Y * s(0.122);
    return palm(pivot, across).yaw(-side * 0.46);
}
fn elbow(side: f32) V {
    // Always terminate outside the lower frustum, even at the widest phone
    // aspect or while looking across the table towards an arriving player.
    return near(side * 1.53, -2.08, 0.72);
}

// The hall is life size. The table is rendered at the lobby scale. The camera,
// cup and hands cross that boundary together, with no jump in screen size.
fn inverseScale(g: *const r.Game) f32 {
    const x = r.stage(g).x;
    return 1 / @sqrt(d.dot(x, x));
}
fn carrying(g: *const r.Game, size: f32) T {
    const sway = 0.029 * @sin(g.clock * 4.1);
    const p = near((1.01 + sway) * size, (-0.62 + sway * 0.81) * size, 2.34 * size);
    return (T{ .p = p }).yaw(std.math.atan2(-d.scene.right[2], d.scene.right[0]) - 0.24).scale(size);
}

fn moveMug(a: T, b: T, amount: f32, height: f32) T {
    const yaw = std.math.atan2(-a.x[2], a.x[0]);
    const turn = @mod(std.math.atan2(-b.x[2], b.x[0]) - yaw + d.pi, d.tau) - d.pi;
    const p = mix(a.p, b.p, amount) + d.Y * s(height * @sin(amount * d.pi));
    return (T{ .p = p }).yaw(yaw + turn * amount).scale(a.y[1] + (b.y[1] - a.y[1]) * amount);
}

// The thumb and four fingers straddle the vertical handle.
fn grip(mug: T, home: T, root: V, away: V, release: f32) void {
    const retract = ease((release - 0.245) / 0.755);
    const size = @sqrt(d.dot(mug.x, mug.x));
    const clear = mug.move(shapes.grip + 0.34 * ease(release / 0.28), 0, 0).p + away * s(ease((release - 0.105) / 0.44));
    const pos = mix(clear, home.p, retract) + d.Y * s(0.22 * size * @sin(d.pi * retract));
    const axis = d.norm(mix(mug.x * v(1, 0, 1), home.x, retract));
    const wrist = palm(pos, axis).roll(-d.pi * 0.5 * (1 - retract)).scale(size);
    const forearm = mix(near(1.56 * size, -1.07 * size, 0.38 * size), root, retract);
    hand(wrist, forearm, 1, .{ .curl = 1 - ease(release / 0.37) });
}

fn brace(g: *const r.Game, reach: f32) void {
    if (reach == 0) return;
    var left = rest(g, -1);
    left.p = mix(near(-1.4, -1.25, 1.19), left.p, reach) + d.Y * s(0.23 * @sin(reach * d.pi));
    hand(left, elbow(-1), -1, .{ .curl = 0.055 * (1 - reach) });
}

fn seatDrink(g: *const r.Game, time: f32) void {
    const i = g.localPlayer();
    const since = time - r.placeTime;
    const size = 1 + (inverseScale(g) - 1) * ease(1 - time / r.placeTime);
    const mug = moveMug(carrying(g, size), r.cupAnchor(g.table, i), ease(1 + since / 0.77), 0.172);
    if (since < 0) m.mug(mug);
    grip(mug, rest(g, 1), elbow(1), -journey.inward(i) * s(1.54), since / (r.walkSeconds - r.placeTime));
    brace(g, ease((since + 0.88) / 0.84));
}

fn takeAim(g: *const r.Game) void {
    const active = g.player == g.localPlayer();
    const release = active and g.phase == .rolling and g.time < 0.156;
    const gesture = g.camera.gesture;
    const contact = gesture.contact + v(0, 0.013, 0);
    const reach = ease(gesture.reach);
    const direction = d.cross(d.Y, d.scene.right);
    const flick = if (release) ease(g.time / 0.156) else @as(f32, 0);
    // Only brace against our edge when the chair is within reach.
    const seat = r.seats[g.localPlayer()];
    const shift = (d.scene.eye - seat) * v(1, 0, 1);
    const away = ease((@sqrt(d.dot(shift, shift)) - 2.15) / 1.55) * (1 - reach);
    const withdraw = @max(away, ease((d.scene.eye[1] - 2.95) / 1.12));
    if (withdraw == 1 or g.phase == .rolling and !release or !active and g.phase == .aim) return;
    for (r.sides) |side| {
        const resting = rest(g, side);
        var wrist = resting;
        const root = mix(elbow(side), near(side * 1.26, -0.57, 0.28), reach);
        const point = if (side > 0) reach else @as(f32, 0);
        if (reach > 0) {
            const across = d.cross(direction, d.Y);
            const anchor = contact + direction * s(0.31 * flick) + v(0, 0.11 * @sin(flick * d.pi), 0);
            const angle = if (side > 0) -0.66 - 0.28 * gesture.tension + 0.24 * flick else @as(f32, 0.29);
            const tip = palm(anchor, across).yaw(angle);
            const target = if (side > 0) tip.move(0.127, 0.093, -0.508).p else (contact - across * s(1.01) - direction * s(0.47)) * v(1, 0, 1) + v(0, 0.116, 0);
            const turn = std.math.atan2(d.dot(tip.x, resting.z), d.dot(tip.x, resting.x));
            wrist = resting.yaw(-turn * reach);
            wrist.p = mix(resting.p, target, reach) + v(0, 0.29 * @sin(reach * d.pi), 0);
        }
        // Retract in view space so reversals still clear the shot.
        wrist.p = mix(wrist.p, near(side * 1.12, -1.12, 0.87), @max(withdraw, flick));
        hand(wrist, root, side, .{ .point = point });
    }
}

pub fn draw(g: *const r.Game) void {
    switch (g.phase) {
        .opening => pushDoor(g),
        .welcome, .choose => {
            if (g.inn.sit > 0 and g.inn.seat == null) sitAtBar(1 - g.inn.sit) else {
                m.mug(counter);
                for (r.sides) |side| {
                    const sway = side * g.inn.stride * @sin(g.inn.gait);
                    const wrist = near(side * (0.82 + 0.07 * sway), -0.82 + 0.11 * sway, 1.08 + 0.13 * sway);
                    hand(palm(wrist, d.scene.right).yaw(-side * 0.28), near(side * 1.2, -1.23, 0.35), side, .{ .curl = 0.46 });
                }
            }
        },
        .walk => seatDrink(g, g.time),
        .wait, .arrive, .setting => for (r.sides) |side| hand(rest(g, side), elbow(side), side, .{}),
        .aim, .rolling => takeAim(g),

        .settle, .finish, .returning => {},
    }
}
