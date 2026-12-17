// The Argent Hart inn. +Z faces the table. All poses share a floor-space rig.
const art = @import("art.zig");
const rig = @import("rig.zig");
const Flick = @import("hands.zig").Flick;
const d = @import("draw.zig");
const m = @import("models.zig");
const r = @import("rules.zig");
const table = @import("table.zig");
const inn = @import("inn.zig");
const staging = @import("staging.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const fl = d.fl;
const box = d.box;
const rect = d.rect;
const cyl = d.cyl;
const tube = d.tube;
const black = 0x141726;
const gold = 0xdba55c;
const umber = 0x522f2a;
pub const plates = [_]u32{ 0x62758d, 0x748399, 0x4c6285, 0x877654 };
const cloaks = [_]u32{ 0x156767, 0xac3422, 0x4c4291, 0xb16b17 };
const hipHeight = 1.957;
const hipDrop = hipHeight - (@import("hall.zig").stoolHeight * inn.stoolScale + 0.28);

// Orient a tapered link along two animated joints, retaining the local +X axis.
fn link(base: T, lower: V, upper: V) T {
    const y = d.norm(upper - lower);
    const z = d.norm(d.cross(d.X, y));
    return .{ .p = base.at((lower + upper) * s(0.5)), .x = base.dir(d.cross(y, z)), .y = base.dir(y), .z = base.dir(z) };
}
fn length(a: V) f32 {
    return @sqrt(d.dot(a, a));
}

// The imported sleeves, greaves and vambraces span [-.5, .5] along Y.
// Stretch each piece between its animated joint positions.
pub fn limb(base: T, a: V, b: V) T {
    var t = link(base, a, b);
    t.y *= s(length(b - a));
    return t;
}

fn legs(base: T, hip: V, gait: f32, sit: f32, steel: u32) void {
    for (r.sides) |side| {
        const stride = gait * side;
        const ankle = v(side * 0.39, 0.1855 + 0.13 * @max(stride, 0), 1.13 * sit + 0.59 * stride);
        const thigh = hip + v(side * 0.33, 0, 0);
        const knee = v(side * (0.312 + 0.083 * sit), (hip[1] + ankle[1]) * 0.5 + 0.52 * sit + 0.1 * @max(0, stride), 0.135 + 1.02 * sit + 0.32 * stride);
        tube(link(base, knee, thigh), 0.23, 0.287, length(knee - thigh), 8, umber, .leather);
        art.tinted(limb(base, ankle, knee), .knight_greave, steel);
        const cap = base.move(knee[0], knee[1], knee[2]).pitch(-0.3 * sit);
        cyl(cap, 0.255, 0.312, 8, steel, .metal);
        box(cap.move(0, 0, 0.229).roll(d.pi / 4), 0.204, 0.204, 0.062, gold, .brass);
        const boot = base.move(ankle[0], ankle[1], ankle[2]).yaw(side * 0.12);
        art.tinted(boot, .knight_boot, steel);
    }
}

fn helm(t: T, id: usize, time: f32, recoil: f32) void {
    art.tinted(t, .knight_helm, plates[id]);
    if (recoil < 0.56 and @mod(time + fl(id), 5.73) >= 0.105) art.tinted(t, .knight_eyes, if (id == 2) 0x84ddff else 0xffb33e);
    const color = r.colors[id];
    switch (id) {
        0 => art.tinted(t, .hart_antlers, color),
        1 => art.tinted(t.roll(0.042 * @sin(time * 2)), .falcon_crest, color),
        2 => art.tinted(t, .raven_wings, color),
        3 => art.tinted(t, .wolf_crown, color),
        else => unreachable,
    }
}

fn mantle(body: T, id: usize, gait: f32, sit: f32, time: f32) void {
    // Pin the collar behind the neck. Folds shorten when the cloth rests on the seat.
    const y = 1.254;
    const h = 1.863 - 0.453 * sit;
    const cloth = cloaks[id];
    for (0..7) |i| {
        const k = fl(i) - 3;
        const fold = body.move(k * 0.214, y, -0.473 + 0.106 * sit + 0.023 * @abs(k)).roll(0.084 * k * (1 - sit)).pitch(0.105 - 0.045 * sit + gait * k * 0.026 + 0.018 * @sin(time * 2 + k * 0.8));
        const hem = h - 0.073 * @abs(k);
        rect(fold, 0, -hem * 0.5, -0.019, 0.31, hem, 0.112, cloth, .cloth);
        rect(fold, 0, -hem * 0.5, -0.088, 0.121, hem, 0.076, if (i % 2 == 0) cloth else 0x301c38, .cloth);
        rect(fold, 0, -hem + 0.064, -0.105, 0.245, 0.055, 0.056, gold, .brass);
    }
}

pub fn cuirass(t: T, id: usize, sit: f32) void {
    art.tinted(t, .knight_cuirass, plates[id]);
    art.tinted(t, .knight_tabard, cloaks[id]);
    m.badge(t.move(0, 0.868, 0.703).pitch(d.pi / 2 + 0.156), id, 0.055, 0xffe4a7);
    for (r.sides) |side| {
        const skirt = t.move(side * 0.563, 0.091 + 0.308 * sit, 0).roll(0.283 * side);
        art.tinted(skirt, .knight_tasset, plates[id]);
    }
}

const Digit = struct { base: T, tip: T };

fn digit(t: T, side: f32, i: usize, point: f32, grip: f32, bend: f32) Digit {
    const k = fl(i);
    const extend = if (i == 0) point else 0;
    const curl = 0.54 + 0.046 * k + 0.275 * point - 0.811 * extend + grip * 0.54;
    const arch = bend * extend;
    // The distant glove has two links. Fold the index onto the thumb
    // without lengthening it until the finger starts to snap open.
    const fan = if (side < 0 and i > 0) point else 0;
    const base = t.move(side * (k - 1.5) * 0.115, 0.052, 0.191)
        .yaw(-0.19 * (k - 1) * fan)
        .pitch(curl - 0.53 * arch - (1.42 + 0.18 * k) * fan);
    var tip = base.move(0, 0, 0.103).pitch(0.376 + 0.22 * curl - 0.343 * extend + grip * 0.67 + 2.56 * arch - 0.34 * fan);
    const span = (0.17 - 0.011 * k + 0.173 * (extend - arch)) / 0.17;
    tip = tip.move(0, 0, 0.05 * (1 - span));
    tip.z *= s(span);
    return .{ .base = base, .tip = tip };
}

// The miniature has only 0.13 room units of exposed grip. Place the index
// and thumb on opposite sides of the shaft; fold the rest into the palm.
fn swordPalm(shaft: T) T {
    return shaft.move(-0.178, 0.094, -0.225);
}
fn pinchedIndex(t: T) Digit {
    const knuckle = t.move(0.173, 0.052, 0.191).pitch(0.544);
    return .{ .base = knuckle, .tip = knuckle.move(0, 0, 0.103).pitch(0.616) };
}
fn pinchedThumb(t: T) T {
    return t.move(0.205, -0.11, 0.111).yaw(-0.195).pitch(0.49);
}

fn flickThumb(t: T) T {
    return t.move(0.216, -0.091, 0.109).yaw(-0.19);
}

fn gauntlet(t: T, id: usize, side: f32, point: f32, grip: f32, bend: f32, pinch: f32) void {
    const steel = plates[id];
    art.tinted(t, .knight_glove, steel);
    var thumb = t.move(-side * 0.228, -0.011, 0.092).yaw(-side * 0.365);
    if (side < 0 and point > 0) thumb = rig.blend(thumb, flickThumb(t), point * bend);
    if (pinch > 0) thumb = rig.blend(thumb, pinchedThumb(t), pinch);
    art.tinted(thumb, .knight_thumb, steel);
    for (0..4) |i| {
        var finger = digit(t, side, i, point, grip + pinch, bend);
        if (pinch > 0 and i == 0) {
            const held = pinchedIndex(t);
            finger.base = rig.blend(finger.base, held.base, pinch);
            finger.tip = rig.blend(finger.tip, held.tip, pinch);
        }
        art.tinted(finger.base, .knight_digit, steel);
        art.tinted(finger.tip, .knight_tip, steel);
    }
}
const Motion = struct {
    gait: f32,
    sit: f32,
    gaze: f32,
    windup: f32,
    release: f32,
    charge: f32,
    coil: f32,
    push: V,
    legs: f32,
    finger: V,
    lean: f32 = 0,
    tilt: f32 = 0,
    nod: f32 = 0,
    recoil: f32 = 0,
    lift: f32 = 0,
    sword: T = .{},
    pinch: f32 = 0,
    play: f32 = 0,
};
pub fn localPoint(base: T, p: V) V {
    const a = p - base.p;
    return v(d.dot(a, base.x), d.dot(a, base.y), d.dot(a, base.z));
}
fn arm(base: T, body: T, id: usize, side: f32, a: Motion) void {
    const steel = plates[id];
    // +Z faces the table in seat space, so the right arm is at -X.
    const point = if (side < 0) a.windup else 0;
    const guide = if (side > 0) a.windup else 0;
    const reach = if (side < 0) a.release else 0;
    const socket = body.move(side * 0.949, 1.204, 0.016);
    const pads = socket.roll(side * (0.18 + 0.106 * a.sit));
    art.tinted(pads, .knight_pauldron, steel);
    // Bend the forearm to meet the edge. Table props keep the full playing surface.
    const shoulder = localPoint(base, socket.p);
    const stride = side * a.gait;
    const standingElbow = v(side * 0.865, 2.327, -0.46 * stride);
    const restElbow = v(side * 1.084, 2.32, 0.452);
    var elbow = d.mix(standingElbow, restElbow, a.sit) + v(-side * 0.368, 0.487, 0.486) * s(point);
    // At the result only, the victor draws a fist back towards their chest.
    const cheer = if (side < 0) a.lift else 0;
    const idle = v(side * 0.813, 2.649, inn.stoolGap - 0.148) + v(0.218, 0.537, -0.132) * s(cheer);
    const direction = d.norm((a.finger - v(side * 0.68, 0, 0.69)) * v(1, 0, 1));
    // Work backwards from the extended index finger. Curl the wrist under
    // tension without sliding the fingertip across the crest.
    const angle = 0.338 + 0.221 * a.charge - 0.126 * reach;
    const aim = T{ .x = d.cross(d.Y, direction), .z = direction };
    const roll = -0.44 * point;
    const index = digit(aim.pitch(angle).roll(roll), side, 0, 1, 0, a.coil);
    const tip = index.tip.move(0, 0, 0.134).p;
    const contact = a.finger - tip;
    const distant = d.ease(@max(length(contact - shoulder) - 1.95, @abs(a.finger[0]) - 1.37) / 0.41);
    // Beyond arm's reach, point at the crest instead of stretching to it.
    const indicate = idle + v(-side * 0.625, 0.479, 0) + direction * v(0.108, 0, 0.686);
    const swing = v(side * 1.034, 1.664, 0.29 - 0.831 * stride);
    var hand = d.mix(swing, idle, a.sit) + v(0, 0.504 * @sin(a.sit * d.pi), 0);
    hand = d.mix(hand, d.mix(contact, indicate, distant), point) + v(0, 0.225, -0.169) * s(@sin(point * d.pi));
    hand += (a.push * s(0.045 + 0.20 * a.charge) + v(0, 0.06 + 0.08 * a.charge, 0)) * s(reach);
    elbow = d.mix(elbow, (shoulder + hand) * s(0.5) + v(side * 0.218, 0.124, -0.07), point * (1 - distant));
    var forward = d.norm(d.mix(base.yaw(-side * 0.276).z, base.dir(direction), point));
    if (guide > 0) {
        // Sight from the rail, even when the crest is out of reach.
        const sight = d.norm(v(a.push[0], 0, @max(0.48, a.push[2])));
        hand += v(-0.09, 0.146, 0.175) * s(guide);
        forward = d.norm(d.mix(forward, base.dir(sight), guide));
    }
    if (side < 0 and a.play > 0) {
        const aim_at = a.finger - v(0, -0.16, 0.39);
        const delta = aim_at - shoulder;
        const target = shoulder + delta * s(@min(1, 1.92 / @max(0.001, length(delta))));
        hand = d.mix(hand, target, a.play);
        elbow = d.mix(elbow, (shoulder + hand) * s(0.5) + v(-0.37, 0.02, -0.13), a.play);
        forward = d.norm(d.mix(forward, base.dir(d.norm(v(a.finger[0] - hand[0], 0, @max(0.24, a.finger[2] - hand[2])))), a.play));
    }
    const pinch = if (side < 0) a.pinch else 0;
    if (pinch > 0) {
        hand = d.mix(hand, localPoint(base, a.sword.p), pinch);
        // Bend outwards as the blade comes level with the shoulder.
        const span = hand - shoulder;
        const unit = d.norm(span);
        const pole = v(-0.72, -0.56, -0.55);
        const outward = d.norm(pole - unit * s(d.dot(unit, pole)));
        const bend = @sqrt(@max(0, 0.76 * 0.76 - d.dot(span, span) * 0.25));
        elbow = d.mix(elbow, (shoulder + hand) * s(0.5) + outward * s(bend), pinch);
    }
    art.draw(limb(base, elbow, shoulder), .knight_arm);
    const joint = base.move(elbow[0], elbow[1], elbow[2]).roll(d.pi / 2);
    cyl(joint, 0.25, 0.517, 8, black, .metal);
    cyl(joint.move(0, -side * 0.261, 0), 0.137, 0.043, 8, gold, .brass);
    art.tinted(limb(base, hand, elbow), .knight_bracer, steel);
    const palm = T{ .p = base.at(hand), .x = d.cross(d.Y, forward), .y = base.y, .z = forward };
    const bend = 1.1 * (1 - a.sit) + angle * point - 0.74 * cheer;
    var pose = palm.pitch(bend + (if (side < 0) 0.31 * a.play else 0)).roll(roll);
    if (pinch > 0) pose = rig.blend(pose, a.sword, pinch);
    gauntlet(pose, id, side, a.windup, cheer, if (side < 0) a.coil else 0, pinch);
}

fn figure(base: T, id: usize, time: f32, a: Motion) void {
    // Offset the six-second breathing and glance tracks between guests.
    const clock = time + fl(id) * 1.37;
    const hip = v(0, hipHeight - hipDrop * a.sit - 0.047 * @abs(a.gait), 0);
    const lean = 0.067 * a.sit + 0.28 * a.sit * (1 - a.sit) + 0.234 * a.windup + 0.067 * a.release + a.lean;
    const twist = 0.162 * a.gait - 0.285 * a.windup * a.gaze;
    const stance = base.move(hip[0], hip[1], hip[2] - 0.217 * a.windup).yaw(twist).pitch(lean).roll(a.tilt);
    const body = rig.compose(stance, rig.motion(.knight_breath, clock));
    legs(base, hip, a.gait, a.legs, plates[id]);
    mantle(body, id, a.gait, a.sit, time);
    cuirass(body, id, a.sit);
    for (r.sides) |side| arm(base, body, id, side, a);
    const nod = 0.148 * a.sit + 0.024 * a.windup - 0.104 * a.release;
    const head = body.move(0, 2.106, 0.051).yaw(a.gaze).pitch(nod + a.nod);
    helm(rig.compose(head, rig.motion(.knight_look, clock)), id, time, a.recoil);
}

// A descending band of light reveals the real geometry, including the
// moving gauntlets and the ornament on the belt.
fn materialize(first: u32, base: T, id: usize, age: f32) void {
    const glow = r.colors[id];
    const reveal = d.ease(age / 0.39);
    const height = 5.87 - 6.22 * reveal;
    for (d.scene.out.vertices[first..d.scene.out.count]) |*vertex| {
        const delta = height - (vertex.p[1] - base.p[1]);
        if (delta < -0.29) continue;
        vertex.kind = fl(@backingInt(d.Mat.lit));
        vertex.rgba = if (delta > 0.19) d.packedColor(glow, 47) else if (delta > -0.04) d.packedColor(glow, 213) else d.packedColor(0xfff0bb, 242);
    }
    for (0..18) |j| {
        const arc = base.yaw(fl(j) * 2.4 + 0.95 * reveal);
        const y = height + 0.83 * d.rand(j) - 0.31;
        if (y < 0) continue;
        const size = (0.024 + d.rand(j + 19) * 0.061) * (1 - reveal);
        box(arc.move(0.67 + 0.76 * d.rand(j + 37), y, 0), size, size * 1.6, size, if (j % 3 == 0) 0xfff0bb else glow, .lit);
    }
}

// Hold the contact fixed as the moving crest leaves the hand. The host's
// turn time starts at zero, irrespective of each client's time in the lobby.
pub const Windup = struct {
    contactPoint: V = d.zero,
    direction: V = d.zero,
    tension: f32 = 0,
    raise: f32 = 0,
};

// Read only the current round and the approved result. A reconnect can
// restore the pose, but does not start another gesture or a local timer.
fn confidence(g: *const r.Game, id: usize) f32 {
    if (g.net.paused) return 0;
    const phase = if (g.phase == .returning) g.leftFrom else g.phase;
    const elapsed = if (g.phase == .returning) g.leftAt else g.time;
    if (phase == .settle) {
        const age = elapsed - 0.08 * fl(id);
        const nod = d.ease(age / 0.34) * (1 - d.ease((age - 0.48) / 0.79));
        return if (g.gains[id] == 0) -0.42 * nod else nod * @min(0.69, fl(g.gains[id]) * 0.21);
    }
    if (phase != .finish or (g.net.matchID != 0 and !g.net.receivedReceipt)) return 0;
    if (g.riichi()) {
        if (g.forfeited(id)) return -1;
        var tied = false;
        for (g.mahjong.scores, 0..) |score, other| {
            if (id == other or g.forfeited(other)) continue;
            if (score > g.mahjong.scores[id]) return -1;
            if (score == g.mahjong.scores[id]) tied = true;
        }
        return if (tied) 0.24 else 1;
    }
    if (g.forfeited(id) or g.scores[id] < g.highScore()) return -1;
    return if (g.winner() < 0) 0.24 else 1;
}

fn impact(g: *const r.Game, id: usize) f32 {
    if (g.phase != .rolling or g.net.paused) return 0;
    var strength: f32 = 0;
    // The displayed contact list already excludes stale hits on rejoin.
    for (g.effects.bursts) |b| {
        const age = b.age - 0.029 * fl(id);
        if (b.force < 0.24 or age <= 0 or age >= 0.41) continue;
        const distance = length((b.center - r.seats[id]) * v(1, 0, 1));
        const startle = d.ease(age / 0.08) * (1 - d.ease((age - 0.08) / 0.33));
        strength = @max(strength, b.force * startle * (1 - 0.67 * d.ease(distance / (2 * r.halfW))));
    }
    return strength;
}

fn respond(g: *const r.Game, id: usize, base: T, distance: f32, a: *Motion) void {
    const phase = if (g.phase == .returning) g.leftFrom else g.phase;
    const elapsed = if (g.phase == .returning) g.leftAt else g.time;
    if (phase == .setting and elapsed < staging.letGo + 0.36) {
        const lift = d.ease((elapsed - staging.drawStart) / 0.58);
        const release = d.ease((elapsed - staging.letGo) / 0.36);
        const frame = @min(staging.letGo, @max(staging.drawStart, elapsed));
        if (staging.swordHand(g, id, frame)) |shaft| {
            a.pinch = d.ease(elapsed / staging.drawStart) * (1 - release);
            a.sword = swordPalm(shaft);
            a.gaze -= (0.39 - 0.16 * lift) * a.pinch;
            a.nod += (0.24 - 0.32 * lift) * a.pinch;
            a.tilt += (0.12 - 0.19 * lift) * a.pinch;
            a.lean += 0.14 * d.ease((elapsed - 0.63) / 0.33) * (1 - release);
        }
    }
    if (phase == .aim or phase == .rolling) {
        // Follow the travel of the crest. Spectators glance at
        // the shooter between turns, each with a different rhythm.
        const active = g.player == id;
        const beat = g.clock + 1.73 * fl(id);
        if (!active and phase == .aim) {
            const other = d.norm(localPoint(base, table.seat(g, g.player).p));
            const glance = d.ease((@sin(beat * 2.12) - 0.22) * 1.8) * d.ease(elapsed / 0.29) * (1 - g.power);
            a.gaze += (0.68 * other[0] - a.gaze) * glance;
            a.nod -= 0.19 * glance;
        }
        a.recoil = impact(g, id);
        a.nod += 0.18 * (1 - d.ease(distance / 5.8)) - 0.11 * a.recoil;
        a.lean += (0.038 + 0.018 * @sin(beat * 1.31)) * (1 - a.windup) - 0.095 * a.recoil;
        a.tilt -= 0.092 * a.gaze * a.recoil;
    }
    const result = confidence(g, id);
    a.lean -= 0.116 * result;
    a.nod -= 0.18 * result;
    a.tilt += 0.059 * result * (if (id % 2 == 0) @as(f32, 1) else -1);
    a.lift = @max(0, result);
}

pub fn actors(g: *r.Game, dt: f32) void {
    // Leaving the queue before arrivals must not materialize other players.
    const phase = if (g.phase == .returning) g.leftFrom else g.phase;
    switch (phase) {
        .arrive, .setting, .aim, .rolling, .settle, .finish => {},
        else => return,
    }
    const stage = r.stage(g);
    const target = if (!g.riichi() and (phase == .aim or phase == .rolling)) stage.at(g.bodies[g.player].pos()) else stage.p;
    if (!g.riichi() and g.phase == .aim and g.player != g.localPlayer()) {
        if (g.power > 0) {
            // The knight's metal thumb is life-size while the crest uses
            // the board scale. Rest the thumb under the curled index.
            g.windup.contactPoint = target + stage.dir(g.strike + d.Y * s(r.crestHalf)) + d.Y * s(0.086);
            g.windup.tension = g.power;
            g.windup.direction = d.norm(stage.dir(g.aim));
        }
        g.windup.raise = d.clamp(g.windup.raise + (if (g.power > 0) dt else -dt) / 0.225);
    } else {
        if (g.phase != .rolling or g.time >= 0.486) g.windup.raise = 0;
    }
    const launch = if (g.phase == .rolling) g.time else 0;
    const pull = d.ease(g.windup.raise) * (1 - d.ease((launch - 0.097) / 0.389));
    const flick = Flick.sample(g.windup.tension, launch);
    const launchDir = if (g.phase == .rolling) d.norm(stage.dir(g.shotVelocity)) else g.windup.direction;
    const arriving = phase == .arrive;
    const elapsed = if (g.phase == .returning) g.leftAt else g.time;
    for (0..g.players) |id| {
        if (id == g.localPlayer()) continue;
        if (g.phase == .returning and !arriving and !g.seated(id)) continue;
        const age = if (arriving) elapsed - r.guestStagger * fl(r.arrivalIndex(g, id)) else r.arriveSeconds;
        if (age < 0) continue;
        const home = table.seat(g, id);
        const base = table.approach(home, age);
        const camera = d.scene.eye - base.p;
        if (camera[0] * camera[0] + camera[2] * camera[2] < 2.55 and camera[1] < 5.5) continue;
        const sit = d.ease((age - 1.03) / 0.53);
        const turn = d.dot(base.z, home.z);
        const active = g.player == id;
        const local = localPoint(base, target) * v(1, 0, 1);
        const first = d.scene.out.count;
        d.shadow(base.move(0, 0.01, 0), 0.934, 0.735, 95);
        var motion = Motion{
            .gait = 0.63 * @sin(d.tau * d.ease((age - 0.39) / 0.61)),
            .sit = sit,
            .windup = if (active) pull else 0,
            .release = if (active) flick.follow * pull else 0,
            .charge = g.windup.tension,
            .coil = (0.94 + 0.06 * g.windup.tension) * (1 - flick.snap),
            .push = v(d.dot(launchDir, base.x), 0, d.dot(launchDir, base.z)),
            .gaze = turn * 0.823 * d.norm(local)[0],
            .finger = localPoint(base, g.windup.contactPoint),
            .legs = d.ease((age - 0.52) / 0.33),
        };
        const belted = arriving or (phase == .setting and elapsed < staging.drawStart);
        if (belted and !g.riichi()) staging.wear(id, base.move(0, hipHeight - hipDrop * sit, 0), 1 - sit);
        respond(g, id, base, length(local), &motion);
        if (g.riichi() and !g.net.paused) {
            if (@import("riichi_tiles.zig").reach(&g.mahjong, id, g.localPlayer())) |play| {
                motion.play = play.amount;
                motion.finger = localPoint(base, stage.at(play.point));
                motion.lean += 0.13 * play.amount;
                motion.nod += 0.11 * play.amount;
            }
        }
        figure(base, id, g.clock, motion);
        if (age < 0.39) materialize(first, base, id, age);
    }
}

const linen = 0xe7c898;

pub const Hand = struct {
    p: V,
    yaw: f32 = 0,
    pitch: f32 = 0,
    roll: f32 = 0,
    curl: f32 = 0.3,
    point: f32 = 0,

    pub fn mix(a: Hand, b: Hand, u: f32) Hand {
        return .{
            .p = d.mix(a.p, b.p, u),
            .yaw = a.yaw + (b.yaw - a.yaw) * u,
            .pitch = a.pitch + (b.pitch - a.pitch) * u,
            .roll = a.roll + (b.roll - a.roll) * u,
            .curl = a.curl + (b.curl - a.curl) * u,
            .point = a.point + (b.point - a.point) * u,
        };
    }
};

pub const Act = struct {
    step: f32 = 0,
    lean: f32 = 0,
    crouch: f32 = 0,
    yaw: f32 = 0,
    pitch: f32 = 0,
    eyes: f32 = 0,
    smile: f32 = 0,
    glare: f32 = 0,
    voice: f32 = 0,
    hands: [2]Hand = .{ .{ .p = v(-1, 2.8, 0.72) }, .{ .p = v(1, 2.8, 0.72) } },
};

// Compress around the lid line, keeping both pupils inside the sclera.
fn eyes(t: T, height: f32, open: f32, offset: V, page: bool) void {
    if (open < 0.08) {
        art.draw(t, if (page) .page_lids else .keeper_lids);
        return;
    }
    var frame = t.move(0, height * (1 - open), 0);
    frame.y *= s(open);
    art.draw(frame, if (page) .page_eyes else .keeper_eyes);
    art.draw(frame.move(offset[0], offset[1], 0), if (page) .page_gaze else .keeper_gaze);
}

fn innkeeperFace(t: T, time: f32, smile: f32, attention: f32, act: ?Act) void {
    const glare = if (act) |a| a.glare else 0;
    const voice = if (act) |a| a.voice else 0;
    const lift = 0.033 * smile - 0.025 * glare;
    // Blend beard and cheeks into the smile. The brow ridge stays fixed.
    art.flex(t, .keeper_head, t.move(0, 0.023 * smile, 0.012 * smile), -d.Y * s(1.92), 0.16);
    art.draw(t.move(0, lift + 0.013 * @sin(time * 1.953), 0), .keeper_brows);
    const visitor = d.norm(localPoint(t, d.scene.eye));
    const glance = if (act) |a|
        v(0.023 * @sin(time * 1.737) + 0.044 * a.eyes, -0.004, 0)
    else
        d.mix(v(0.023 * @sin(time * 1.737), -0.004, 0), visitor * v(0.078, 0.037, 0), attention);
    const blink = if (glare >= 0.5) @as(f32, 1) else d.ease((@abs(@mod(time, 4.29) - 1.68) - 0.033) / 0.102);
    eyes(t, 0.094, blink * (1 - 0.11 * smile), glance, false);
    art.flex(t.move(0, lift - 0.018 * voice, 0), .keeper_smile, t.move(0, lift * 0.14 - 0.045 * voice, -0.012 * smile), -d.Y * s(2.8), -0.29);
}

fn sleeve(base: T, shoulder: V, elbow: V, wrist: V) void {
    const upper = limb(base, elbow, shoulder);
    const cuff = limb(base, wrist, elbow);
    // Both adjacent pieces keep their anchors at the same elbow.
    const bend = (cuff.y - upper.y) * s(0.17);
    var inside = upper;
    inside.y += bend;
    inside.p += bend * s(0.5);
    var outside = cuff;
    outside.y -= bend;
    outside.p += bend * s(0.5);
    art.flex(upper, .porter_sleeve, inside, -d.Y * s(2.5), -0.17);
    art.flex(cuff, .porter_cuff, outside, d.Y * s(2.5), -0.17);
}

fn palmOpen(t: T, side: f32, curl: f32) void {
    fingers(t, side, curl, 0);
}

fn fingers(t: T, side: f32, flex: f32, point: f32) void {
    art.draw(t, .porter_palm);
    art.draw(t.move(-side * 0.198, 0.018, 0.086).yaw(-side * (0.69 - 0.37 * flex)).pitch(0.43 * flex), .porter_thumb);
    for (0..4) |j| {
        const k = fl(j);
        const curl = flex * (1 - point) + if (j == 0) 0 else 1.45 * point;
        const f = t.move(side * (k - 1.5) * 0.102, 0, 0.171).yaw(side * (k - 1.5) * (0.12 - 0.064 * curl)).pitch((0.13 + 0.053 * k) * curl);
        art.draw(f, .porter_digit);
        var tip = f.move(0, 0, 0.122).pitch((0.69 + 0.059 * k) * curl);
        tip.z *= s(1 - 0.136 * @abs(k - 1.3));
        art.draw(tip, .porter_nail);
        if (j == 2) art.draw(f, .porter_ring);
    }
}

fn servingTray(g: *const r.Game, tray: T, elapsed: f32) void {
    art.draw(tray, .page_salver);
    for (0..r.coinValues.len) |j| {
        const i = r.coinIndex(j);
        if (i < g.n and g.bodies[i].alive and elapsed < staging.land(g, i) - staging.flight) m.coin(staging.trayCoin(tray, j), j);
    }
}

// Place the wrist first so the hands stay attached to the things they
// carry. Bend the rolled sleeves outwards, away from the work surface.
fn gesture(root: T, shoulder: V, side: f32, hand: Hand) void {
    const reach = hand.p - shoulder;
    const axis = d.norm(reach);
    const out = v(side, -0.69, -0.46);
    const bend = d.norm(out - axis * s(d.dot(axis, out)));
    var elbow = d.mix(shoulder, hand.p, 0.48) + bend * s(@sqrt(@max(0.035, 0.82 - 0.25 * d.dot(reach, reach))));
    if (hand.p[1] >= 2.5) elbow[1] = @max(elbow[1], @min(hand.p[1] + 0.1, 2.99));
    sleeve(root, shoulder, elbow, hand.p);
    const palm = root.move(hand.p[0], hand.p[1], hand.p[2]).yaw(hand.yaw).pitch(hand.pitch).roll(hand.roll);
    fingers(palm, side, hand.curl, hand.point);
}

fn pageBody(root: T, step: f32, lean: f32, crouch: f32) T {
    d.shadow(root.move(0, 0.01, 0), 0.83, 0.73, 95);
    const torso = root.move(0, 3.34 + 0.089 * @abs(step) - 1.98 * crouch, 0.161 * lean).pitch(0.108 * lean + 1.49 * crouch).roll(0.036 * step);
    for (r.sides) |side| {
        const stride = side * step;
        const foot = v(0.33 * side, 0.1655 + 0.189 * @max(0, stride), stride * 0.496);
        const knee = v(0.326 * side, 1.35 - 0.59 * crouch, 0.166 + stride * 0.271 + 0.92 * crouch);
        const hip = v(0.31 * side, 2.76 - 1.44 * crouch, -0.24 * crouch);
        tube(link(root, knee, hip), 0.236, 0.328, length(hip - knee), 9, 0x363046, .cloth);
        tube(link(root, foot, knee), 0.194, 0.265, length(knee - foot), 9, umber, .leather);
        art.draw(root.move(foot[0], foot[1], foot[2]), .page_boot);
    }
    art.draw(torso, .page_coat);
    return torso;
}

fn carryTray(g: *const r.Game, root: T, torso: T, tray: T, elapsed: f32) void {
    // The salver underside is at -.083 in tray units. Turn the bare
    // palm upwards and meet it at the raised pad, .097 in room units.
    const support = tray.move(-0.147, -0.083, -0.186).scale(1.0 / staging.trayScale).roll(d.pi).move(0, 0.097, 0);
    const wrist = localPoint(root, support.move(0, 0.089, -0.119).p);
    sleeve(root, localPoint(root, torso.at(v(-0.56, 0.571, 0.13))), v(-0.968, 2.99, 0.71), wrist);
    palmOpen(support, -1, 0.29);
    servingTray(g, tray, elapsed);
}

pub fn attendant(g: *const r.Game, root: T, act: Act, tray: ?T) void {
    const torso = pageBody(root, act.step, act.lean, act.crouch);
    const head = torso.move(0, 1.481, 0.12).yaw(act.yaw).pitch(act.pitch).scale(1.08);
    const look = rig.compose(head, rig.motion(.page_look, g.clock));
    art.draw(look, .page_head);
    const open = d.ease((@abs(@mod(g.clock, 3.82) - 1.315) - 0.032) / 0.076);
    eyes(look, 0.033, open, v(0.026 * act.eyes, -0.008 * act.lean, 0), true);
    if (tray) |prop| {
        carryTray(g, root, torso, prop, r.setSeconds);
    } else gesture(root, localPoint(root, torso.at(v(-0.56, 0.571, 0.13))), -1, act.hands[0]);
    gesture(root, localPoint(root, torso.at(v(0.55, 0.561, 0.13))), 1, act.hands[1]);
}

pub fn server(g: *const r.Game, elapsed: f32) void {
    const pose = staging.service(g, elapsed);
    const root = staging.inRoom(g, pose.root);
    const torso = pageBody(root, pose.step, pose.lean, 0);
    const sweep = pose.sweep;
    const reach = @sin(sweep * d.pi);
    const head = torso.move(0, 1.481, 0.12).yaw(-0.488 + 0.835 * sweep).pitch(-0.16 + 0.376 * reach).scale(1.08);
    const look = rig.compose(head, rig.motion(.page_look, elapsed));
    art.draw(look, .page_head);
    const open = d.ease((@abs(elapsed - 1.315) - 0.032) / 0.076);
    eyes(look, 0.033, open, v(0.023 * (2 * sweep - 1), -0.008 * reach, 0), true);
    carryTray(g, root, torso, staging.inRoom(g, pose.tray), elapsed);
    const hand = v(0.221 + 1.094 * sweep, 3.846 + 0.361 * reach, 1.121 + 0.84 * reach);
    sleeve(root, localPoint(root, torso.at(v(0.55, 0.561, 0.13))), v(1.017 + 0.28 * sweep, 3.382 + 0.32 * reach, 0.74 + 0.34 * reach), hand);
    palmOpen(root.move(hand[0], hand[1], hand[2]).roll(-reach * 0.51), 1, 0.41 * (1 - sweep));
}

pub fn host(base: T, time: f32, act: Act) void {
    const bounce = 0.072 * @abs(act.step);
    const torso = rig.compose(base.move(0, 1.923 + bounce - 0.89 * act.crouch, -0.226 + 0.12 * act.lean).pitch(0.045 + 0.18 * act.lean + 1.35 * act.crouch), rig.motion(.keeper_breath, time));
    for (r.sides) |side| {
        const stride = act.step * side;
        const lift = 0.146 * @max(0, stride);
        const knee = v(side * 0.333, 0.985 + lift * 0.5 - 0.46 * act.crouch, -0.205 + 0.215 * stride + 0.77 * act.crouch);
        if (act.crouch > 0) {
            const foot = v(side * 0.333, 0.144, -0.205);
            const hip = v(side * 0.333, 1.86 - 0.89 * act.crouch, -0.205);
            cyl(link(base, foot, knee), 0.273, length(foot - knee), 8, 0x3e2b32, .cloth);
            cyl(link(base, knee, hip), 0.295, length(knee - hip), 8, 0x3e2b32, .cloth);
        } else box(base.move(knee[0], knee[1], knee[2]).pitch(-0.242 * stride), 0.552, 1.786, 0.524, 0x3e2b32, .cloth);
        art.draw(base.move(side * 0.333, 0.144 + lift, -0.125 + 0.43 * stride), .keeper_boot);
    }
    art.draw(torso, .keeper_coat);
    const chin = torso.move(0, 1.86, 0.015).yaw(act.yaw).pitch(act.pitch);
    innkeeperFace(rig.compose(chin, rig.motion(.keeper_look, time)), time, act.smile, 1, act);
    for (r.sides, act.hands) |side, hand| gesture(base, localPoint(base, torso.at(v(side * 0.821, 1.139, 0.033))), side, hand);
}

pub fn keeper(base: T, g: *const r.Game, greeting: f32) void {
    const time = g.clock;
    const checking_in = g.phase == .welcome and g.inn.mode == .gift;
    const reply = if (checking_in) g.inn.reply else 0;
    const sit = if (g.phase == .welcome and g.inn.seat == null) g.inn.sit else 0;
    const work = (1 - d.ease(sit / 0.29)) * d.ease((time - 5.07) / 0.76);
    const beat = @mod(time + 1.66, 9.6);
    const tidy = d.ease((beat - 3.6) / 0.73) * (1 - d.ease((beat - 5.36) / 0.89));
    const task = work * (1 - tidy);
    const wipe = @sin(5.4 * time) * task;
    const nod = @sin(reply * d.pi) * @sin(reply * d.tau);
    const torso = rig.compose(base.move(0, 1.923, -0.226).pitch(0.045), rig.motion(.keeper_breath, time));
    for (r.sides) |side| {
        box(base.move(side * 0.333, 0.985, -0.205), 0.552, 1.786, 0.524, 0x3e2b32, .cloth);
        art.draw(base.move(side * 0.333, 0.144, -0.125), .keeper_boot);
    }
    art.draw(torso, .keeper_coat);
    const neck = torso.move(0, 1.86, 0.015);
    const visitor = localPoint(neck, d.scene.eye);
    const facing = d.norm(visitor);
    const attention = if (checking_in) 1 else d.ease((6.3 - length(visitor)) / 2.3) * d.ease((facing[2] - 0.51) / 0.43);
    const yaw = -0.116 + attention * (0.116 + 0.75 * facing[0]) + (1 - attention) * work * (0.36 * tidy + 0.24 * @sin(time * 0.61));
    const chin = neck.yaw(yaw).pitch(0.048 + 0.182 * nod - 0.49 * attention * facing[1] + 0.22 * (1 - attention) * task);
    const smile = 0.31 + 0.32 * attention + 0.37 * @sin(reply * d.pi);
    innkeeperFace(rig.compose(chin, rig.motion(.keeper_look, time)), time, smile, attention, if (greeting > 0) .{ .smile = smile, .voice = greeting } else null);

    // A single greeting as the door opens, then a nod at check-in.
    const salute = d.ease((time - 3.21) / 0.53) * (1 - d.ease((time - 4.62) / 0.74));
    const wave = @sin(4.45 * time) * 0.13 * salute;
    const wrist = v(-1.044 - 0.145 * salute + wave, 3.105 + 0.661 * salute, 0.72 - 0.114 * salute);
    const shoulder = localPoint(base, torso.at(v(-0.821, 1.139, 0.033)));
    sleeve(base, shoulder, v(-1.133, 2.86 + 0.14 * salute, 0.18), wrist);
    const palm = base.move(wrist[0], wrist[1], wrist[2]).roll(2.75 + wave).pitch(1.327 * salute);
    palmOpen(palm, -1, 0.316 * (1 - salute));

    // Work on the smaller cup beside the copper service. The cloth and
    // palm follow the rim, then the hand reaches over to square a flask.
    const bench = base.move(0.727, 2.749, 1.199);
    art.tinted(bench.yaw(-0.42), .rack_cup, 0x739490);
    const wipeAt = v(0.727 + 0.096 * wipe, 3.116 + 0.029 * @cos(5.4 * time), 1.139);
    const straighten = v(1.461, 3.294 + 0.15 * @sin(beat * 2.9), 1.074);
    const idle = v(0.862, 2.984 + 0.46 * @sin(reply * d.pi), 0.769);
    const hand = d.mix(idle, d.mix(wipeAt, straighten, tidy), work);
    sleeve(base, localPoint(base, torso.at(v(0.827, 1.14, 0.05))), v(1.104, 3.035, 0.367), hand);
    const pad = base.move(hand[0], hand[1], hand[2]).yaw(-0.208 + wipe * 0.29);
    box(pad.move(0, -0.11, 0.067).roll(wipe * 0.085), 0.341, 0.047, 0.245, 0xcbab80, .cloth);
    rect(pad, 0.116, -0.11, 0.106, 0.026, 0.053, 0.206, 0x954333, .cloth);
    palmOpen(pad, 1, 0.433);
}

// Bar guests wear travelling clothes. The table silhouettes and heraldry stay unique.
pub fn patron(base: T, id: usize, time: f32) void {
    guest(base, id, time, 1.822);
}

pub fn barPatron(base: T, id: usize, time: f32) void {
    guest(base, id, time, 2.42);
}

fn guest(base: T, id: usize, time: f32, tableHeight: f32) void {
    const coats = [_]u32{ 0x81402f, 0x434265, 0x315358 };
    const coat = coats[id];
    // Stagger the sips, conversation and eye blinks around the room.
    const beat = time + fl(id) * 2.16 + 0.12 * base.p[0];
    const cycle = @mod(beat, 8.8);
    const lift = d.ease((cycle - 2.41) / 0.82) - d.ease((cycle - 4.36) / 0.88);
    const sip = d.ease((cycle - 3.12) / 0.55) - d.ease((cycle - 3.96) / 0.44);
    const speech = (1 - lift) * (0.5 + 0.5 * @sin(beat * 2.73));
    const bob = 0.033 * @sin(time * 2 + fl(id));
    const body = base.move(0, 1.465 + bob, 0).pitch(0.112 + 0.052 * speech).yaw(0.087 * @sin(beat));
    art.draw(base, .traveller_seat);
    const head = body.move(0, 1.765, 0.125).yaw(0.29 * @sin(0.9 * beat) * (1 - lift)).pitch(0.088 + 0.051 * @sin(beat * 2) - 0.26 * sip);
    const mouth = localPoint(base, head.at(v(0, -0.155, 0.383)));
    const angle = -0.16 * lift - 0.57 * sip;
    const lip = mouth - (T{}).pitch(angle).dir(v(0, 0.484, -0.374) * s(0.63));
    const mugPos = d.mix(v(0.477, tableHeight + 0.306, 1.573), lip, lift) + v(0, 0.128 * @sin(lift * d.pi), 0);
    const cup = base.move(mugPos[0], mugPos[1], mugPos[2]).pitch(angle).scale(0.63);
    m.mug(cup);
    for (r.sides) |side| {
        const shoulder = localPoint(base, body.at(v(side * 0.69, 1.077, 0.09)));
        const elbow = v(side * 0.816, tableHeight - 0.08 + 0.29 * lift, 0.492);
        const hand = if (side > 0) localPoint(base, cup.at(v(0.622, 0, -0.105))) else v(-0.479 - 0.15 * speech, tableHeight + 0.179 + 0.486 * speech, 1.324);
        const upper = link(base, elbow, shoulder);
        tube(upper, 0.203, 0.232, length(shoulder - elbow), 7, coat, .cloth);
        const cuff = link(base, hand, elbow);
        const len = length(elbow - hand);
        tube(cuff, 0.131, 0.192, len, 7, linen, .cloth);
        cyl(cuff.move(0, -0.34 * len, 0), 0.152, 0.092, 7, umber, .leather);
        const palm = base.move(hand[0], hand[1], hand[2]).scale(0.68);
        palmOpen(if (side > 0) palm.roll(-d.pi / 2) else palm.roll(2.1 * speech).pitch(-0.53 * speech), side, if (side > 0) 1 else 0.34);
    }
    art.tinted(body, .traveller_coat, coat);
    art.draw(head, .traveller_head);
    art.tinted(head, if (id == 0) .traveller_hat else .traveller_hood, coat);
    var glance = head.move(0, 0.038, 0);
    if (@mod(beat, 3.73) < 0.14) glance.y *= s(0.19);
    art.draw(glance, .traveller_eyes);
    var lips = head.move(0, -0.155, 0);
    lips.y *= s(0.038 + 0.052 * speech);
    art.draw(lips, .traveller_mouth);
}

test "scene reactions respect displayed contacts, awards, ranked receipts and tied scores" {
    const expect = @import("std").testing.expect;
    var game = r.Game{ .phase = .rolling, .time = 0.35 };
    game.effects.bursts[0] = .{ .center = r.seats[0], .age = 0.12, .force = 1 };
    try expect(impact(&game, 0) > impact(&game, 1));
    game.net.paused = true;
    try expect(impact(&game, 0) == 0);
    game.net.paused = false;
    game.phase = .settle;
    game.gains = .{ 3, 0, 2, 1 };
    try expect(confidence(&game, 0) > 0 and confidence(&game, 1) < 0);
    game.time = 3;
    try expect(confidence(&game, 0) == 0);
    game.phase = .finish;
    game.net.matchID = 7;
    game.scores = .{ 7, 5, 5, 1 };
    try expect(confidence(&game, 0) == 0);
    game.net.receivedReceipt = true;
    try expect(confidence(&game, 0) == 1 and confidence(&game, 1) < 0);
    game.net.receipt[3] = 1;
    try expect(confidence(&game, 0) < 0 and confidence(&game, 1) == confidence(&game, 2));
    try expect(confidence(&game, 1) > 0 and confidence(&game, 1) < 1);
}

test "scene spectator sees the right index braced against the thumb and the left pointing" {
    const expect = @import("std").testing.expect;
    const thumb = flickThumb(.{}).move(0, -0.017, 0.13).p;
    for ([_]f32{ 0.94, 0.97, 1 }) |coil| {
        const pressed = digit(.{}, -1, 0, 1, 0, coil).tip.move(0, 0, 0.112).p;
        const guide = digit(.{}, 1, 0, 1, 0, 0).tip.move(0, 0, 0.112).p;
        try expect(@abs(length(pressed - thumb) - 0.11) < 0.022);
        try expect(guide[2] > pressed[2] + 0.13);
    }
}

test "scene knight pinches the sword grip between the two fingertip pads" {
    const expect = @import("std").testing.expect;
    const hand = swordPalm(.{});
    const thumb = pinchedThumb(hand).move(0, 0, 0.123).p;
    const finger = pinchedIndex(hand).tip.move(0, 0, 0.06).p;
    const radius = @import("shapes.zig").relic[7].half[0] * inn.tableScale;
    for ([_]V{ thumb, finger }) |tip| {
        try expect(@abs(tip[0]) < @import("shapes.zig").relic[7].half[1] * inn.tableScale);
        const gap = length(tip * v(0, 1, 1)) - radius;
        try expect(gap > 0.04 and gap < 0.075);
    }
    try expect(thumb[1] < 0 and finger[1] > 0);
}
