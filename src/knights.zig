// The Argent Hart inn. +Z faces the table. All poses share a floor-space rig.
const d = @import("draw.zig");
const m = @import("models.zig");
const r = @import("rules.zig");
const table = @import("table.zig");
const staging = @import("staging.zig");
const player = @import("player.zig");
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
const iron = 0x333f56;
const edge = 0xa2bed3;
const gold = 0xdba55c;
const umber = 0x522f2a;
const plates = [_]u32{ 0x62758d, 0x748399, 0x4c6285, 0x877654 };
const cloaks = [_]u32{ 0x156767, 0xac3422, 0x4c4291, 0xb16b17 };
const hipDrop = 0.459;

fn oval(t: T, depth: f32) T {
    var a = t;
    a.z *= s(depth);
    return a;
}

// Orient a tapered link along two animated joints, retaining the local +X axis.
fn link(base: T, lower: V, upper: V) T {
    const y = d.norm(upper - lower);
    const z = d.norm(d.cross(d.X, y));
    return .{ .p = base.at((lower + upper) * s(0.5)), .x = base.dir(d.cross(y, z)), .y = base.dir(y), .z = base.dir(z) };
}
fn length(a: V) f32 {
    return @sqrt(d.dot(a, a));
}

fn legs(base: T, hip: V, gait: f32, sit: f32, steel: u32) void {
    for (r.sides) |side| {
        const stride = gait * side;
        const ankle = v(side * 0.39, 0.185 + 0.13 * @max(stride, 0), 1.13 * sit + 0.59 * stride);
        const thigh = hip + v(side * 0.33, 0, 0);
        const knee = v(side * (0.312 + 0.083 * sit), (hip[1] + ankle[1]) * 0.5 + 0.52 * sit + 0.1 * @max(0, stride), 0.135 + 1.02 * sit + 0.32 * stride);
        const leg = link(base, ankle, knee);
        tube(link(base, knee, thigh), 0.23, 0.287, length(knee - thigh), 8, umber, .leather);
        tube(leg, 0.196, 0.252, length(knee - ankle), 8, iron, .metal);
        rect(leg, 0, 0, 0.213, 0.13, 0.59, 0.066, steel, .metal);
        const cap = base.move(knee[0], knee[1], knee[2]).pitch(-0.3 * sit);
        cyl(cap, 0.255, 0.312, 8, steel, .metal);
        box(cap.move(0, 0, 0.229).roll(d.pi / 4), 0.204, 0.204, 0.062, gold, .brass);
        const boot = base.move(ankle[0], ankle[1], ankle[2]).yaw(side * 0.12);
        rect(boot, 0, -0.128, 0.13, 0.44, 0.115, 0.74, black, .leather);
        rect(boot, 0, 0.016, 0.056, 0.428, 0.228, 0.586, umber, .leather);
        for (0..3) |i| rect(boot, 0, 0.04 - 0.026 * fl(i), 0.166 + 0.129 * fl(i), 0.46 - 0.02 * fl(i), 0.204, 0.143, steel, .metal);
    }
}

fn crestFeathers(t: T, id: usize, time: f32) void {
    if (id == 2) {
        // A fan of individually swept, stepped feathers, riveted to each hinge.
        for (r.sides) |side| {
            const hinge = t.move(side * 0.598, 0.065, 0);
            for (0..4) |i| {
                const k = fl(i);
                const blade = hinge.move(side * (0.02 + k * 0.022), 0.07, -0.066 * k).roll(-side * 0.26).pitch(-0.33 - k * 0.305);
                const h = 0.955 - 0.114 * k;
                rect(blade, 0, h * 0.47, 0, 0.112, h, 0.205, iron, .metal);
                rect(blade, 0, h * 0.72, 0.065, 0.127, h * 0.7, 0.077, if (i == 0) gold else 0x9ba9eb, if (i == 0) .brass else .silver);
                rect(blade, 0, h, 0.026, 0.077, 0.21, 0.095, edge, .metal);
            }
        }
        return;
    }
    const arch = t.move(0, 0.66, 0.02);
    cyl(arch, 0.206, 0.175, 8, iron, .metal);
    cyl(arch.move(0, 0.085, 0), 0.222, 0.053, 8, gold, .brass);
    // A parted plume. The tips lag behind the roots when it springs back.
    for (0..14) |i| {
        const k = fl(i) / 13;
        const wave = @sin(k * 2.9);
        const u = arch.move(k * (0.711 + 0.085 * @sin(time * 2 - k)), 0.122 + 0.569 * wave - 0.218 * k, -0.9 * k);
        const h = 0.294 + wave * 0.09 - k * 0.135;
        box(u, 0.207 + 0.087 * wave, h, 0.153, if (id == 1) 0xc12a1e else 0x1c6967, .cloth);
        rect(u, 0.017, 0.089, 0.019, 0.152, 0.114, 0.165, if (id == 1) 0xff6532 else 0x42b391, .cloth);
        if (i % 3 != 0) rect(u, -0.066, -0.093, 0, 0.155, 0.136, 0.115, if (id == 1) 0x801e29 else 0x17424a, .cloth);
    }
}

