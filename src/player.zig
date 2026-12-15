const shapes = @import("shapes.zig");
// Hands, money and tankard are in the same world coordinates as the counter,
// chairs and playing pieces. A hand follows the handle, never the reverse.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const hand = @import("hands.zig").hand;
const journey = @import("journey.zig");
const m = @import("models.zig");
const staging = @import("staging.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const fl = d.fl;
const mix = d.mix;
const ease = d.ease;
const counter = r.bar.move(-0.87, 0.765, 0.17).yaw(-0.28);

// The keeper and the player hold the same mug for a quarter second. The
// keeper is still letting go of the bowl when the player closes on the lug.
pub fn handoff(time: f32) T {
    const offer = ease((time - 1.68) / 0.62);
    var mug = counter;
    mug.p = mix(counter.p, r.bar.at(v(0.43, 1.20, 0.75)), offer) + d.Y * s(0.113 * @sin(offer * d.pi));
    return mug;
}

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

fn pay(time: f32) void {
    // The upturned palm carries four coins into view. Each tumbles with its
    // own period, bounces on the oak and skitters into the keeper's hand.
    const lift = ease((time - 0.10) / 0.41);
    const sweep = ease((time - 0.66) / 0.42);
    const launch = r.bar.at(v(-0.50, 1.055, 1.19));
    const fetch = ease(time / 0.19);
    const pouch = mix(barPalm(-1).p, near(-0.77, -1.44, 1.24), fetch);
    const wrist = mix(mix(pouch, launch, lift), near(-1, -1.53, 1.12), sweep);
    const toss = palm(wrist, r.bar.x).yaw(0.05 + 0.45 * fetch).roll(d.pi * fetch + 0.19 * sweep).pitch(0.19 * lift);
    if (sweep < 1) hand(toss, near(-1.37 + fetch * 0.37, -1.21 + 0.08 * fetch, 0.58 - 0.26 * fetch), -1, .{ .curl = 0.42 * fetch * (1 - lift) + 0.12 * sweep });
    const gather = ease((time - 1.25) / 0.53);
    if (time < 0.19 or gather == 1) return;
    for ([_]f32{ 0.79, 0.89, 0.96, 1.04 }, 0..) |land, i| {
        const k = fl(i);
        const j = fl(i % 2) * 2 - 1;
        const l = fl(i / 2) * 2 - 1;
        const release = 0.51 + 0.023 * k;
        const t = d.clamp((time - release) / (land - release));
        const slide = d.clamp((time - land) / 0.22);
        const end = r.bar.at(v(0.19 + 0.119 * j, 0.30, -0.086 + 0.113 * l));
        const pick = r.bar.at(v(0.13, 0.379 + 0.02 * k, -0.749));
        const start = toss.at(v(j * 0.064, -0.125 - 0.023 * k, 0.076 + l * 0.07));
        var p = mix(start, end + r.bar.dir(v(-0.043, 0, 0.16)), t);
        const bounce = @abs(@sin(slide * d.tau)) * (1 - slide);
        p += r.bar.dir(v(0.043 * slide, 1.92 * t * (1 - t) + 0.132 * bounce, -0.16 * slide));
        p = mix(p, pick, gather);
        const coin = (T{ .p = p }).roll(d.tau * t + 0.92 * bounce).pitch(j * 0.44 * @sin(t * d.pi));
        d.cyl(coin, 0.102, 0.034, 12, 0xcb7e23, .brass);
        d.cyl(coin, 0.082, 0.038, 12, 0xffce57, .brass);
        d.box(coin.move(0, 0.022, 0).yaw(0.785 + k), 0.07, 0.008, 0.07, 0xba6033, .brass);
        if (d.dot(p - r.bar.p, r.bar.z) < 0.71) d.shadow(d.tr(p[0], 0.283, p[2]), 0.124, 0.109, 88);
    }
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

// The hall is life size. The table is rendered at sceneScale. The camera,
// cup and hands cross that boundary together, with no jump in screen size.
fn barToBoard(g: *const r.Game, a: T) T {
    const frame = (T{}).yaw(-r.stageYaw(g)).scale(1.0 / r.sceneScale);
    return .{ .p = r.boardPoint(g, a.p), .x = frame.dir(a.x), .y = frame.dir(a.y), .z = frame.dir(a.z) };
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

// The thumb and four fingers straddle the vertical handle. Trace the same
// arc backwards when retrieving the drink, clearing the brass lug first.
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

fn receive(g: *const r.Game) void {
    const lift = ease((g.time - 2.55) / 0.46);
    const mug = moveMug(handoff(g.time), carrying(g, 1), lift, 0.16);
    m.mug(mug);
    grip(mug, barPalm(1), near(1.37, -1.21, 0.58), r.bar.z * s(0.21), (2.33 - g.time) / 0.52);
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
    const size = 1 + (1.0 / r.sceneScale - 1) * ease(1 - time / 2.18);
    const mug = moveMug(carrying(g, size), r.cupAnchor(g.table, i), ease(1 + since / 0.77), 0.172);
    if (since < 0) m.mug(mug);
    grip(mug, rest(g, 1), elbow(1), -journey.inward(i) * s(1.54), since / (r.walkSeconds - r.placeTime));
    brace(g, ease((since + 0.88) / 0.84));
}

fn flatDistance2(a: V, b: V) f32 {
    const p = (a - b) * v(1, 0, 1);
    return d.dot(p, p);
}

// A mug knocked across the table gets a push back from the nearest seated
// opponent. The hand contact ends as the mug begins to slide.
pub fn nudge(g: *const r.Game, id: usize) ?staging.Hand {
    const t = g.time;
    const i = g.localPlayer();
    if (t <= 0.08 or t >= 0.73 or !g.seated(i)) return null;
    const cup = g.bodies[r.cupIndex(i)];
    if (!cup.alive) return null;
    const anchor = r.cupAnchor(g.table, i);
    const turn = d.norm((anchor.p - cup.pos()) * v(1, 0, 1));
    const touch = cup.pos() - turn * s(0.39);
    if (flatDistance2(touch, r.seats[id]) > 2.7 * 2.7) return null;
    const reach = ease((t - 0.08) / 0.25) - ease((t - 0.41) / 0.32);
    const pos = touch + turn * s(0.59 * ease((t - 0.33) / 0.19));
    const contact = palm(pos, d.cross(turn, d.Y));
    return .{ .wrist = contact.move(0, 0.117, -0.29), .reach = reach, .grip = 0.42 * reach };
}

// Ease the actual Jolt rotation to an upright handle using the short arc of
// the quaternion. A cup that stayed in reach is picked up where it stopped.
fn recover(g: *const r.Game, b: r.Body) T {
    const i = g.localPlayer();
    const base = r.cupAnchor(g.table, i);
    const nearby = flatDistance2(b.pos(), base.p) < 0.80 * 0.80 and b.pose.y >= 0;
    const slide = ease((g.time - 0.33) / 0.74);
    var q = b.pose;
    const final = if (nearby) v(q.x, base.p[1], q.z) else base.p;
    const yaw = r.cupAngle(g.table, i) * 0.5;
    const y = @sin(yaw);
    const w = @cos(yaw);
    const sign: f32 = if (q.qy * y + q.qw * w < 0) -1 else 1;
    const straighten = ease((g.time - 0.52) / 0.61);
    const start = @Vector(4, f32){ q.qx, q.qy, q.qz, q.qw };
    const end = @Vector(4, f32){ 0, y * sign, 0, w * sign };
    const a = start + (end - start) * @as(@Vector(4, f32), @splat(straighten));
    const unit = a / @as(@Vector(4, f32), @splat(@sqrt(@reduce(.Add, a * a))));
    q.qx = unit[0];
    q.qy = unit[1];
    q.qz = unit[2];
    q.qw = unit[3];
    var cup = d.rigid(q);
    cup.p = mix(b.pos(), final, slide);
    const radial = shapes.cupRadius * @sqrt(cup.y[0] * cup.y[0] + cup.y[2] * cup.y[2]);
    const bottom = shapes.cupBase * @abs(cup.y[1]) + radial;
    cup.p[1] = @max(cup.p[1], bottom * ease((g.time - 0.33) / 0.09));
    return cup;
}

fn collect(g: *const r.Game) void {
    const i = g.localPlayer();
    const t = g.time;
    const b = g.bodies[r.cupIndex(i)];
    const heading = journey.inward(i);
    const carry = carrying(g, 1);
    var mug: T = undefined;
    var away = -heading * s(1.54);
    // A dropped cup is below the lip of the table. Reach over the outside
    // edge and lift straight up before bringing it into the player's view.
    if (!b.alive) {
        const low = (T{ .p = journey.droppedCup(i, t) }).yaw(r.cupAngle(g.table, i));
        mug = moveMug(low, carry, ease((t - 1.63) / 0.45), 0.12);
        away = -heading * s(0.80) + d.Y * s(1.55) + d.cross(heading, d.Y) * s(0.38);
    } else {
        const at = recover(g, b);
        mug = if (t < 1.32) at else moveMug(at, carry, ease((t - 1.32) / 0.76), 0.172);
    }
    m.mug(mug);
    const wasSeated = g.leftFrom == .walk or g.leftFrom == .wait or g.leftFrom == .arrive;
    const reach = if (wasSeated) @as(f32, 1) else ease((t - 0.57) / 0.31);
    brace(g, reach - ease((t - 1.35) / 0.33));
    if (reach > 0) {
        var start = rest(g, 1);
        start.p = mix(near(1.32, -1.54, 1.17), start.p, reach) + d.Y * s(0.15 * @sin(reach * d.pi));
        const unhand = if (g.leftFrom == .walk) (g.leftAt + t - r.placeTime) / (r.walkSeconds - r.placeTime) else 1;
        grip(mug, start, elbow(1), away, @min(unhand, (1.32 - t) / 0.44));
    }
}

fn returnDrink(g: *const r.Game) void {
    const partial = g.turningBack();
    if (partial and g.time <= g.leftAt) return seatDrink(g, g.leftAt - g.time);
    if (!partial and g.time < 2.08) return collect(g);
    const size = 1.0 / r.sceneScale;
    const left = g.returnDuration() - g.time;
    const k = if (partial) size else 1 + (size - 1) * ease((g.time - 2.08) / 1.93);
    const mug = moveMug(carrying(g, k), barToBoard(g, counter), ease((1.13 - left) / 0.57), 0.19);
    m.mug(mug);
    grip(mug, barToBoard(g, barPalm(1)), near(1.37 * size, -1.21 * size, 0.58 * size), d.zero, 1 - left / 0.56);
    barHand(-1, left, barToBoard(g, barPalm(-1)));
}

fn setTable(g: *const r.Game) void {
    const i = g.localPlayer();
    const belt = staging.belt(i);
    @import("hands.zig").belt(belt);
    // A rematch begins overhead. Keep both sleeves attached to the seated
    // shoulders until the lens is back in first person.
    const overhead = ease((d.scene.eye[1] - 4.8) / 2.3);
    const shoulders = belt.move(-0.78, 1.12, -1.37);
    hand(rest(g, -1), mix(elbow(-1), shoulders.move(-0.56, 0, 0).p, overhead), -1, .{});
    var wrist = rest(g, 1);
    var forearm = elbow(1);
    var curl: f32 = 0;
    if (staging.hand(g, i)) |a| {
        const k = a.reach;
        const z = d.norm(mix(wrist.z, a.wrist.z, k));
        const x = d.norm(d.cross(z, mix(wrist.y, a.wrist.y, k)));
        // Pass outside the rim on the way down to the belt, then over the
        // tankard if the returning hand would sweep through its bowl.
        const arc = @sin(d.pi * k);
        wrist.p = mix(wrist.p, a.wrist.p, k) - belt.z * s(0.49 * arc);
        const above = ease(1 - flatDistance2(wrist.p, r.cupAnchor(g.table, i).p) / 2.56);
        wrist.p += d.Y * s((0.28 + 1.12 * above) * arc);
        wrist.x = x;
        wrist.y = d.cross(x, z);
        wrist.z = z;
        const extend = ease((wrist.p[1] + 0.29) / 0.73);
        forearm = mix(forearm, near(1.59 - 0.58 * extend, -0.84 - 0.63 * extend, 0.64 + 0.53 * extend), k);
        curl = 0.42 * a.grip;
    }
    hand(wrist, mix(forearm, shoulders.move(0.56, 0, 0).p, overhead), 1, .{ .curl = curl });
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
        .opening => {
            pushDoor(g);
            sitAtBar(r.openSeconds - g.time);
        },
        .welcome => sitAtBar(0),
        .buy => {
            pay(g.time);
            receive(g);
        },
        .choose => {
            const mug = carrying(g, 1);
            m.mug(mug);
            grip(mug, barPalm(1), near(1.37, -1.21, 0.58), d.zero, 0);
        },
        .walk => seatDrink(g, g.time),
        .wait, .arrive => for (r.sides) |side| hand(rest(g, side), elbow(side), side, .{}),
        .aim, .rolling => takeAim(g),
        .setting => setTable(g),
        .settle, .finish => {},
        .returning => returnDrink(g),
    }
}
