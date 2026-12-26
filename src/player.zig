// The knight lives in room space. Only the gestures over the board use its scale.
const std = @import("std");
const d = @import("draw.zig");
const m = @import("models.zig");
const r = @import("rules.zig");
const shapes = @import("shapes.zig");
const hands = @import("hands.zig");
const avatar = @import("avatar.zig");
const hand = hands.hand;
const journey = @import("journey.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const mix = d.mix;
const ease = d.ease;
const counter = @import("bar.zig").drink(0);

fn palm(p: V, right: V) T {
    return .{ .p = p, .x = right, .z = d.cross(d.Y, right) };
}
fn near(x: f32, y: f32, z: f32) V {
    return d.scene.eye + d.scene.right * s(x) + d.scene.up * s(y) + d.scene.front * s(z);
}

fn pushDoor(g: *const r.Game) ?Swing {
    const reach = ease((g.time - 0.63) / 0.59) - ease((g.time - 1.85) / 0.50);
    if (reach == 0) return null;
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
    const restArm = swing(g, 1, 0);
    wrist.p = mix(restArm.wrist.p, target, reach) + panel.z * s(0.21 * arc);
    const bend = mix(restArm.root, near(1.13 + 0.15 * arc, -1.31 + 0.17 * reach, 0.29), reach);
    return .{ .wrist = wrist, .root = bend, .flat = true };
}

const Swing = struct {
    wrist: T,
    root: V,
    curl: f32 = 0,
    flat: bool = false,
};

// The shoulder turns with the torso. Changing the camera pitch only changes
// which part of the hanging arm is visible. The wrist lags behind the elbow.
fn swing(g: *const r.Game, side: f32, settle: f32) Swing {
    const body = palm(d.scene.eye, d.scene.right);
    const beat = side * g.inn.stride * g.inn.strideAxis[2] * (1 - settle);
    const step = beat * @sin(g.inn.gait);
    const trail = beat * @sin(g.inn.gait - 0.36);
    const rise = @max(0, trail);
    const breath = 0.017 * @sin(g.clock * 2.1);
    // Tuck both arms beside the lap while sitting down. On the way back to
    // the aisle the same arc runs in reverse.
    const frame = body.move(side * (0.96 - 0.24 * settle), breath, 0.53 * settle);
    const root = frame.move(side * (0.09 + 0.23 * settle), -1.62 + 0.09 * step, -0.41 + 0.34 * step);
    const wrist = frame.move(side * (0.09 + 0.07 * rise), -2.44 + 0.24 * rise * rise + 0.08 * trail * trail + 0.52 * settle, -0.09 + 0.74 * trail)
        .yaw(-side * (0.12 + 0.08 * rise)).pitch(1.27 - 0.48 * trail - 1.31 * settle).roll(-side * (1.24 - 0.18 * rise - 0.98 * settle));
    return .{ .wrist = wrist, .root = root.p, .curl = 0.14 - 0.045 * trail };
}

fn walkingHands(g: *const r.Game, settle: f32) void {
    const pushing = if (g.phase == .opening) pushDoor(g) else null;
    var elbows: [2]V = undefined;
    for (r.sides, 0..) |side, i| {
        const arm = if (side > 0 and pushing != null) pushing.? else swing(g, side, settle);
        hand(arm.wrist, arm.root, side, .{ .curl = arm.curl, .flat = arm.flat });
        elbows[i] = arm.root;
    }
    avatar.draw(g, settle, elbows);
}

pub fn atTable(g: *const r.Game) void {
    if (g.phase != .returning) return avatar.draw(g, 1, null);
    const sit = 1 - journey.returnStand(g);
    if (!journey.returnSeated(g)) return avatar.draw(g, sit, null);
    // Once the view has reached the seat, bring in the standing hands
    // smoothly along the same rise curve.
    walkingHands(g, sit);
}

// Leave room for the keeper to slide the tankard between the hands. Two
// small taps on the oak acknowledge the pour without moving the handle.
fn counterPalm(side: f32, time: f32, lower: f32) T {
    const at = r.bar.at(if (side < 0) v(-0.22, 0.413, 1.01) else v(1.87, 0.413, 0.89));
    const wrist = palm(at, r.bar.x).yaw(if (side < 0) -0.16 else -0.09);
    if (side < 0) return wrist;
    const first = ease((time - 2.10) / 0.13) - ease((time - 2.23) / 0.10);
    const second = ease((time - 2.35) / 0.11) - ease((time - 2.46) / 0.10);
    const lift = (first + 0.67 * second) * (1 - lower);
    return wrist.move(0, 0.058 * lift, 0).pitch(-0.14 * lift);
}

fn barHand(side: f32, secondsLeft: f32, target: T) V {
    const reach = ease(1 - secondsLeft);
    var wrist = target;
    wrist.p = mix(near(side * 1.18, -1.56, 0.48), target.p, reach) + d.Y * s(0.18 * @sin(reach * d.pi));
    wrist = wrist.pitch(0.32 * (1 - reach));
    const root = near(side * 1.42, -1.78, 0.35);
    hand(wrist, root, side, .{ .curl = 0.28 + 0.18 * (1 - reach) });
    return root;
}

fn lessonHands(g: *const r.Game) void {
    // The actors own the same mug from the instant the keeper picks it up.
    if (g.lesson.step == .entrance) m.tankard(counter, 0);
    if (g.inn.sit == 0 or g.inn.seat != null) {
        walkingHands(g, ease(g.inn.sit));
        return;
    }
    const time = if (g.camera.lastLine) |line| line.time else 0;
    const lower = if (g.lesson.step == .table) ease(g.lesson.time / 0.16) else 0;
    var elbows: [2]V = undefined;
    for (r.sides, 0..) |side, i| elbows[i] = barHand(side, 1 - g.inn.sit, counterPalm(side, time, lower));
    avatar.draw(g, ease(g.inn.sit), elbows);
}

fn rest(g: *const r.Game, side: f32) T {
    const i = g.localPlayer();
    const inward = journey.inward(i);
    const across = d.cross(inward, d.Y);
    // Anchor each glove on the near rail for every seat and layout.
    const pivot = -inward * s(r.halfL + 0.02) + across * s(1.14 * side) + d.Y * s(0.122);
    return palm(pivot, across).yaw(-side * 0.46);
}
fn elbow(side: f32) V {
    // Always terminate outside the lower frustum, even at the widest phone
    // aspect or while looking across the table towards an arriving player.
    return near(side * 1.53, -2.08, 0.72);
}

// The left hand finds the rail first. Both hands finish in exactly the
// same pose as the wait and arrival phases, independent of seat rotation.
fn tableHands(g: *const r.Game, progress: f32) void {
    for (r.sides) |side| {
        const reach = ease(if (side < 0) progress / 0.86 else (progress - 0.14) / 0.86);
        if (reach == 0) continue;
        var wrist = rest(g, side);
        const arc = @sin(d.pi * reach);
        wrist.p = mix(near(side * 1.45, -1.81, 0.47), wrist.p, reach) + d.Y * s(0.27 * arc);
        wrist = wrist.pitch(0.46 * (1 - reach)).roll(-0.29 * side * (1 - reach));
        hand(wrist, elbow(side), side, .{ .curl = 0.21 * (1 - reach) });
    }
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

fn takeAim(g: *const r.Game, tuck: f32) void {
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
    const withdraw = @max(tuck, away, ease((d.scene.eye[1] - 2.95) / 1.12));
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

fn farewell(g: *const r.Game) void {
    const line = g.camera.lastLine orelse return;
    const t = line.time;
    const lower = if (g.lesson.step == .choice) ease(g.lesson.time / 0.28) else 0;
    takeAim(g, @max(lower, ease(t / 0.46)));
    // A short open-handed salute before the server cuts in. Keep the
    // fingertips low on the right, clear of the keeper and the subtitle.
    const wave = (ease((t - 1.16) / 0.43) - ease((t - 1.88) / 0.49)) * (1 - lower);
    if (wave == 0) return;
    const at = near(1.12 - 0.13 * wave, -1.76 + 1.03 * wave, 1.71 + 0.25 * wave);
    const wrist = palm(at, d.scene.right).yaw(-0.26).pitch(-0.81 * wave);
    hand(wrist, elbow(1), 1, .{ .flat = true });
}

pub fn draw(g: *const r.Game) void {
    switch (g.phase) {
        .opening => walkingHands(g, 0),
        .welcome, .choose => {
            if (g.lesson.step == .entrance or g.lesson.step == .bar or g.lesson.step == .table) return lessonHands(g);
            walkingHands(g, ease(g.inn.sit));
        },
        .walk => tableHands(g, g.time / r.walkSeconds),
        .setting => {
            if (g.lesson.onBoard()) return takeAim(g, 0);
            plantSword(g);
        },
        .wait, .arrive => tableHands(g, 1),
        .aim, .rolling => takeAim(g, 0),
        .returning => {
            const progress = g.time / r.returnSeconds;
            const reach = switch (g.leftFrom) {
                .walk => g.leftAt / r.walkSeconds,
                .wait, .arrive => 1,
                else => 0,
            };
            tableHands(g, reach * (1 - ease(progress / 0.34)));
        },
        .settle => {
            if (g.lesson.step == .ending or g.lesson.step == .choice) return farewell(g);
            if (g.lesson.onBoard()) takeAim(g, 1 - ease((g.lesson.beatTime - 0.28) / 0.58));
        },
        .finish => {},
    }
}

test "scene hands clear the moving tankard and the salute does not repeat during choices" {
    const camera = @import("camera.zig");
    const expect = std.testing.expect;
    const vertices = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(vertices);
    defer d.scene = .{};
    var frame = d.Frame{ .vertices = vertices.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    var g = r.Game{ .phase = .welcome, .inn = .{ .sit = 1, .mode = .gift }, .lesson = .{ .step = .bar } };
    for (0..55) |i| {
        g.lesson.time = d.fl(i) * 0.05;
        camera.update(&g, &frame, 0);
        draw(&g);
        try expect(frame.count > 0 and frame.failure == null);
        const mug = @import("bar.zig").drink(g.lesson.time);
        for (vertices[0..frame.count]) |vertex| {
            const pos: V = vertex.p;
            const delta = pos - mug.p;
            if (@abs(delta[1]) > shapes.cupBase) continue;
            const x = d.dot(delta, mug.x);
            const z = d.dot(delta, mug.z);
            try expect(x * x + z * z > shapes.cupRadius * shapes.cupRadius);
            try expect(x < 0 or x > shapes.grip + 0.06 or @abs(z) > 0.065);
        }
    }
    g.lesson = .{ .step = .ending, .time = 1.7 };
    g.enter(.settle);
    camera.update(&g, &frame, 0);
    draw(&g);
    var fingertips = false;
    for (vertices[0..frame.count]) |vertex| {
        const p = d.project(vertex.p);
        if (p.x > 700 and p.x < 1150 and p.y > 366 and p.y < 594) fingertips = true;
    }
    try expect(fingertips);
    g.lesson = .{ .step = .choice };
    for ([_]f32{ 0, 0.31, 1.7 }) |time| {
        g.lesson.time = time;
        camera.update(&g, &frame, 0);
        draw(&g);
        try expect((frame.count > 0) == (time == 0));
    }
}

test "scene walking clears the horizon and swinging hands stay low beside the body" {
    const expect = std.testing.expect;
    const vertices = try std.testing.allocator.alloc(d.Vertex, d.vertexLimit);
    defer std.testing.allocator.free(vertices);
    defer d.scene = .{};
    var frame = d.Frame{ .vertices = vertices.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    var g = r.Game{ .phase = .welcome };
    for ([_]f32{ -0.69, 0, 0.92, @import("inn.zig").lookDown }) |pitch| {
        g.inn.pitch = pitch;
        for ([_]f32{ 0, 1, -1 }) |leading| {
            g.inn.stride = @abs(leading);
            g.inn.gait = 0.36 + leading * d.pi / 2;
            journey.enter(&g).show(&g, &frame);
            draw(&g);
            try expect(frame.failure == null);
            var visible = false;
            for (vertices[0..frame.count]) |vertex| {
                if (!d.visible(vertex.p)) continue;
                const at = d.project(vertex.p);
                if (at.y >= d.viewport.height or at.x < 0 or at.x >= d.viewport.width) continue;
                visible = true;
                try expect(at.y > d.viewport.height * 0.30);
            }
            try expect(visible == (pitch > 0));
            const right = swing(&g, 1, 0).wrist;
            const left = swing(&g, -1, 0).wrist;
            if (leading != 0) {
                try expect(d.dot(right.p - left.p, d.cross(d.Y, d.scene.right)) * leading > 1);
            }
        }
    }
}

test "scene walking wrists stay level on head motion and rejoin the aisle from every chair" {
    const expect = std.testing.expect;
    var frame = d.Frame{ .vertices = undefined, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    defer d.scene = .{};
    var g = r.Game{ .phase = .welcome };
    const aisle = journey.enter(&g);
    for (r.sides) |side| {
        aisle.show(&g, &frame);
        const home = swing(&g, side, 0);
        for ([_]f32{ -0.69, 0.92 }) |pitch| {
            var glance = aisle;
            glance.pitch = pitch;
            glance.show(&g, &frame);
            const arm = swing(&g, side, 0);
            try std.testing.expectEqual(home, arm);
        }
        for (@import("inn.zig").desks) |desk| for (desk.chairs()) |seat| {
            g.phase = .returning;
            g.time = r.returnSeconds;
            g.inn.mode = seat.mode;
            g.inn.seat = seat;
            g.inn.sit = 1;
            journey.leave(&g, aisle).show(&g, &frame);
            _ = d.enterRoom(r.stage(&g));
            const arm = swing(&g, side, 0);
            const delta = arm.wrist.p - home.wrist.p;
            try expect(d.dot(delta, delta) < 1e-9);
            g.phase = .welcome;
            g.inn = g.inn.standing();
        };
    }
}