fn helm(t: T, id: usize, time: f32) void {
    const raven = id == 2;
    const steel = plates[id];
    // A rolled brim under a fluted three-piece skull.
    tube(t.move(0, 0.291, 0), 0.668, 0.61, 0.29, 12, steel, .metal);
    tube(t.move(0, 0.492, 0), 0.61, 0.45, 0.142, 12, steel, .metal);
    tube(t.move(0, 0.588, 0), 0.45, 0.241, 0.095, 12, steel, .metal);
    for (0..6) |i| {
        const fin = t.yaw(fl(i) * d.tau / 6);
        box(fin.move(0, 0.307, 0.624).pitch(-0.207), 0.056, 0.28, 0.044, iron, .metal);
        box(fin.move(0, 0.495, 0.535).pitch(-0.81), 0.055, 0.227, 0.049, gold, .brass);
    }
    cyl(t.move(0, 0.175, 0), 0.714, 0.079, 12, gold, .brass);
    cyl(t.move(0, 0.219, 0), 0.692, 0.023, 12, edge, .silver);
    cyl(t.move(0, 0.021, 0), 0.635, 0.243, 12, 0x100f1b, .ink);
    tube(t.move(0, -0.291, 0), 0.47, 0.628, 0.432, 12, iron, .metal);
    cyl(t.move(0, -0.511, 0), 0.506, 0.066, 12, gold, .brass);
    crestFeathers(t, id, time);
    for (r.sides) |side| {
        const hinge = t.move(side * 0.65, 0.038, 0).roll(-side * d.pi / 2);
        cyl(hinge, 0.199, 0.16, 10, black, .metal);
        cyl(hinge.move(0, 0.094, 0), 0.163, 0.056, 8, gold, .brass);
        cyl(hinge.move(0, 0.137, 0), 0.092, 0.056, 6, iron, .metal);

        const visor = t.move(side * 0.284, 0.032, 0.608).yaw(side * 0.44).roll(side * 0.08);
        box(visor, 0.609, 0.182, 0.076, 0x100f1b, .ink);
        rect(visor, 0, 0.122, 0.016, 0.68, 0.077, 0.154, gold, .brass);
        const slit = if (@mod(time + fl(id), 5.73) < 0.105) @as(f32, 0.01) else 0.052;
        rect(visor, -side * 0.018, 0, 0.043, 0.30, slit, 0.02, if (raven) 0x84ddff else 0xffb33e, .lit);
        rect(visor, -side * 0.105, 0, 0.056, 0.068, slit, 0.015, 0xfff1be, .lit);
        // Houndskull cheeks meet on the central keel and wrap down under the chin.
        const mask = t.move(side * 0.278, -0.269, 0.577).yaw(side * 0.518).pitch(-0.304);
        box(mask, 0.629, 0.437, 0.083, steel, .metal);
        rect(mask, 0, 0.196, 0.034, 0.652, 0.053, 0.085, edge, .silver);
        rect(mask, 0, -0.211, 0.03, 0.655, 0.055, 0.066, iron, .metal);
        for (0..4) |j| {
            const k = fl(j);
            const vent = mask.move(side * (-0.178 + k * 0.117), 0.01 + k * 0.018, 0.048).roll(if (raven) -side * 0.256 else 0);
            box(vent, 0.061, 0.258 - k * 0.03, 0.026, black, .ink);
            rect(vent, 0, -0.132 + k * 0.015, 0.012, 0.062, 0.021, 0.024, edge, .silver);
        }
        for (r.sides) |h| rect(mask, 0.268 * side, h * 0.139, 0.059, 0.042, 0.042, 0.034, gold, .brass);
        for (0..5) |j| {
            const stud = t.yaw(side * (0.165 + fl(j) * 0.278));
            rect(stud, 0, 0.296, 0.631, 0.036, 0.041, 0.052, edge, .silver);
        }
    }
    const ridge = t.move(0, 0.387, 0.627).pitch(-0.33);
    box(ridge, 0.111, 0.374, 0.088, gold, .brass);
    rect(t, 0, 0.079, 0.764, 0.102, 0.318, 0.113, gold, .brass);
    box(t.move(0, 0.193, 0.827).roll(d.pi / 4), 0.146, 0.146, 0.079, iron, .metal);
    box(t.move(0, 0.193, 0.877).roll(d.pi / 4), 0.083, 0.083, 0.022, r.colors[id], .lit);
    const keel = t.move(0, -0.261, 0.763).pitch(-0.329);
    box(keel, 0.11, 0.465, 0.082, if (raven) gold else iron, if (raven) .brass else .metal);
    if (raven) box(keel.move(0, 0.073, 0.078).pitch(-0.245), 0.087, 0.388, 0.103, 0xe1b66c, .brass);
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

fn cuirass(t: T, id: usize, sit: f32) void {
    const chest = oval(t, 0.684);
    const steel = plates[id];
    const scarf = cloaks[id];
    tube(chest.move(0, 0.476, 0), 0.604, 0.79, 0.924, 10, iron, .metal);
    tube(chest.move(0, 1.061, 0), 0.801, 0.942, 0.398, 10, steel, .metal);
    tube(chest.move(0, 1.344, 0), 0.925, 0.593, 0.217, 10, steel, .metal);
    for (0..3) |i| {
        const k = fl(i);
        const lames = chest.move(0, 0.486 + 0.164 * k, 0);
        tube(lames, 0.753 + k * 0.031, 0.686 + k * 0.031, 0.222, 10, steel, .metal);
        cyl(lames.move(0, -0.098, 0), 0.755 + k * 0.031, 0.042, 10, iron, .metal);
    }
    for (r.sides) |side| {
        const skirt = t.move(side * 0.563, 0.091 + 0.308 * sit, 0).roll(0.283 * side);
        rect(skirt, 0, -0.135, 0, 0.268, 0.561, 0.511, iron, .metal);
        for (0..3) |i| {
            const l = skirt.move(side * 0.052, 0.056 - fl(i) * 0.151, 0);
            box(l, 0.228, 0.125, 0.573, steel, .metal);
            rect(l, 0, 0, 0.294, 0.048, 0.049, 0.046, gold, .brass);
        }
    }
    // The heraldic surcoat follows the slope of the breastplate.
    const bib = t.move(0, 0.826, 0.614).pitch(0.179);
    box(bib, 0.845, 1.248, 0.144, scarf, .cloth);
    for (r.sides) |side| {
        rect(bib, side * 0.398, 0, 0.077, 0.04, 1.25, 0.021, gold, .brass);
        const latch = bib.move(side * 0.433, 0.457, 0.071).pitch(d.pi / 2);
        cyl(latch, 0.11, 0.074, 8, iron, .metal);
        cyl(latch.move(0, 0.047, 0), 0.079, 0.065, 8, gold, .brass);
        box(latch.move(0, 0.087, 0).yaw(d.pi / 4), 0.076, 0.032, 0.076, r.colors[id], .lit);
    }
    m.badge(bib.move(0, 0.078, 0.084).pitch(d.pi / 2), id, 0.055, 0xffe4a7);
    cyl(chest.move(0, 0.237, 0), 0.769, 0.18, 12, umber, .leather);
    rect(t, 0, 0.237, 0.619, 0.341, 0.232, 0.059, gold, .brass);
    rect(t, 0, 0.237, 0.654, 0.244, 0.145, 0.039, black, .leather);
    rect(t, 0.035, 0.237, 0.692, 0.146, 0.039, 0.025, gold, .brass);
    cyl(t.move(0, 1.449, 0), 0.547, 0.384, 12, scarf, .cloth);
    tube(t.move(0, 1.494, 0), 0.752, 0.574, 0.177, 12, steel, .metal);
    cyl(t.move(0, 1.416, 0), 0.754, 0.056, 12, gold, .brass);
}

fn gauntlet(t: T, id: usize, side: f32, point: f32, grip: f32) void {
    const steel = plates[id];
    rect(t, 0, -0.013, 0.059, 0.462, 0.214, 0.308, black, .leather);
    rect(t, 0, 0.095, 0.045, 0.457, 0.09, 0.252, steel, .metal);
    rect(t, 0, 0.13, -0.039, 0.477, 0.052, 0.048, gold, .brass);
    const thumb = t.move(-side * 0.228, -0.011, 0.092).yaw(-side * 0.365);
    box(thumb, 0.139, 0.149, 0.243, iron, .metal);
    rect(thumb, 0, -0.026, 0.135, 0.107, 0.114, 0.119, steel, .metal);
    for (0..4) |i| {
        const k = fl(i);
        const extend = if (i == 0) point else 0;
        const curl = 0.54 + 0.046 * k + 0.275 * point - 0.811 * extend + grip * 0.54;
        const f = t.move(side * (k - 1.5) * 0.115, 0.052, 0.191).pitch(curl);
        box(f, 0.103, 0.144, 0.15, iron, .metal);
        rect(f, 0, 0.063, 0, 0.09, 0.06, 0.114, steel, .metal);
        const tip = f.move(0, 0, 0.103).pitch(0.376 + 0.22 * curl - 0.343 * extend + grip * 0.67);
        rect(tip, 0, 0, 0.05, 0.094, 0.122, 0.17 - 0.011 * k + 0.173 * extend, steel, .metal);
        rect(tip, 0, 0.069, 0.074, 0.088, 0.021, 0.031, edge, .silver);
    }
}
const Motion = struct {
    gait: f32,
    sit: f32,
    gaze: f32,
    windup: f32,
    release: f32,
    charge: f32,
    push: V,
    legs: f32,
    finger: V,
    ledge: f32,
    handle: T = .{},
    finial: V = d.zero,
    grasp: f32 = 0,
    hold: f32 = 0,
    serve: f32 = 0,
    gesture: ?staging.Hand = null,
    lean: f32 = 0,
    tilt: f32 = 0,
    shift: V = d.zero,
    turn: f32 = 0,
    lead: V = d.zero,
};
fn localPoint(base: T, p: V) V {
    const a = p - base.p;
    return v(d.dot(a, base.x), d.dot(a, base.y), d.dot(a, base.z));
}
fn arm(base: T, body: T, id: usize, side: f32, a: Motion) void {
    const steel = plates[id];
    const acting = (side < 0) == (a.finger[0] < 0);
    const point = if (acting) a.windup else 0;
    const reach = if (acting) a.release else 0;
    var socket = body.move(side * 0.949, 1.204, 0.016);
    if (side < 0) socket.p += base.dir(a.lead) else socket.p += base.z * s(0.49 * @abs(@sin(a.turn)));
    const pads = socket.roll(side * (0.18 + 0.106 * a.sit));
    for (0..3) |i| {
        const k = fl(i);
        const plate = pads.move(0, 0.215 - 0.177 * k, 0.012 * k);
        const rad = 0.453 + 0.034 * k;
        tube(plate, rad, rad - (if (i == 0) @as(f32, 0.18) else 0.064), 0.235, 10, if (i == 1) iron else steel, .metal);
        cyl(plate.move(0, -0.089, 0), rad + 0.005, 0.061, 10, if (i == 2) gold else edge, if (i == 2) .brass else .metal);
    }
    for (0..5) |i| {
        const stud = pads.yaw((fl(i) - 2) * 0.51).move(0, -0.125, 0.478);
        rect(stud, 0, 0, 0, 0.049, 0.052, 0.05, gold, .brass);
    }
    // Bend the forearm to meet the edge. Table props keep the full playing surface.
    const shoulder = localPoint(base, socket.p);
    const stride = side * a.gait;
    const standingElbow = v(side * 0.865, 2.327, -0.46 * stride);
    const restElbow = v(side * 1.084, 2.32, 0.452);
    var elbow = d.mix(standingElbow, restElbow, a.sit) + v(-side * 0.368, 0.487, 0.486) * s(point);
    const idle = v(side * 0.813, 2.649, a.ledge - 0.116);
    const direction = d.norm((a.finger - v(side * 0.68, 0, 0.69)) * v(1, 0, 1));
    // Work backwards from the extended index finger. Curl the wrist under
    // tension without sliding the fingertip across the crest.
    const angle = 0.338 + 0.221 * a.charge - 0.126 * reach;
    const aim = T{ .x = d.cross(d.Y, direction), .z = direction };
    const tip = aim.pitch(angle).dir(v(-side * 0.1725, -0.018, 0.515));
    const contact = a.finger - tip;
    const distant = d.ease(@max(length(contact - shoulder) - 1.95, @abs(a.finger[0]) - 1.37) / 0.41);
    // Beyond arm's reach, point at the crest instead of stretching to it.
    const indicate = idle + v(-side * 0.625, 0.479, 0) + direction * v(0.108, 0, 0.686);
    const swing = v(side * 1.034, 1.664, 0.29 - 0.831 * stride);
    var hand = d.mix(swing, idle, a.sit) + v(0, 0.504 * @sin(a.sit * d.pi), 0);
    hand = d.mix(hand, d.mix(contact, indicate, distant), point) + v(0, 0.225, -0.169) * s(@sin(point * d.pi));
    hand += (a.push * s(0.18 + 0.12 * a.charge) + v(0, 0.119, 0)) * s(reach);
    elbow = d.mix(elbow, (shoulder + hand) * s(0.5) + v(side * 0.218, 0.124, -0.07), point * (1 - distant));
    var forward = d.norm(d.mix(base.yaw(-side * 0.276).z, base.dir(direction), point));
    // Roll the wrist around the handle. Pull back before lowering the hand.
    const grip = if (side < 0) a.hold else 0;
    if (grip > 0) {
        const release = @sin(d.pi * grip);
        hand = d.mix(hand, localPoint(base, a.handle.p), grip) + v(0, 0.172 * release, -0.325 * release);
        const bent = (hand + shoulder) * s(0.5) + v(0.132 * side, -0.413 + 0.436 * a.serve, -0.13);
        elbow = d.mix(elbow, bent, grip);
        forward = d.norm(d.mix(forward, -a.handle.z, grip));
    }
    // The free hand closes over the brass finial while the other hand
    // keeps the tankard level. Lift off before turning into the seat.
    const grasp = if (side > 0) a.grasp else 0;
    if (grasp > 0) {
        const at = localPoint(base, a.finial);
        const along = d.norm((at - shoulder) * v(1, 0, 1));
        hand = d.mix(hand, at - along * s(0.141), grasp) + v(0, 0.515, -0.465) * s(@sin(d.pi * grasp));
        elbow = d.mix(elbow, (hand + shoulder) * s(0.5) + v(side * 0.128, -0.319, 0), grasp);
        forward = d.norm(d.mix(forward, base.dir(along), grasp));
    }
    const gesture = if (side < 0) a.gesture else null;
    if (gesture) |move| {
        const wrist = localPoint(base, move.wrist.p);
        hand = d.mix(hand, wrist, move.reach) + v(0, 0.194, -0.294) * s(@sin(d.pi * move.reach));
        const bent = (wrist + shoulder) * s(0.5) + v(-0.226, -0.136 + 0.302 * d.ease((wrist[2] - 0.64) / 1.37), -0.134);
        elbow = d.mix(elbow, bent, move.reach);
    }
    const upper = link(base, elbow, shoulder);
    tube(upper, 0.208, 0.272, length(shoulder - elbow), 8, iron, .metal);
    cyl(upper.move(0, -0.046, 0), 0.259, 0.106, 8, umber, .leather);
    const joint = base.move(elbow[0], elbow[1], elbow[2]).roll(d.pi / 2);
    cyl(joint, 0.25, 0.517, 8, black, .metal);
    cyl(joint.move(0, -side * 0.261, 0), 0.137, 0.043, 8, gold, .brass);
    const wrist = link(base, hand, elbow);
    const len = length(elbow - hand);
    tube(wrist, 0.198, 0.238, len, 8, steel, .metal);
    cyl(wrist.move(0, -0.391 * len, 0), 0.228, 0.093, 8, gold, .brass);
    cyl(wrist.move(0, 0.158 * len, 0), 0.233, 0.081, 8, iron, .metal);
    var palm = T{ .p = base.at(hand), .x = d.cross(d.Y, forward), .y = base.y, .z = forward };
    var curl = grip + grasp;
    if (gesture) |move| {
        palm.z = d.norm(d.mix(palm.z, move.wrist.z, move.reach));
        palm.x = d.norm(d.cross(d.mix(palm.y, move.wrist.y, move.reach), palm.z));
        palm.y = d.cross(palm.z, palm.x);
        curl = move.grip * move.reach;
    }
    const bend = (1.1 * (1 - a.sit) + angle * point) * (1 - grip - grasp);
    gauntlet(palm.pitch(bend).roll(-side * d.pi * 0.5 * grip), id, side, point, curl);
}

fn figure(base: T, id: usize, time: f32, a: Motion) void {
    const breath = @sin(time * 2.079 + fl(id) * 2);
    const hip = a.shift + v(0, 1.957 - hipDrop * a.sit - 0.047 * @abs(a.gait), 0);
    const lean = 0.067 * a.sit + 0.28 * a.sit * (1 - a.sit) + 0.234 * a.windup + 0.067 * a.release + a.lean;
    const twist = 0.162 * a.gait - (0.285 * a.windup + 0.28 * a.serve) * a.gaze + 0.017 * @sin(time * 1.379) + a.turn;
    const body = base.move(hip[0], hip[1] + 0.021 * breath, hip[2] - 0.217 * a.windup - 0.113 * a.serve).yaw(twist).pitch(lean).roll(a.tilt);
    legs(base, hip, a.gait, a.legs, plates[id]);
    mantle(body, id, a.gait, a.sit, time);
    cuirass(body, id, a.sit);
    for (r.sides) |side| arm(base, body, id, side, a);
    const turn = a.gaze + 0.058 * @sin(time * 0.86 + fl(id));
    const nod = 0.029 * breath + 0.148 * a.sit + 0.024 * a.windup - 0.104 * a.release + 0.12 * a.serve;
    const head = body.move(0, 2.106, 0.051).yaw(turn).pitch(nod);
    helm(head, id, time);
}

// Start beside the chair. The free hand pulls the finial out, the boots
// pass in front of the cushion and only then does the knight turn and sit.
fn approach(home: T, id: usize, back: f32, age: f32) T {
    const cross = d.ease((age - 0.51) / 0.61);
    const turn = d.ease((age - 0.65) / 0.45);
    const lower = d.ease((age - 1.07) / 0.37);
    const gap = 0.262 * @sin(cross * d.pi) + 0.09 * (1 - cross);
    return home.move(-2.1 * (1 - cross), r.seats[id][1], gap - back * lower).yaw((1 - turn) * d.pi / 2);
}

fn carry(g: *const r.Game, base: T, id: usize, age: f32, motion: *Motion) void {
    const carried = base.at(v(-0.628, 3.244 + 0.036 * motion.gait, 1.203 + 0.061 * motion.gait));
    const anchor = r.cupAnchor(g.table, id);
    const set = d.ease((age - 1.18) / 0.49);
    const axis = d.norm(d.mix(base.dir(v(-0.765, 0, -0.644)), anchor.x, set));
    const cup = T{
        .p = d.mix(carried, anchor.p, set) + v(0, 0.237 * @sin(set * d.pi), 0),
        .x = axis,
        .z = d.cross(axis, d.Y),
    };
    // Jolt takes the mug at r.arriveTime. Keep following its handle while
    // the gauntlet uncurls, even after the physics body becomes visible.
    if (!g.seated(id)) m.mug(cup);
    motion.handle = cup.move(0.654, 0, 0.12);
    motion.hold = 1 - d.ease((age - 1.67) / 0.32);
    motion.serve = d.ease((age - 1.19) / 0.41) * motion.hold;
    const aside = localPoint(base, anchor.p)[0];
    motion.gaze += 0.285 * aside * motion.serve;
    motion.lean = (if (id == 0) @as(f32, 0.285) else 0.20) * motion.serve;
    motion.tilt = -0.122 * aside * motion.serve;
}

// A descending band of light reveals the real geometry, including the
// moving gauntlets, the guest's own mug and the ornament on their belt.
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
    tension: f32 = 0,
    raise: f32 = 0,
};
pub fn actors(g: *r.Game, dt: f32) void {
    switch (g.phase) {
        .arrive, .setting, .aim, .rolling, .settle, .finish, .returning => {},
        else => return,
    }
    const target = if (g.phase == .aim or g.phase == .rolling) g.bodies[g.player].pos() else d.zero;
    if (g.phase == .aim and g.player != g.localPlayer()) {
        if (g.power > 0) {
            g.windup.contactPoint = target + g.strike + v(0, 0.116, 0);
            g.windup.tension = g.power;
        }
        g.windup.raise = d.clamp(g.windup.raise + (if (g.power > 0) dt else -dt) / 0.225);
    } else {
        if (g.phase != .rolling or g.time >= 0.486) g.windup.raise = 0;
    }
    const launch = if (g.phase == .rolling) g.time else 0;
    const pull = d.ease(g.windup.raise) * (1 - d.ease((launch - 0.097) / 0.389));
    const flick = d.ease(launch / 0.097) * pull;
    const launchDir = d.norm(g.shotVelocity);
    for (0..g.players) |id| {
        if (id == g.localPlayer()) continue;
        if (g.phase == .returning and !g.seated(id)) continue;
        const age = if (g.phase == .arrive) table.arrivalAge(g, id) else r.arriveSeconds;
        if (age < 0) continue;
        const home = table.seat(id);
        const back = table.chairBack(g, id);
        const base = approach(home, id, back, age);
        const camera = d.scene.eye - base.p;
        if (camera[0] * camera[0] + camera[2] * camera[2] < 2.55 and camera[1] < 5.5) continue;
        const sit = d.ease((age - 1.03) / 0.53);
        const turn = d.dot(base.z, home.z);
        const active = g.player == id;
        const local = localPoint(base, target) * v(1, 0, 1);
        const seat = r.seats[id];
        const first = d.scene.out.count;
        d.shadow(base.move(0, 0.01, 0), 0.934, 0.735, 95);
        var motion = Motion{
            .gait = 0.63 * @sin(d.tau * d.ease((age - 0.39) / 0.61)),
            .sit = sit,
            .windup = if (active) pull else 0,
            .release = if (active) flick else 0,
            .charge = g.windup.tension,
            .push = v(d.dot(launchDir, base.x), 0, d.dot(launchDir, base.z)),
            .gaze = turn * 0.823 * d.norm(local)[0],
            .finger = localPoint(base, g.windup.contactPoint),
            .legs = d.ease((age - 0.935) / 0.34),
            .ledge = if (id >= 2) @abs(seat[0]) - r.halfW else @abs(seat[2]) - r.halfL,
        };
        if (g.phase == .arrive) {
            motion.finial = home.at(v(-0.859, 0.815, -0.969 - back));
            motion.grasp = d.ease((age - 0.11) / 0.22) * (1 - d.ease((age - 0.65) / 0.2));
            motion.gaze += 0.39 * motion.grasp;
            if (age < 1.99) carry(g, base, id, age, &motion);
            staging.wear(id, base, 1 - sit);
        }
        motion.gesture = switch (g.phase) {
            .returning => player.nudge(g, id),
            else => null,
        };
        if (motion.gesture) |move| {
            const to = localPoint(base, move.wrist.p);
            const planar = to * v(1, 0, 1);
            const extend = d.ease((to[2] - 0.46) / 1.57);
            const lift = d.ease((to[1] - 2.57) / 0.83);
            const far = d.ease((length(planar) - 1.42) / 2.22);
            const angle = @import("std").math.atan2(to[0], to[2]);
            // Make room beside the visor on the way up. Beyond a seated
            // reach, push off the cushion and lead with the right shoulder.
            const direction = d.norm(planar);
            const rise = 0.64 * far + 0.102 * lift * extend;
            motion.shift = v(0.61 * far * direction[0], rise, 0.041 * far * direction[2] - 0.061 * (1 - far)) * s(move.reach);
            motion.lead = direction * s((0.29 * far + 0.08) * move.reach);
            motion.turn = (angle + 0.68) * far * move.reach;
            motion.lean = move.reach * (0.104 + 0.215 * extend - 0.138 * lift + 0.174 * far);
            motion.tilt = -move.reach * (0.137 * to[0] * (1 - lift) * (1 - far) + 0.132 * lift);
            motion.gaze += (angle * (0.43 + 0.57 * far) - motion.gaze) * move.reach - motion.turn;
        }
        figure(base, id, g.clock, motion);
        if (age < 0.39) materialize(first, base, id, age);
    }
}

