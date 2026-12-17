// The Argent Hart inn. +Z faces the table. All poses share a floor-space rig.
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
const iron = 0x333f56;
const edge = 0xa2bed3;
const gold = 0xdba55c;
const umber = 0x522f2a;
const plates = [_]u32{ 0x62758d, 0x748399, 0x4c6285, 0x877654 };
const cloaks = [_]u32{ 0x156767, 0xac3422, 0x4c4291, 0xb16b17 };
const hipHeight = 1.957;
const hipDrop = hipHeight - (@import("hall.zig").stoolHeight * inn.stoolScale + 0.28);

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
        const ankle = v(side * 0.39, 0.1855 + 0.13 * @max(stride, 0), 1.13 * sit + 0.59 * stride);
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
    const plume: [3]u32 = switch (id) {
        0 => .{ 0x1c6967, 0x42b391, 0x17424a },
        1 => .{ 0xc12a1e, 0xff6532, 0x801e29 },
        3 => .{ 0xc37918, 0xffce61, 0x814019 },
        else => unreachable, // The Raven wears the winged helm above.
    };
    cyl(arch, 0.206, 0.175, 8, iron, .metal);
    cyl(arch.move(0, 0.085, 0), 0.222, 0.053, 8, gold, .brass);
    // A parted plume. The tips lag behind the roots when it springs back.
    for (0..14) |i| {
        const k = fl(i) / 13;
        const wave = @sin(k * 2.9);
        const u = arch.move(k * (0.711 + 0.085 * @sin(time * 2 - k)), 0.122 + 0.569 * wave - 0.218 * k, -0.9 * k);
        const h = 0.294 + wave * 0.09 - k * 0.135;
        box(u, 0.207 + 0.087 * wave, h, 0.153, plume[0], .cloth);
        rect(u, 0.017, 0.089, 0.019, 0.152, 0.114, 0.165, plume[1], .cloth);
        if (i % 3 != 0) rect(u, -0.066, -0.093, 0, 0.155, 0.136, 0.115, plume[2], .cloth);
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
    handle: T = .{},
    hold: f32 = 0,
    serve: f32 = 0,
    lean: f32 = 0,
    tilt: f32 = 0,
};
pub fn localPoint(base: T, p: V) V {
    const a = p - base.p;
    return v(d.dot(a, base.x), d.dot(a, base.y), d.dot(a, base.z));
}
fn arm(base: T, body: T, id: usize, side: f32, a: Motion) void {
    const steel = plates[id];
    const acting = (side < 0) == (a.finger[0] < 0);
    const point = if (acting) a.windup else 0;
    const reach = if (acting) a.release else 0;
    const socket = body.move(side * 0.949, 1.204, 0.016);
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
    const idle = v(side * 0.813, 2.649, inn.stoolGap - 0.148);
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
    const grip = if (side > 0) a.hold else 0;
    if (grip > 0) {
        const release = @sin(d.pi * grip);
        hand = d.mix(hand, localPoint(base, a.handle.p), grip) + v(0, 0.172 * release, -0.325 * release);
        const bent = (hand + shoulder) * s(0.5) + v(0.132 * side, -0.413 + 0.52 * a.serve, -0.23);
        elbow = d.mix(elbow, bent, grip);
        forward = d.norm(d.mix(forward, -d.norm(a.handle.z), grip));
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
    const palm = T{ .p = base.at(hand), .x = d.cross(d.Y, forward), .y = base.y, .z = forward };
    const bend = (1.1 * (1 - a.sit) + angle * point) * (1 - grip);
    gauntlet(palm.pitch(bend).roll(-side * d.pi * 0.5 * grip), id, side, point, grip);
}

fn figure(base: T, id: usize, time: f32, a: Motion) void {
    const breath = @sin(time * 2.079 + fl(id) * 2);
    const hip = v(0, hipHeight - hipDrop * a.sit - 0.047 * @abs(a.gait), 0);
    const lean = 0.067 * a.sit + 0.28 * a.sit * (1 - a.sit) + 0.234 * a.windup + 0.067 * a.release + a.lean;
    const twist = 0.162 * a.gait - (0.285 * a.windup + 0.28 * a.serve) * a.gaze + 0.017 * @sin(time * 1.379);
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

fn carry(g: *const r.Game, base: T, id: usize, age: f32, motion: *Motion) void {
    const carried = base.at(v(0.828, 3.244 + 0.036 * motion.gait, 1.203 + 0.061 * motion.gait));
    const anchor = staging.inRoom(g, r.cupAnchor(g.table, id));
    const set = d.ease(1 + (age - r.cupLanding) / 0.49);
    const axis = d.norm(d.mix(base.dir(v(-0.765, 0, -0.644)), d.norm(anchor.x), set));
    const cup = (T{
        .p = d.mix(carried, anchor.p, set) + v(0, 0.237 * @sin(set * d.pi), 0),
        .x = axis,
        .z = d.cross(axis, d.Y),
    }).scale(inn.tableScale);
    // Jolt takes the mug at r.arriveTime. Keep following its handle while
    // the gauntlet uncurls, even after the physics body becomes visible.
    if (!g.seated(id)) m.mug(cup);
    motion.handle = cup.move(0.654, 0.22, 0.12);
    motion.hold = 1 - d.ease((age - r.cupLanding) / r.cupRelease);
    motion.serve = d.ease((age - 1.19) / 0.41) * motion.hold;
    const aside = localPoint(base, anchor.p)[0];
    motion.gaze += 0.285 * aside * motion.serve;
    motion.lean = 0.15 * motion.serve;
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
    const stage = r.stage(g);
    const target = if (g.phase == .aim or g.phase == .rolling) stage.at(g.bodies[g.player].pos()) else stage.p;
    if (g.phase == .aim and g.player != g.localPlayer()) {
        if (g.power > 0) {
            g.windup.contactPoint = target + stage.dir(g.strike + v(0, 0.116, 0));
            g.windup.tension = g.power;
        }
        g.windup.raise = d.clamp(g.windup.raise + (if (g.power > 0) dt else -dt) / 0.225);
    } else {
        if (g.phase != .rolling or g.time >= 0.486) g.windup.raise = 0;
    }
    const launch = if (g.phase == .rolling) g.time else 0;
    const pull = d.ease(g.windup.raise) * (1 - d.ease((launch - 0.097) / 0.389));
    const flick = d.ease(launch / 0.097) * pull;
    const launchDir = d.norm(stage.dir(g.shotVelocity));
    const arriving = g.phase == .arrive or (g.phase == .returning and g.leftFrom == .arrive);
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
            .release = if (active) flick else 0,
            .charge = g.windup.tension,
            .push = v(d.dot(launchDir, base.x), 0, d.dot(launchDir, base.z)),
            .gaze = turn * 0.823 * d.norm(local)[0],
            .finger = localPoint(base, g.windup.contactPoint),
            .legs = d.ease((age - 0.52) / 0.33),
        };
        if (arriving) {
            if (age < r.cupLanding + r.cupRelease) carry(g, base, id, age, &motion);
            staging.wear(id, base.move(0, hipHeight - hipDrop * sit, 0), 1 - sit);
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

fn innkeeperFace(t: T, time: f32, act: Act) void {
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
    const blink = @mod(time, 4.29) < 0.123 and act.glare < 0.5;
    const smile = act.smile;
    const lift = 0.035 * smile - 0.035 * act.glare;
    const glint = @sin(time * 1.737) * 0.023 + 0.044 * act.eyes;
    for (r.sides) |side| {
        const eye = t.move(side * 0.267, 0.093, 0.481);
        const brow = eye.move(0, 0.152 + 0.019 * @sin(time * 1.953) + lift, 0.047).roll(side * (-0.072 - 0.164 * smile + 0.46 * act.glare));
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
        const moustache = t.move(side * 0.22, -0.19 + lift + 0.032 * act.voice, 0.653).roll(side * (-0.143 + smile * 0.2));
        rect(moustache, 0, 0, 0, 0.438, 0.121, 0.145, 0x813322, .cloth);
        rect(moustache, side * 0.097, -0.047, 0.029, 0.314, 0.094, 0.114, auburn, .cloth);
        rect(moustache, side * 0.251, 0.033, 0.028, 0.106, 0.137, 0.103, 0xbe6231, .cloth);
        rect(t, side * 0.21, -0.285 + lift, 0.656, 0.089, 0.093, 0.029, 0x351720, .flat);
    }
    // Crooked nose, snaggletooth and one brass ear ring.
    rect(t, 0, 0.006, 0.545, 0.169, 0.292, 0.178, face, .flat);
    rect(t, 0, -0.094, 0.674, 0.277, 0.157, 0.212, 0xe58354, .flat);
    rect(t, -0.018, -0.048, 0.789, 0.143, 0.043, 0.025, 0xffb777, .flat);
    rect(t, 0, -0.325 + lift - 0.031 * act.voice, 0.649, 0.417, 0.087 + 0.067 * smile + 0.13 * act.voice, 0.042, 0x381921, .ink);
    rect(t, -0.04, -0.289 + lift, 0.679, 0.215, 0.054, 0.022, linen, .flat);
    rect(t, 0.127, -0.281 + lift, 0.679, 0.074, 0.061, 0.024, gold, .brass);
    rect(t, 0, -0.408 + lift - 0.09 * act.voice, 0.645, 0.236, 0.057, 0.032, auburn, .cloth);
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
    fingers(t, side, curl, 0);
}

fn fingers(t: T, side: f32, flex: f32, point: f32) void {
    rect(t, 0, 0, 0.046, 0.412, 0.167, 0.324, face, .flat);
    box(t.move(-side * 0.219, 0.026, 0.086).yaw(-side * 0.654), 0.124, 0.133, 0.26, face, .flat);
    for (0..4) |j| {
        const k = fl(j);
        const curl = flex * (1 - point) + if (j == 0) 0 else 1.95 * point;
        const f = t.move(side * (k - 1.5) * 0.102, 0, 0.171).yaw(side * (k - 1.5) * (0.12 - 0.064 * curl)).pitch(0.153 * curl);
        rect(f, 0, 0, 0.057, 0.094, 0.122, 0.131, face, .flat);
        const tip = f.move(0, 0, 0.122).pitch(0.731 * curl);
        rect(tip, 0, 0, 0.048, 0.088, 0.112, 0.154 - 0.021 * @abs(k - 1.3), face, .flat);
        if (j == 2) rect(f, 0, 0, 0.043, 0.107, 0.133, 0.041, gold, .brass);
    }
}

const spruce = 0x20665f;

fn pageHead(head: T, blink: bool, act: Act) void {
    tube(oval(head.move(0, -0.13, 0), 0.91), 0.351, 0.516, 0.56, 12, face, .flat);
    cyl(oval(head.move(0, 0.192, 0), 0.93), 0.515, 0.38, 12, face, .flat);
    cyl(head.move(0, 0.09, -0.18), 0.405, 0.674, 12, hair, .flat);
    for (r.sides) |side| {
        const eye = head.move(side * 0.187, 0.014, 0.409).yaw(side * 0.265);
        const h: f32 = if (blink) 0.025 else 0.124;
        box(eye, 0.131, h, 0.065, linen, .flat);
        box(eye.move(-side * 0.018 + 0.026 * act.eyes, 0, 0.027), 0.078, h, 0.049, black, .flat);
        box(eye.move(0, 0.112 + 0.044 * act.smile * side, 0.012).roll(side * (0.18 - 0.4 * act.smile)), 0.202, 0.052, 0.066, umber, .flat);
        box(eye.move(0.048 * side, -0.143, -0.013), 0.169, 0.068, 0.055, cheek, .flat);
        box(head.move(0.481 * side, 0.01, 0.022), 0.126, 0.209, 0.187, face, .flat);
        box(head.move(0.442 * side, 0.147, 0.222), 0.118, 0.383, 0.176, auburn, .flat);
        box(head.move(0.105 * side, -0.222, 0.358).roll(side * 0.3), 0.111, 0.041, 0.062, umber, .flat);
    }
    rect(head, 0, -0.058, 0.461, 0.135, 0.147, 0.133, 0xdd8052, .flat);
    rect(head, 0, -0.233 - 0.032 * act.voice, 0.383, 0.125 + 0.057 * act.smile, 0.05 + 0.099 * act.voice, 0.048, umber, .flat);
    for (0..5) |j| {
        const lock = head.yaw((fl(j) - 2) * 0.418).move(0, 0.31, 0.456).roll(-0.32);
        box(lock, 0.225, 0.177 + 0.132 * d.rand(j), 0.123, if (j % 2 == 0) auburn else hair, .flat);
    }
    // Soft folded cap with a turned band, a brass clasp and a linen sprig.
    const cap = head.move(0, 0.48, -0.018).roll(0.12);
    tube(cap, 0.602, 0.558, 0.211, 14, 0x123939, .cloth);
    cyl(cap.move(0, -0.064, 0), 0.608, 0.033, 14, gold, .brass);
    tube(cap.move(-0.077, 0.202, -0.052).roll(0.14), 0.664, 0.47, 0.292, 12, spruce, .cloth);
    cyl(cap.move(-0.284, 0.335, -0.142), 0.306, 0.132, 10, spruce, .cloth);
    const clasp = cap.move(-0.389, 0.018, 0.466).yaw(-0.65);
    cyl(clasp.pitch(d.pi / 2), 0.11, 0.075, 8, gold, .brass);
    for (0..4) |j| {
        const plume = clasp.roll(0.51 + 0.11 * fl(j));
        rect(plume, 0, 0.161 + fl(j) * 0.108, -0.066, 0.123, 0.17, 0.047, if (j == 3) gold else linen, .cloth);
    }
}

fn servingTray(g: *const r.Game, tray: T, elapsed: f32) void {
    tube(tray, 0.845, 1.069, 0.177, 24, umber, .wood);
    cyl(tray.move(0, 0.083, 0), 1.083, 0.068, 24, gold, .brass);
    cyl(tray.move(0, 0.12, 0), 0.977, 0.023, 24, 0x772c3b, .cloth);
    d.arc(tray.move(0, 0.134, 0), 0.915, 0.028, 32, 0xfbc975, .brass, 255, 4);
    for (0..12) |j| {
        const panel = tray.yaw(d.tau * fl(j) / 12);
        rect(panel, 0, 0.133, 1.036, 0.551, 0.073, 0.072, umber, .wood);
        box(panel.move(0, 0.125, 1.074).roll(0.785), 0.081, 0.081, 0.032, gold, .brass);
    }
    for (r.sides) |side| {
        for (r.sides) |end| rect(tray, 1.099 * side, 0.122, 0.217 * end, 0.226, 0.071, 0.074, gold, .brass);
        rect(tray, 1.221 * side, 0.12, 0, 0.099, 0.101, 0.484, umber, .leather);
    }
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
        box(root.move(foot[0], foot[1], foot[2] + 0.138), 0.464, 0.331, 0.73, umber, .leather);
    }
    tube(oval(torso, 0.736), 0.783, 0.677, 1.67, 12, spruce, .cloth);
    cyl(oval(torso.move(0, -0.393, 0), 0.789), 0.801, 0.235, 12, umber, .leather);
    const bib = torso.move(0, -0.096, 0.568);
    rect(bib, 0, 0.25, 0, 0.811, 0.848, 0.067, linen, .cloth);
    for (0..5) |i| {
        const fold = bib.move((fl(i) - 2) * 0.198, -0.832, 0).roll((fl(i) - 2) * 0.063);
        rect(fold, 0, 0, 0, 0.278, 0.96, 0.081, if (i % 2 == 0) linen else 0xca9565, .cloth);
        rect(fold, 0, -0.367, 0.044, 0.262, 0.059, 0.037, 0x992d31, .cloth);
    }
    rect(bib, 0, -0.297, 0.046, 0.304, 0.212, 0.074, gold, .brass);
    rect(bib, 0, -0.297, 0.085, 0.182, 0.103, 0.051, umber, .leather);
    for (r.sides) |side| {
        const strap = torso.move(0.397 * side, 0.624, 0.491).roll(-side * 0.21);
        box(strap, 0.117, 0.511, 0.097, umber, .leather);
        cyl(strap.move(0, -0.13, 0.065).pitch(1.57), 0.061, 0.07, 8, gold, .brass);
    }
    cyl(torso.move(0, 0.976, 0), 0.274, 0.52, 10, face, .flat);
    tube(torso.move(0, 0.902, 0), 0.506, 0.362, 0.254, 12, 0xbd473a, .cloth);
    box(torso.move(0.224, 0.703, 0.552).roll(0.43), 0.206, 0.519, 0.159, 0xb53932, .cloth);
    return torso;
}

fn carryTray(g: *const r.Game, root: T, torso: T, tray: T, elapsed: f32) void {
    const wrist = localPoint(root, tray.at(v(-0.147, -0.203, -0.186)));
    sleeve(root, localPoint(root, torso.at(v(-0.56, 0.571, 0.13))), v(-0.968, 2.99, 0.71), wrist);
    palmOpen(tray.move(-0.147, -0.203, -0.186).scale(1.0 / staging.trayScale), -1, 0.16);
    servingTray(g, tray, elapsed);
}

pub fn attendant(g: *const r.Game, root: T, act: Act, tray: ?T) void {
    const torso = pageBody(root, act.step, act.lean, act.crouch);
    const head = torso.move(0, 1.481, 0.12).yaw(act.yaw).pitch(act.pitch).scale(1.08);
    pageHead(head, @mod(g.clock, 3.82) < 0.105, act);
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
    pageHead(head, elapsed > 1.27 and elapsed < 1.36, .{});
    carryTray(g, root, torso, staging.inRoom(g, pose.tray), elapsed);
    const hand = v(0.221 + 1.094 * sweep, 3.846 + 0.361 * reach, 1.121 + 0.84 * reach);
    sleeve(root, localPoint(root, torso.at(v(0.55, 0.561, 0.13))), v(1.017 + 0.28 * sweep, 3.382 + 0.32 * reach, 0.74 + 0.34 * reach), hand);
    palmOpen(root.move(hand[0], hand[1], hand[2]).roll(-reach * 0.51), 1, 0.41 * (1 - sweep));
}

pub fn keeper(base: T, time: f32, atTable: bool, reply: f32, greeting: f32) void {
    drawKeeper(base, time, atTable, reply, null, greeting);
}

pub fn host(base: T, time: f32, act: Act) void {
    drawKeeper(base, time, true, 0, act, 0);
}

fn drawKeeper(base: T, time: f32, atTable: bool, reply: f32, action: ?Act, greeting: f32) void {
    const nod = @sin(reply * d.pi) * @sin(reply * d.tau);
    const act = action orelse Act{ .yaw = -0.116 + 0.06 * @sin(time * 1.19), .pitch = 0.048 + 0.182 * nod, .smile = if (atTable) 1 else 0.448, .voice = greeting };
    const bounce = 0.025 * @sin(time * 2.184) + 0.072 * @abs(act.step);
    const torso = base.move(0, 1.923 + bounce - 0.89 * act.crouch, -0.226 + 0.12 * act.lean).pitch(0.045 + 0.18 * act.lean + 1.35 * act.crouch);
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
        box(base.move(side * 0.333, 0.144 + lift, -0.125 + 0.43 * stride), 0.569, 0.281, 0.815, umber, .leather);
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
    const chin = torso.move(0, 1.86, 0.015).yaw(act.yaw).pitch(act.pitch);
    innkeeperFace(chin, time, act);
    if (action != null) {
        for (r.sides, act.hands) |side, hand| gesture(base, localPoint(base, torso.at(v(side * 0.821, 1.139, 0.033))), side, hand);
        return;
    }

    // A single greeting as the door opens, then a nod at check-in.
    const salute = d.ease((time - 3.21) / 0.53) * (1 - d.ease((time - 4.62) / 0.74));
    const wave = @sin(4.45 * time) * 0.13 * salute;
    const wrist = v(-1.044 - 0.145 * salute + wave, 3.105 + 0.661 * salute, 0.72 - 0.114 * salute);
    const shoulder = localPoint(base, torso.at(v(-0.821, 1.139, 0.033)));
    sleeve(base, shoulder, v(-1.133, 2.86 + 0.14 * salute, 0.18), wrist);
    const palm = base.move(wrist[0], wrist[1], wrist[2]).roll(2.75 + wave * 2.25).pitch(1.327 * salute);
    palmOpen(palm, -1, 0.316 * (1 - salute));

    const idle = v(0.862 + 0.24 * @sin(time * 1.4), 2.934 + 0.025 * @cos(time * 2.8) + 0.46 * @sin(reply * d.pi), 0.855 + 0.10 * @cos(time * 1.4));
    sleeve(base, localPoint(base, torso.at(v(0.827, 1.14, 0.05))), v(1.104, 3.035, 0.367), idle);
    palmOpen(base.move(idle[0], idle[1], idle[2]).yaw(-0.208), 1, 0.433);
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
