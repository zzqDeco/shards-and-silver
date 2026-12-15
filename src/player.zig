// Hands, money and tankard are in the same world coordinates as the counter,
// chairs and playing pieces. A hand follows the handle, never the reverse.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const hand = @import("hands.zig").hand;
const m = @import("models.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const fl = d.fl;
const mix = d.mix;
const ease = d.ease;
const counter = d.tr(6.48, 0.765, 6.82).yaw(-0.28);

fn palm(p: V, right: V) T {
    return .{ .p = p, .x = right, .z = d.cross(d.Y, right) };
}
fn near(x: f32, y: f32, z: f32) V {
    return d.eye + d.right * s(x) + d.up * s(y) + d.front * s(z);
}

fn pay(time: f32) void {
    // The upturned palm carries four coins into view. Each tumbles with its
    // own period, bounces on the oak and skitters into the keeper's hand.
    const lift = ease((time - 0.10) / 0.41);
    const sweep = ease((time - 0.66) / 0.42);
    const launch = v(6.85, 1.055, 7.84);
    const wrist = mix(mix(near(-0.77, -1.44, 1.24), launch, lift), near(-1, -1.53, 1.12), sweep);
    const toss = palm(wrist, d.X).yaw(0.5).roll(d.pi + 0.19 * sweep).pitch(0.19 * lift);
    if (sweep < 1) hand(toss, near(-1, -1.13, 0.32), -1, 0.42 * (1 - lift) + 0.12 * sweep, 0);
    const gather = ease((time - 1.25) / 0.53);
    if (gather == 1) return;
    for ([_]f32{ 0.79, 0.89, 0.96, 1.04 }, 0..) |land, i| {
        const k = fl(i);
        const j = fl(i % 2) * 2 - 1;
        const l = fl(i / 2) * 2 - 1;
        const release = 0.51 + 0.023 * k;
        const t = d.clamp((time - release) / (land - release));
        const slide = d.clamp((time - land) / 0.22);
        const end = v(7.54 + 0.119 * j, 0.30, 6.564 + 0.113 * l);
        const pick = v(7.48, 0.379 + 0.02 * k, 5.901);
        const start = toss.at(v(j * 0.064, -0.125 - 0.023 * k, 0.076 + l * 0.07));
        var p = mix(start, end + v(-0.043, 0, 0.16), t);
        const bounce = @abs(@sin(slide * d.tau)) * (1 - slide);
        p += v(0.043 * slide, 1.92 * t * (1 - t) + 0.132 * bounce, -0.16 * slide);
        p = mix(p, pick, gather);
        const coin = (T{ .p = p }).roll(d.tau * t + 0.92 * bounce).pitch(j * 0.44 * @sin(t * d.pi));
        d.cyl(coin, 0.102, 0.034, 12, 0xcb7e23, .brass);
        d.cyl(coin, 0.082, 0.038, 12, 0xffce57, .brass);
        d.box(coin.move(0, 0.022, 0).yaw(0.785 + k), 0.07, 0.008, 0.07, 0xba6033, .brass);
        if (p[2] < 7.36) d.shadow(d.tr(p[0], 0.283, p[2]), 0.124, 0.109, 88);
    }
}

fn rest(g: *const r.Game, side: f32) T {
    const sign: f32 = if (g.localPlayer() == 0) 1 else -1;
    const x = if (side < 0) @as(f32, -1.86) else if (g.localPlayer() == 0) (if (g.table == 0) @as(f32, 0.72) else 1.12) else 0.28;
    const pivot = r.origin(g) + v(sign * x, 0.122, sign * 3.64);
    return palm(pivot, d.X * s(sign)).yaw(-side * 0.46);
}
fn elbow(side: f32) V {
    // Always terminate outside the lower frustum, even at the widest phone
    // aspect or while looking across the table towards an arriving player.
    return near(side * 1.53, -2.08, 0.72);
}

fn drink(g: *const r.Game) void {
    const take = if (g.phase == .buy) ease((g.time - 1.76) / 0.53) else @as(f32, 1);
    const lift = if (g.phase == .buy) ease((g.time - 2.28) / 0.39) else @as(f32, 1);
    const walk: f32 = switch (g.phase) {
        .walk => g.time,
        .wait => 3.4 + g.time,
        else => 0,
    };
    const place = ease((walk - 2.26) / 0.82);
    const letGo = ease((walk - 3.08) / 0.52);
    const i = g.localPlayer();
    const anchor = r.cupAnchor(g.table, i);
    const sway = 0.029 * @sin(g.clock * 4.1);
    const carry = near(1.01 + sway, -0.735 + sway * 0.81, 2.34);
    const yaw = std.math.atan2(-d.right[2], d.right[0]) - 0.24;
    const cupYaw = yaw + (@mod(r.cupAngle(g.table, i) - yaw + d.pi, d.tau) - d.pi) * place;
    var mug = (T{ .p = mix(mix(counter.p, carry, lift), r.origin(g) + anchor.p, place) }).yaw(-0.28 * (1 - lift) + cupYaw * lift);
    mug.p[1] += 0.172 * @sin(place * d.pi);
    if (walk < 3.08) m.mug(mug);
    if (take > 0) {
        const at = mug.move(0.552, 0, 0).p;
        const home = rest(g, 1);
        const pull = mix(near(1.23, -1.32, 1.37), at, take);
        const release = mix(pull, home.p, letGo) + v(0, 0.22 * @sin(d.pi * letGo), 0) + mug.x * s(0.30 * @sin(d.tau * letGo));
        const curl = take * (1 - ease((walk - 3.08) / 0.26));
        const handYaw = ease((walk - 3.19) / 0.41);
        const axis = d.norm(mix(mug.x, home.x, handYaw));
        const grip = palm(release, axis).roll(-d.pi * 0.5 * take * (1 - handYaw));
        const root = mix(near(1.56, -1.07, 0.38), elbow(1), letGo);
        hand(grip, root, 1, curl, 0);
    }
    if (walk > 1.96) {
        const hold = ease((walk - 1.96) / 0.94);
        var left = rest(g, -1);
        left.p = mix(near(-1.4, -1.25, 1.19), left.p, hold) + v(0, 0.23 * @sin(hold * d.pi), 0);
        hand(left, elbow(-1), -1, 0.055 * (1 - hold), 0);
    }
}

var previous: f32 = 0;
var lean: f32 = 0;
var contact: V = d.zero;
var tension: f32 = 0;
fn takeAim(g: *const r.Game, dt: f32) void {
    const active = g.player == g.localPlayer();
    const aiming = active and g.phase == .aim and (g.drag or g.controls.precision);
    const release = active and g.phase == .rolling and g.time < 0.156;
    if (aiming) {
        contact = r.origin(g) + g.bodies[g.player].pos() + g.strike + v(0, 0.113, 0);
        tension = g.power;
    }
    if (!release) lean = d.clamp(lean + (if (aiming) dt else -dt) / 0.24);
    const reach = ease(lean);
    const direction = d.cross(d.Y, d.right);
    const flick = if (release) ease(g.time / 0.156) else @as(f32, 0);
    // Only brace against our edge when the chair is within reach.
    const seat = r.origin(g) + r.seats[g.localPlayer()];
    const shift = (d.eye - seat) * v(1, 0, 1);
    const away = ease((@sqrt(d.dot(shift, shift)) - 2.15) / 1.55) * (1 - reach);
    const withdraw = @max(away, ease((d.eye[1] - 2.95) / 1.12));
    if (withdraw == 1 or g.phase == .rolling and !release or !active and g.phase == .aim) return;
    for (r.sides) |side| {
        const resting = rest(g, side);
        var wrist = resting;
        const root = mix(elbow(side), near(side * 1.26, -0.57, 0.28), reach);
        const point = if (side > 0) reach else @as(f32, 0);
        if (reach > 0) {
            const across = d.cross(direction, d.Y);
            const anchor = contact + direction * s(0.31 * flick) + v(0, 0.11 * @sin(flick * d.pi), 0);
            const angle = if (side > 0) -0.66 - 0.28 * tension + 0.24 * flick else @as(f32, 0.29);
            const tip = palm(anchor, across).yaw(angle);
            const target = if (side > 0) tip.move(0.127, 0.093, -0.508).p else contact - across * s(1.01) - direction * s(0.47) - v(0, 0.096, 0);
            const turn = std.math.atan2(d.dot(tip.x, resting.z), d.dot(tip.x, resting.x));
            wrist = resting.yaw(-turn * reach);
            wrist.p = mix(resting.p, target, reach) + v(0, 0.29 * @sin(reach * d.pi), 0);
        }
        // Retract in view space so reversals still clear the shot.
        wrist.p = mix(wrist.p, near(side * 1.12, -1.12, 0.87), @max(withdraw, flick));
        hand(wrist, root, side, 0, point);
    }
}

pub fn draw(g: *const r.Game) void {
    const dt = g.clock - previous;
    previous = g.clock;
    switch (g.phase) {
        .welcome => {
            lean = 0;
            m.mug(counter);
        },
        .buy => {
            pay(g.time);
            drink(g);
        },
        .choose, .walk, .wait => drink(g),
        .arrive, .aim, .rolling => takeAim(g, dt),
        .settle, .finish => lean = 0,
    }
}