const linen = 0xe7c898;
const face = 0xeb9b64;
const cheek = 0xd06a45;
const hair = 0x582521;
const auburn = 0xa44a2b;
const vest = 0x285054;
const apron = 0x8f4930;

fn innkeeperFace(t: T, time: f32, smile: f32) void {
    // Ochre skin and a broad chestnut beard under a crooked wool bonnet.
    box(t, 1.023, 0.933, 0.939, face, .flat);
    rect(t, 0, -0.159, 0.075, 1.094, 0.436, 0.869, face, .flat);
    rect(t, 0, 0.123, -0.321, 1.102, 0.975, 0.573, hair, .cloth);
    rect(t, 0, 0.461, 0.015, 1.141, 0.237, 1.037, hair, .cloth);
    const bonnet = t.move(0.049, 0.517, 0).roll(-0.133);
    tube(bonnet.move(-0.058, 0.138, -0.047), 0.689, 0.621, 0.295, 10, vest, .cloth);
    tube(bonnet.move(-0.124, 0.311, -0.061), 0.622, 0.461, 0.13, 10, vest, .cloth);
    cyl(bonnet, 0.722, 0.133, 10, 0x233340, .cloth);
    cyl(bonnet.move(0, -0.061, 0), 0.736, 0.027, 10, 0xc48849, .cloth);
    const pin = bonnet.move(-0.334, 0.037, 0.605).yaw(-0.497);
    box(pin.roll(d.pi / 4), 0.182, 0.182, 0.069, gold, .brass);
    box(pin.move(0, 0, 0.046).roll(d.pi / 4), 0.086, 0.086, 0.034, 0x246d64, .metal);
    rect(t, 0, -0.42, 0.207, 1.018, 0.308, 0.872, hair, .cloth);
    rect(t, 0, -0.6, 0.295, 0.781, 0.203, 0.661, 0x722e21, .cloth);
    rect(t, 0, -0.721, 0.311, 0.45, 0.125, 0.498, hair, .cloth);
    const blink = @mod(time, 4.29) < 0.123;
    const lift = 0.035 * smile;
    const glint = @sin(time * 1.737) * 0.023;
    for (r.sides) |side| {
        const eye = t.move(side * 0.267, 0.093, 0.481);
        const brow = eye.move(0, 0.152 + 0.019 * @sin(time * 1.953) + lift, 0.047).roll(side * (-0.072 - 0.164 * smile));
        box(brow, 0.327, 0.094, 0.093, hair, .cloth);
        rect(brow, -side * 0.051, 0.053, 0.021, 0.176, 0.035, 0.058, auburn, .cloth);
        if (blink) {
            rect(eye, 0, 0, 0.027, 0.207, 0.035, 0.043, hair, .flat);
        } else {
            rect(eye, 0, 0, 0, 0.221, 0.134 - lift, 0.041, 0xffead6, .flat);
            rect(eye, -side * 0.026 + glint, 0, 0.031, 0.11, 0.142 - lift, 0.036, 0x382026, .ink);
            rect(eye, -side * 0.026 + glint + 0.012, 0.04, 0.052, 0.046, 0.045, 0.018, 0xffecc6, .lit);
            rect(eye, 0, 0.084 - lift * 0.5, 0.023, 0.25, 0.038, 0.064, hair, .flat);
        }
        rect(t, side * 0.36, -0.081 + lift, 0.509, 0.243, 0.084, 0.022, 0xde794f, .flat);
        rect(t, side * 0.588, -0.017, 0.02, 0.171, 0.309, 0.217, cheek, .flat);
        rect(t, side * 0.588, 0.033, 0.121, 0.126, 0.146, 0.041, face, .flat);
        rect(t, side * 0.519, 0.14, 0.073, 0.114, 0.59, 0.65, hair, .cloth);
        rect(t, side * 0.512, -0.233, 0.282, 0.175, 0.426, 0.461, 0x752c22, .cloth);
        for (0..3) |i| {
            const k = fl(i);
            rect(t, side * (0.49 - 0.09 * k), -0.309 - 0.08 * k, 0.562, 0.083, 0.323, 0.145, if (i == 1) 0x793427 else auburn, .cloth);
        }
        const moustache = t.move(side * 0.22, -0.19 + lift, 0.653).roll(side * (-0.143 + smile * 0.2));
        rect(moustache, 0, 0, 0, 0.438, 0.121, 0.145, 0x813322, .cloth);
        rect(moustache, side * 0.097, -0.047, 0.029, 0.314, 0.094, 0.114, auburn, .cloth);
        rect(moustache, side * 0.251, 0.033, 0.028, 0.106, 0.137, 0.103, 0xbe6231, .cloth);
        rect(t, side * 0.21, -0.285 + lift, 0.656, 0.089, 0.093, 0.029, 0x351720, .flat);
    }
    // Crooked nose, snaggletooth and one brass ear ring.
    rect(t, 0, 0.006, 0.545, 0.169, 0.292, 0.178, face, .flat);
    rect(t, 0, -0.094, 0.674, 0.277, 0.157, 0.212, 0xe58354, .flat);
    rect(t, -0.018, -0.048, 0.789, 0.143, 0.043, 0.025, 0xffb777, .flat);
    rect(t, 0, -0.325 + lift, 0.649, 0.417, 0.087 + 0.067 * smile, 0.042, 0x381921, .ink);
    rect(t, -0.04, -0.289 + lift, 0.679, 0.215, 0.054, 0.022, linen, .flat);
    rect(t, 0.127, -0.281 + lift, 0.679, 0.074, 0.061, 0.024, gold, .brass);
    rect(t, 0, -0.408 + lift, 0.645, 0.236, 0.057, 0.032, auburn, .cloth);
    d.arc(t.move(-0.616, -0.173, 0.112).pitch(d.pi / 2), 0.107, 0.036, 10, gold, .brass, 255, 0);
}

