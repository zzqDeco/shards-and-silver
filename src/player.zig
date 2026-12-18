const shapes = @import("shapes.zig");
// Hands and tankard are in the same world coordinates as the counter,
// chairs and playing pieces. A hand follows the handle, never the reverse.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const hands = @import("hands.zig");
const hand = hands.hand;
const journey = @import("journey.zig");
const m = @import("models.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const mix = d.mix;
const ease = d.ease;
const bar = @import("bar.zig");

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
    const arc = @sin(d.pi * reach);
    const release = ease((g.time - 1.85) / 0.50);
    // Roll off the heel of the palm. The fingers stay clear of the door
    // on approach and the elbow follows the swinging panel on release.
    var wrist = face.pitch(-0.035 - 0.38 * (1 - reach)).roll(0.18 * arc - 0.21 * release);
    const target = face.move(0, 0, -0.052).p - wrist.dir(v(0, -0.077, 0.084));
    wrist.p = mix(near(0.93, -1.47, 1.03), target, reach) + panel.z * s(0.21 * arc);
    hand(wrist, near(1.13 + 0.15 * arc, -1.31 + 0.17 * reach, 0.29), 1, .{ .flat = true });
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
// The shoulders follow yaw, not pitch. Looking up leaves the arms low in
// world space. Each wrist trails its own elbow over the walking cycle.
fn walkingHands(g: *const r.Game, settle: f32) void {
    if (settle == 1 or d.scene.front[1] > 0.12) return;
    const right = d.scene.right;
    const forward = d.cross(d.Y, right);
    const shoulders = d.scene.eye - d.Y * s(1.17 + 0.89 * settle);
    for (r.sides) |side| {
        if (side > 0 and (g.inn.hasAle or (g.inn.seat == null and g.inn.sit > 0))) continue;
        const swing = side * g.inn.stride;
        const step = swing * @sin(g.inn.gait);
        const trail = swing * @sin(g.inn.gait - 0.36);
        const root = shoulders + right * s(1.04 * side) + forward * s(0.19 * step) - d.Y * s(0.39);
        const at = shoulders + right * s(side * (0.81 - 0.056 * trail)) +
            forward * s(0.64 + 0.23 * trail) + d.Y * s(0.089 * trail + 0.018 * @sin(2.1 * g.clock));
        const wrist = palm(at, right).yaw(-side * (0.25 + 0.08 * trail)).pitch(0.38 - 0.20 * step).roll(-0.42 * side);
        hand(wrist, root, side, .{ .curl = 0.39 - 0.055 * trail });
    }
}

fn rest(g: *const r.Game, side: f32) T {
    const i = g.localPlayer();
    const inward = journey.inward(i);
    const across = d.cross(inward, d.Y);
    // Both layouts rotate the same rail and mug clearance with the seat.
    const pivot = -inward * s(r.halfL + 0.02) + across * s(1.14 * side) + d.Y * s(0.122);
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
    var p = near((1.01 + sway) * size, (-0.62 + sway * 0.81) * size, 2.34 * size);
    // The lowered seat camera looks down far enough that a screen-space
    // offset alone would sink the cup through the wood before placement.
    p[1] = @max(p[1], (shapes.cupBase + 0.11 + sway * 0.52) * size);
    return (T{ .p = p }).yaw(std.math.atan2(-d.scene.right[2], d.scene.right[0]) - 0.24).scale(size);
}

fn turnToward(a: T, b: T, amount: f32) T {
    const yaw = std.math.atan2(-a.x[2], a.x[0]);
    const turn = @mod(std.math.atan2(-b.x[2], b.x[0]) - yaw + d.pi, d.tau) - d.pi;
    return (T{}).yaw(yaw + turn * amount);
}

fn moveMug(a: T, b: T, amount: f32, height: f32) T {
    var mug = turnToward(a, b, amount).scale(a.y[1] + (b.y[1] - a.y[1]) * amount);
    mug.p = mix(a.p, b.p, amount) + d.Y * s(height * @sin(amount * d.pi));
    return mug;
}

// The thumb and four fingers straddle the vertical handle.
fn grip(mug: T, home: T, root: V, away: V, release: f32) void {
    const retract = ease((release - 0.245) / 0.755);
    const size = @sqrt(d.dot(mug.x, mug.x));
    // Open the fingers before pulling the hand through the handle. The
    // shoulder retreats first, then the freed hand turns palm-down.
    const free = ease((release - 0.082) / 0.27);
    const clear = mug.move(shapes.grip + 0.34 * free, 0, 0).p + away * s(ease((release - 0.14) / 0.45));
    const pos = mix(clear, home.p, retract) + d.Y * s(0.22 * size * @sin(d.pi * retract));
    const axis = turnToward(mug, home, retract).x;
    const wrist = palm(pos, axis).roll(-d.pi * 0.5 * (1 - retract)).scale(size);
    const forearm = mix(near(1.56 * size, -1.07 * size, 0.38 * size), root, ease(release));
    hand(wrist, forearm, 1, .{ .curl = 1 - ease(release / 0.29) });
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

fn aimingWrist(resting: T, contact: V, across: V, edge: f32, shot: V, pose: hands.Pose, flick: hands.Flick) T {
    const power = flick.power;
    // Reach around the near edge when the selected pad is on our left.
    const over = @max(-edge, 0);
    const coil = -0.92 - 0.14 * power + 0.64 * over * over;
    const release = -0.64 + 0.16 * power;
    const aim = palm(contact, across).yaw(coil + (release - coil) * flick.snap);
    const turn = std.math.atan2(d.dot(aim.x, resting.z), d.dot(aim.x, resting.x));
    const tilt = (0.01 + 0.167 * power - 0.11 * over) * (1 - flick.snap);
    const roll = 0.14 + 0.18 * power - 0.31 * over + 0.14 * flick.follow;
    const reach = pose.point;
    var wrist = resting.yaw(-turn * reach).pitch(tilt * reach).roll(roll * reach);
    // Rotate about the finger pad, not the wrist. Curling the index must
    // never move the selected contact along the rim.
    wrist.p = contact + flick.stroke(shot) - wrist.dir(pose.fingertip());
    return wrist;
}

// Anchor the guide to the crest centre. A rim hit may be a full radius
// off-axis, but the left hand must stay clear of that entire circle.
fn guideWrist(resting: T, center: V, across: V, aim: V, reach: f32) T {
    const forward = d.cross(d.Y, across);
    const turn = std.math.atan2(d.dot(across, resting.z), d.dot(across, resting.x));
    // While the camera catches up with a reversal, keep the wrist within
    // its natural range. Once lined up, the index runs along the shot.
    const bearing = std.math.atan2(d.dot(aim, across), d.dot(aim, forward));
    const yaw = std.math.clamp(bearing, -0.60, 0.60);
    var wrist = resting.yaw((yaw - turn) * reach).pitch(-0.17 * reach).roll(0.20 * reach);
    const sight = center - across * s(0.56) - forward * s(0.115);
    const tip = comptime (hands.Pose{ .point = 1 }).fingertip() * v(-1, 1, 1);
    wrist.p = sight * v(1, 0, 1) + d.Y * s(0.219) - wrist.dir(tip);
    return wrist;
}

fn takeAim(g: *const r.Game) void {
    if (g.player != g.localPlayer()) return;
    const gesture = g.camera.gesture;
    const power = gesture.tension;
    const flick = hands.Flick.sample(power, if (g.phase == .rolling) g.time else 0);
    if (flick.withdraw == 1 or (g.phase == .rolling and gesture.reach == 0)) return;
    const contact = gesture.contact;
    const reach = ease(gesture.reach);
    const across = d.scene.right;
    // Only brace against our edge when the chair is within reach.
    const seat = r.seats[g.localPlayer()];
    const shift = (d.scene.eye - seat) * v(1, 0, 1);
    const away = ease((@sqrt(d.dot(shift, shift)) - 2.15) / 1.55) * (1 - reach);
    const withdraw = @max(away, ease((d.scene.eye[1] - 2.95) / 1.12));
    if (withdraw == 1) return;
    for (r.sides) |side| {
        const resting = rest(g, side);
        var wrist = resting;
        const root = mix(elbow(side), near(side * 1.26, -0.98, 0.28), reach);
        var pose = hands.Pose{};
        if (reach > 0) {
            if (side > 0) {
                pose = flick.pose(reach);
                const edge = d.dot(d.norm((contact - gesture.center) * v(1, 0, 1)), across);
                wrist = aimingWrist(resting, contact, across, edge, g.shotVelocity, pose, flick);
            } else {
                pose = .{ .point = reach };
                wrist = guideWrist(resting, gesture.center, across, gesture.aim, reach);
            }
            // Approach and cancel on the same arc, outside the crest.
            const lift = @sin(reach * d.pi);
            wrist.p = mix(resting.p, wrist.p, reach) + (d.Y * s(0.29) + across * s(0.12 * side)) * s(lift);
        }
        // Retract in view space so reversals still clear the shot.
        wrist.p = mix(wrist.p, near(side * 1.12, -1.12, 0.87), @max(withdraw, flick.withdraw));
        hand(wrist, root, side, pose);
    }
}

test "scene left index sights along the shot and stays outside the rim from every seat" {
    for (0..r.maxPlayers) |seat| {
        const g = r.Game{ .role = @intCast(seat + 1) };
        const forward = journey.inward(seat);
        const across = d.cross(forward, d.Y);
        const center = r.spawn(0, seat);
        for ([_]f32{ -0.52, 0, 0.52 }) |yaw| {
            const aim = palm(center, across).yaw(yaw).z;
            const guide = guideWrist(rest(&g, -1), center, across, aim, 1);
            const tip = guide.at((hands.Pose{ .point = 1 }).fingertip() * v(-1, 1, 1));
            const knuckle = guide.at(v(0.127, 0, 0.153));
            try std.testing.expect(d.dot(d.norm(tip - knuckle), aim) > 0.995);
            try std.testing.expect(d.dot(center - tip, across) > r.radius + 0.1);
        }
    }
}

test "scene holds the selected pad through the pull and flicks farther and faster with power" {
    const expect = std.testing.expect;
    for (0..r.maxPlayers) |seat| {
        const g = r.Game{ .role = @intCast(seat + 1) };
        const forward = journey.inward(seat);
        const across = d.cross(forward, d.Y);
        const resting = rest(&g, 1);
        const hit = r.spawn(0, seat) + d.norm(across - forward) * s(r.radius);
        var lastCurl: f32 = 1;
        var lastSpeed: f32 = 0;
        var lastTravel: f32 = 0;
        for ([_]f32{ 0.04, 0.2, 0.55, 1 }) |power| {
            const held = hands.Flick.sample(power, 0);
            const pose = held.pose(1);
            const velocity = forward * s(r.launchSpeed(power));
            const palmAt = aimingWrist(resting, hit, across, 0.707, velocity, pose, held);
            const errorAt = palmAt.at(pose.fingertip()) - hit;
            try expect(d.dot(errorAt, errorAt) < 1e-10);
            try expect(pose.fingertip()[2] < lastCurl);
            lastCurl = pose.fingertip()[2];
            const spring = hands.Flick.sample(power, 1.0 / 30.0);
            const open = spring.pose(1);
            try expect(open.fingertip()[2] > lastCurl and spring.snap > lastSpeed);
            lastSpeed = spring.snap;
            const released = aimingWrist(resting, hit, across, 0.707, velocity, open, spring);
            const travel = released.at(open.fingertip()) - hit;
            try expect(travel[1] > 0 and d.dot(forward, travel) > lastTravel);
            lastTravel = d.dot(forward, travel);
            try expect(spring.withdraw == 0 and hands.Flick.sample(power, 0.16).withdraw == 1);
        }
    }
}

// Grip the actual hilt as it leaves the belt. When the fingers open the
// blade keeps its own arc while the wrist withdraws towards our table edge.
fn plantSword(g: *const r.Game) void {
    const st = @import("staging.zig");
    const t = g.time;
    const id = g.localPlayer();
    const pose = st.swordHand(g, id, @max(st.drawStart, @min(t, st.letGo))).?;
    const space = r.stage(g);
    const home = rest(g, 1);
    const hold = ease(t / st.drawStart) * (1 - ease((t - st.letGo) / 0.48));
    const opening = ease((t - st.letGo) / 0.125);
    const axis = d.norm(v(d.dot(space.x, pose.x), d.dot(space.y, pose.x), d.dot(space.z, pose.x)));
    const right = d.cross(journey.inward(id), d.Y);
    const away = d.norm(d.cross(axis, right));
    const outward = d.cross(axis, away);
    var target = T{ .p = r.boardPoint(g, pose.p), .x = axis, .y = outward, .z = away };
    target.p += (right * s(0.57) + d.Y * s(0.16)) * s(opening);
    // Our first-person palm uses a reflected basis. Interpolate before
    // reflecting so orthonormalisation keeps the fingers on the grip.
    target.z = -target.z;
    var start = home;
    start.z = -start.z;
    var wrist = @import("rig.zig").blend(start, target, hold);
    wrist.z = -wrist.z;
    wrist.p += d.Y * s(0.32 * @sin(d.pi * hold));
    hand(wrist, elbow(1) + right * s(1.65 * hold), 1, .{ .curl = hold * (1 - opening) });
    hand(rest(g, -1), elbow(-1), -1, .{});
}

fn drinkInHall(g: *const r.Game) void {
    const a = g.inn;
    const atBar = a.seat == null;
    const landing = bar.handoff(if (atBar) a.sit else 0);
    if (!a.hasAle and (!atBar or a.sit == 0)) {
        m.mug(landing);
        return;
    }
    const right = d.scene.right;
    const yaw = std.math.atan2(-right[2], right[0]) - 0.24;
    const step = @sin(a.gait) * a.stride;
    // Keep the liquid upright and the wrist below the horizon on a look up.
    var travel = (T{ .p = d.scene.eye + right * s(1.086 + step * 0.032) +
        d.cross(d.Y, right) * s(1.82) - d.Y * s(1.04 + 0.046 * step) }).yaw(yaw);
    if (!atBar) travel = moveMug(travel, carrying(g, 1), ease(a.sit), 0);
    const mug = if (atBar and a.hasAle) moveMug(landing, travel, ease(1 - a.sit), 0.18) else if (a.hasAle) travel else landing;
    m.movingMug(mug, right * s(step * 0.25));
    const curl = if (a.hasAle) 1 else ease((a.sit - 0.53) / 0.46);
    const handle = mug.move(shapes.grip, 0, 0);
    var wrist = palm(handle.p, handle.x).roll(-d.pi * 0.5);
    if (!a.hasAle) {
        wrist.p = mix(near(1.07, -1.52, 0.785), handle.p, ease(a.sit / 0.84));
        wrist.p += right * s(0.236 * @sin(d.pi * a.sit));
    }
    hand(wrist, near(1.56, -1.07, 0.38), 1, .{ .curl = curl });
    if (atBar and a.sit > 0) barHand(-1, 1 - a.sit, barPalm(-1).move(-0.74, 0, 0));
}

pub fn draw(g: *const r.Game) void {
    switch (g.phase) {
        .opening => {
            pushDoor(g);
            walkingHands(g, ease((r.openSeconds - g.time) / 0.63));
        },
        .welcome, .choose => {
            drinkInHall(g);
            walkingHands(g, ease(g.inn.sit / 0.25));
        },
        .walk => seatDrink(g, g.time),
        .setting => plantSword(g),
        .wait, .arrive => for (r.sides) |side| hand(rest(g, side), elbow(side), side, .{}),
        .aim, .rolling => takeAim(g),

        .settle, .finish, .returning => {},
    }
}

test "scene carried tankard clears the wood on the approach from every seat" {
    var g = r.Game{ .phase = .walk };
    var frame = d.Frame{ .vertices = undefined, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    defer d.scene = .{};
    for (0..r.maxPlayers) |id| {
        g.role = @intCast(id + 1);
        for (0..2) |map| {
            g.table = @intCast(map);
            for (0..50) |tick| {
                g.time = d.fl(tick) * r.placeTime / 49;
                @import("camera.zig").update(&g, &frame, 1.0 / 30.0);
                const size = 1 + (inverseScale(&g) - 1) * ease(1 - g.time / r.placeTime);
                const pose = moveMug(carrying(&g, size), r.cupAnchor(map, id), ease(1 + (g.time - r.placeTime) / 0.77), 0.172);
                try std.testing.expect(pose.p[1] >= shapes.cupBase * pose.y[1] - 0.001);
            }
        }
    }
}