fn sleeve(base: T, shoulder: V, elbow: V, wrist: V) void {
    const upper = link(base, elbow, shoulder);
    const len = length(shoulder - elbow);
    tube(upper, 0.253, 0.332, len, 10, linen, .cloth);
    tube(upper.move(0, 0.477 * len, 0), 0.332, 0.226, 0.205, 10, linen, .cloth);
    const fore = link(base, wrist, elbow);
    const reach = length(elbow - wrist);
    tube(fore, 0.164, 0.215, reach, 9, face, .flat);
    // The rolled linen wraps over the elbow as it bends.
    tube(fore.move(0, 0.5 * reach, 0), 0.268, 0.213, 0.224, 10, linen, .cloth);
    tube(fore.move(0, 0.322 * reach, 0), 0.232, 0.285, 0.29, 10, linen, .cloth);
    cyl(fore.move(0, 0.362 * reach, 0), 0.291, 0.078, 10, 0xc3966b, .cloth);
    cyl(fore.move(0, 0.151 * reach, 0), 0.249, 0.056, 10, 0xffdb9b, .cloth);
    cyl(fore.move(0, -0.345 * reach, 0), 0.184, 0.126, 9, umber, .leather);
    cyl(fore.move(0, -0.295 * reach, 0), 0.186, 0.035, 9, gold, .brass);
}
fn palmOpen(t: T, side: f32, curl: f32) void {
    rect(t, 0, 0, 0.046, 0.412, 0.167, 0.324, face, .flat);
    box(t.move(-side * 0.219, 0.026, 0.086).yaw(-side * 0.654), 0.124, 0.133, 0.26, face, .flat);
    for (0..4) |j| {
        const k = fl(j);
        const f = t.move(side * (k - 1.5) * 0.102, 0, 0.171).yaw(side * (k - 1.5) * (0.12 - 0.064 * curl)).pitch(0.153 * curl);
        rect(f, 0, 0, 0.057, 0.094, 0.122, 0.131, face, .flat);
        const tip = f.move(0, 0, 0.122).pitch(0.731 * curl);
        rect(tip, 0, 0, 0.048, 0.088, 0.112, 0.154 - 0.021 * @abs(k - 1.3), face, .flat);
        if (j == 2) rect(f, 0, 0, 0.043, 0.107, 0.133, 0.041, gold, .brass);
    }
}

// The page steps up to the unoccupied corner. His left palm supports the
// tray while the right hand sweeps the table, then he withdraws below the rim.
pub fn server(g: *const r.Game) void {
    const t = g.time;
    const pose = staging.service(g, t);
    const lean = pose.lean;
    if (lean == 0) return;
    const sweep = pose.sweep;
    const reach = @sin(sweep * d.pi);
    const dir = pose.root.z[2];
    const root = pose.root;
    const torso = root.move(0, 2.75, 0.19 * lean).pitch(0.14 * lean);
    const livery = 0x23635b;
    tube(oval(torso, 0.73), 0.71, 0.6, 1.71, 12, livery, .cloth);
    cyl(oval(torso.move(0, -0.44, 0), 0.77), 0.754, 0.21, 12, umber, .leather);
    rect(torso, 0, 0.03, 0.48, 0.84, 1.39, 0.07, linen, .cloth);
    for (r.sides) |side| {
        const strap = torso.move(0.37 * side, 0.62, 0.43).roll(-side * 0.21);
        box(strap, 0.13, 0.51, 0.09, umber, .leather);
        cyl(strap.move(0, -0.13, 0.06).pitch(1.57), 0.055, 0.07, 8, gold, .brass);
    }
    cyl(torso.move(0, 0.97, 0), 0.274, 0.47, 10, face, .flat);
    tube(torso.move(0, 0.82, 0), 0.47, 0.34, 0.18, 10, 0xbd473a, .cloth);
    const head = torso.move(0, 1.48, 0.08).yaw((0.38 + 0.48 * (sweep - 0.5)) * dir).pitch(-0.18 + 0.20 * reach);
    cyl(head, 0.478, 0.87, 12, face, .flat);
    cyl(head.move(0, 0.37, 0), 0.53, 0.21, 12, umber, .cloth);
    for (r.sides) |side| {
        const eye = head.move(side * 0.191, 0, 0.432);
        box(eye, 0.077, 0.123, 0.068, black, .flat);
        box(eye.move(0, 0.14, 0).roll(side * 0.11), 0.21, 0.055, 0.058, umber, .flat);
        box(head.move(0.457 * side, 0.04, 0.05), 0.108, 0.27, 0.23, face, .flat);
    }
    rect(head, 0, -0.083, 0.49, 0.12, 0.14, 0.118, 0xd88057, .flat);
    rect(head, 0, -0.244, 0.476, 0.19, 0.05, 0.043, umber, .flat);
    const cap = head.move(0, 0.49, 0).roll(0.19);
    tube(cap, 0.565, 0.47, 0.263, 12, livery, .cloth);
    cyl(cap.move(0, -0.1, 0), 0.578, 0.09, 12, gold, .cloth);
    cyl(cap.move(0.12, 0.18, 0), 0.477, 0.141, 10, livery, .cloth);
    const wrist = v(-0.65, 3.012, 1.34 + lean * 0.25);
    sleeve(root, v(-0.55, 3.32, 0.13), v(-0.96, 2.6, 0.71), wrist);
    palmOpen(root.move(wrist[0], wrist[1], wrist[2]), -1, 0.31);
    const tray = pose.tray;
    cyl(tray, 0.95, 0.105, 20, umber, .wood);
    cyl(tray.move(0, 0.069, 0), 0.96, 0.064, 20, gold, .brass);
    cyl(tray.move(0, 0.107, 0), 0.88, 0.025, 20, 0x713033, .cloth);
    for (0..4) |j| if (t < staging.land(g, r.coinIndex(j)) - staging.flight) m.coin(staging.trayCoin(tray, j), j);
    const hand = v(0.13 + 1.24 * sweep, 3.52 + 0.29 * reach, 1.26 + 0.89 * reach);
    sleeve(root, v(0.57, 3.32, 0.17), v(1.06 + 0.28 * sweep, 2.94 + 0.32 * reach, 0.74 + 0.34 * reach), hand);
    palmOpen(root.move(hand[0], hand[1], hand[2]).roll(-reach * 0.34), 1, 0.41 * (1 - sweep));
}

pub fn keeper(base: T, time: f32, buy: f32, reply: f32) void {
    const reach = d.ease((buy - 0.95) / 0.3);
    const gather = d.ease((buy - 1.25) / 0.53);
    const tuck = d.ease((buy - 1.78) / 0.42);
    const paid = d.ease((buy - 2.41) / 0.28);
    const pocket = tuck - paid;
    const collect = reach - gather;
    const nod = @sin(d.pi * gather) + @sin(reply * d.pi) * @sin(reply * d.tau);
    const bounce = 0.025 * @sin(time * 2.184);
    const offer = d.ease((buy - 1.68) / 0.62) - d.ease((buy - 2.47) / 0.57);
    const torso = base.move(0, 1.923 + bounce, -0.226).pitch(0.045 + collect * 0.064 + 0.062 * offer);
    for (r.sides) |side| {
        box(base.move(side * 0.333, 0.985, -0.205), 0.552, 1.786, 0.524, 0x3e2b32, .cloth);
        box(base.move(side * 0.333, 0.144, -0.125), 0.569, 0.281, 0.815, umber, .leather);
    }
    tube(oval(torso.move(0, 0.521, 0), 0.72), 0.899, 0.778, 1.324, 12, vest, .cloth);
    tube(oval(torso.move(0, 1.22, 0), 0.728), 0.826, 0.466, 0.296, 10, linen, .cloth);
    cyl(oval(torso.move(0, 0.029, 0), 0.729), 0.917, 0.233, 12, umber, .leather);
    const bib = torso.move(0, 0.064, 0.632);
    rect(bib, 0, -0.272, 0, 1.42, 1.465, 0.093, apron, .leather);
    rect(bib, 0, 0.722, -0.05, 0.964, 0.707, 0.142, apron, .leather);
    rect(bib, 0, 0.405, 0.052, 1.386, 0.093, 0.039, 0xc7864c, .leather);
    for (r.sides) |side| {
        const strap = bib.move(side * 0.428, 0.884, 0.02).roll(-side * 0.173);
        box(strap, 0.135, 0.66, 0.062, 0xb1683e, .leather);
        rect(strap, 0, -0.191, 0.052, 0.081, 0.081, 0.039, gold, .brass);
        for (0..4) |j| rect(strap, 0, 0.104 * fl(j) - 0.092, 0.036, 0.022, 0.048, 0.021, linen, .cloth);
    }
    cyl(torso.move(0, 1.403, 0), 0.317, 0.449, 10, face, .flat);
    const chin = torso.move(0, 1.86, 0.015).yaw(-0.116 + 0.06 * @sin(time * 1.19) + 0.216 * collect + 0.174 * offer).pitch(0.048 + 0.198 * collect + 0.182 * nod - 0.035 * offer);
    innkeeperFace(chin, time, 0.448 + 0.552 * paid);

    // Take the bowl opposite the handle. The player's fingers close on
    // that handle before the keeper opens his palm and waves them on.
    const salute = d.ease((time - 3.21) / 0.53) * (1 - d.ease((time - 4.62) / 0.74));
    const wave = @sin(4.45 * time) * 0.13 * salute;
    const hold = d.ease((buy - 1.02) / 0.61) - d.ease((buy - 2.35) / 0.35);
    const mug = player.handoff(buy);
    const bowl = localPoint(base, mug.at(v(-0.438, -0.069, -0.141)));
    const free = v(-1.044 - 0.145 * salute + wave, 3.105 + 0.661 * salute, 0.72 - 0.114 * salute);
    const wrist = d.mix(free, bowl, hold) + v(-0.233, 0.119, 0) * s(@sin(hold * d.pi));
    const shoulder = localPoint(base, torso.at(v(-0.821, 1.139, 0.033)));
    const crook = (shoulder + wrist) * s(0.5) + v(-0.207, -0.055, -0.081);
    sleeve(base, shoulder, d.mix(v(-1.133, 2.86 + 0.14 * salute, 0.18), crook, hold), wrist);
    const palm = base.move(wrist[0], wrist[1], wrist[2]).yaw(-0.28 * hold).roll(2.75 + wave * 2.25 - 1.18 * hold).pitch(1.327 * salute);
    palmOpen(palm, -1, 0.316 * (1 - salute) + 0.524 * hold);

    // Follow the coins back to the lip, then turn the wrist across the apron.
    // Draw the elbow behind the cuff, leaving the fingers above the oak.
    const grip = v(0.2, 2.945, 1.368);
    const idle = v(0.862 + 0.24 * @sin(time * 1.4), 2.934 + 0.025 * @cos(time * 2.8) + 0.46 * @sin(reply * d.pi), 0.855 + 0.10 * @cos(time * 1.4));
    const take = d.mix(idle, grip, reach) + v(0, 0.173 * @sin(reach * d.pi), 0);
    const sweep = d.mix(take, v(0.13, 3.022, 0.701), gather);
    const stow = d.mix(sweep, v(0.58, 2.977, 0.692), tuck) + v(0, 0.104, 0.09) * s(@sin(d.pi * tuck));
    const hand = d.mix(stow, idle, paid);
    const elbow = v(1.104 - 0.398 * collect, 3.035 + 0.11 * collect, 0.367 + 0.516 * collect - 0.132 * pocket);
    sleeve(base, localPoint(base, torso.at(v(0.827, 1.14, 0.05))), elbow, hand);
    palmOpen(base.move(hand[0], hand[1], hand[2]).yaw(-0.208 - 0.48 * pocket).pitch(-0.10 * pocket), 1, 0.433 + 0.511 * (gather - paid));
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
    cyl(oval(base.move(0, 1.374, 0), 0.87), 0.605, 0.319, 9, 0x311e27, .leather);
    const head = body.move(0, 1.765, 0.125).yaw(0.29 * @sin(0.9 * beat) * (1 - lift)).pitch(0.088 + 0.051 * @sin(beat * 2) - 0.26 * sip);
    const mouth = localPoint(base, head.at(v(0, -0.155, 0.383)));
    const angle = -0.16 * lift - 0.57 * sip;
    const lip = mouth - (T{}).pitch(angle).dir(v(0, 0.484, -0.374) * s(0.63));
    const mugPos = d.mix(v(0.477, tableHeight + 0.306, 1.573), lip, lift) + v(0, 0.128 * @sin(lift * d.pi), 0);
    const cup = base.move(mugPos[0], mugPos[1], mugPos[2]).pitch(angle).scale(0.63);
    m.mug(cup);
    for (r.sides) |side| {
        rect(base, side * 0.294, 1.439, 0.468, 0.441, 0.41, 0.964, umber, .leather);
        rect(base, side * 0.313, 0.748, 0.965, 0.388, 1.479, 0.368, 0x311e27, .leather);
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
    tube(oval(body.move(0, 0.549, 0), 0.73), 0.664, 0.781, 1.163, 9, coat, .cloth);
    tube(body.move(0, 1.231, 0), 0.882, 0.398, 0.35, 9, coat, .cloth);
    for (0..5) |i| {
        const a = body.move((fl(i) - 2) * 0.25, 0.99, -0.519).roll((fl(i) - 2) * 0.088);
        rect(a, 0, -0.535, 0, 0.309, 1.444, 0.182, coat, .cloth);
        rect(a, 0, -1.174, -0.09, 0.309, 0.061, 0.044, 0xb88147, .cloth);
    }
    box(head, 0.798, 0.816, 0.716, face, .flat);
    rect(head, 0, 0, -0.245, 0.895, 0.826, 0.452, hair, .cloth);
    rect(head, 0, -0.04, 0.376, 0.116, 0.179, 0.124, face, .flat);
    rect(head, 0, -0.163, 0.37, 0.184, 0.038 + 0.052 * speech, 0.03, 0x7c3c30, .flat);
    const blink: f32 = if (@mod(beat, 3.73) < 0.14) 0.021 else 0.087;
    for (r.sides) |side| {
        rect(head, side * 0.177, 0.038, 0.37, 0.102, blink, 0.03, black, .ink);
        rect(head, side * 0.177, 0.123 + 0.025 * speech, 0.365, 0.162, 0.038, 0.028, hair, .cloth);
    }
    if (id == 0) {
        cyl(head.move(0, 0.24, 0), 0.771, 0.077, 9, umber, .leather);
        tube(head.move(0, 0.443, 0), 0.571, 0.448, 0.363, 9, umber, .leather);
        cyl(head.move(0, 0.336, 0), 0.567, 0.088, 9, apron, .cloth);
    } else {
        tube(head.move(0, 0.336, 0), 0.597, 0.411, 0.449, 8, coat, .cloth);
        tube(head.move(0, 0.616, -0.078), 0.44, 0.136, 0.216, 8, coat, .cloth);
        rect(head, 0, -0.033, -0.41, 0.923, 0.761, 0.313, coat, .cloth);
        for (r.sides) |side| rect(head, side * 0.416, 0, -0.014, 0.211, 0.818, 0.643, coat, .cloth);
    }
}
