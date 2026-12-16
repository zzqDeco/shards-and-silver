// The Silver Hart tables. Coordinates are measured from the playing surface,
// with the floor at -2.46 and both chair cushions and actors sharing -1.25.
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const T = d.T;
const box = d.box;
const bevel = m.bevel;
const rect = d.rect;
const cyl = d.cyl;
const fl = d.fl;

const walnut = 0x54291f;
const oak = 0x7c4026;
const shadow = 0x311b1d;
const steel = 0x3b4251;
const brass = 0xaf773b;
const gold = 0xd79d50;

pub fn seatOffset(age: f32) f32 {
    return 1.42 * d.ease((age - 0.65) / 0.65) * (1 - d.ease((age - 2.24) / 0.5));
}

pub fn slide(age: f32) f32 {
    return 1.52 * d.ease((age - 0.65) / 0.65) * (1 - d.ease((age - 1.6) / 0.6));
}

fn chair(t: T, player: usize) void {
    const color = ([_]u32{ 0x175657, 0x822831, 0x403365 })[player];
    const floor = t.move(0, -2.453, 0);
    d.shadow(floor, 1.18, 0.89, 90);
    for (r.sides) |x| {
        for (r.sides) |z| {
            const foot = t.move(0.76 * x, -1.992, 0.543 * z);
            box(foot, 0.172, 0.936, 0.172, walnut, .beam);
            rect(foot, 0, -0.378, 0, 0.208, 0.158, 0.208, steel, .metal);
            rect(foot, 0, -0.287, 0, 0.217, 0.042, 0.217, brass, .brass);
            d.shadow(t.move(0.76 * x, -2.449, 0.543 * z), 0.26, 0.26, 114);
        }
        rect(t, x * 0.76, -2.079, 0, 0.106, 0.11, 1.16, oak, .wood);
        rect(t, 0, -1.7, x * 0.608, 1.76, 0.221, 0.12, walnut, .wood);
        rect(t, 0, -1.759, x * 0.674, 1.54, 0.03, 0.015, brass, .brass);
    }
    bevel(t.move(0, -1.506, 0), 2.084, 0.221, 1.669, 0.053, oak, .wood);
    bevel(t.move(0, -1.325, 0), 2.02, 0.15, 1.58, 0.062, color, .leather);
    for (0..9) |i| rect(t, fl(i) * 0.216 - 0.864, -1.331, 0.791, 0.045, 0.043, 0.013, gold, .brass);
    // A dolly can pass through the player's own chair while sitting down.
    // Only the back is above the cushion and can obscure the play field.
    const back = t.move(0, -0.444, -0.9).pitch(-0.067);
    if (d.dot(d.eye - back.p, d.eye - back.p) < 2.26 and d.eye[1] < 1.18) return;
    for (r.sides) |x| {
        const post = back.move(x * 0.859, 0, 0);
        bevel(post, 0.193, 2.115, 0.198, 0.032, oak, .beam);
        rect(post, 0, 0.899, 0, 0.221, 0.151, 0.223, steel, .metal);
        cyl(post.move(0, 1.033, 0), 0.154, 0.062, 8, brass, .brass);
        d.tube(post.move(0, 1.128, 0), 0.135, 0.046, 0.14, 8, gold, .brass);
        rect(back, x * 0.492, -0.08, 0, 0.152, 1.5, 0.154, walnut, .beam);
    }
    bevel(back.move(0, 0.625, 0), 1.728, 0.415, 0.169, 0.044, oak, .wood);
    bevel(back.move(0, -0.035, 0), 0.452, 1.59, 0.142, 0.037, oak, .beam);
    bevel(back.move(0, -0.61, 0), 1.716, 0.213, 0.183, 0.041, walnut, .wood);
    // A single through-tenon carries the two faces of the seat plaque.
    bevel(back.move(0, 0.593, 0), 0.751, 0.642, 0.321, 0.054, steel, .metal);
    for (r.sides) |x| rect(back, 0.239 * x, 0.914, 0, 0.048, 0.012, 0.201, brass, .brass);
    for (r.sides) |side| {
        const panel = back.move(0, 0.593, 0.095 * side).yaw(if (side > 0) 0 else d.pi);
        rect(panel, 0, 0.137, 0, 1.45, 0.032, 0.022, brass, .brass);
        bevel(panel.move(0, 0, 0.043), 0.655, 0.557, 0.089, 0.037, brass, .brass);
        rect(panel, 0, 0, 0.092, 0.539, 0.463, 0.021, color, .leather);
        m.badge(panel.move(0, 0, 0.106).pitch(d.pi / 2), player, 0.036, r.colors[player]);
        for (r.sides) |x| rect(panel, 0.61 * x, -0.019, 0, 0.067, 0.067, 0.028, gold, .brass);
    }
}

fn joinery(t: T) void {
    // Trestle feet, tenons, diagonals and a through-stretcher.
    bevel(t.move(0, -1.895, 0), 10.218, 0.284, 0.293, 0.04, oak, .wood);
    for (r.sides) |side| {
        const end = t.move(side * 4.458, 0, 0);
        bevel(end.move(0, -0.665, 0), 0.832, 0.356, 6.651, 0.055, walnut, .wood);
        bevel(end.move(0, -2.222, 0), 0.891, 0.281, 6.353, 0.06, oak, .wood);
        bevel(end.move(0, -1.943, 0), 0.46, 0.351, 5.353, 0.041, walnut, .beam);
        rect(end, side * 0.525, -1.91, 0, 0.164, 0.427, 0.121, steel, .metal);
        for (r.sides) |z| {
            const leg = end.move(0, -1.452, z * 2.451);
            bevel(leg, 0.598, 1.492, 0.619, 0.082, oak, .beam);
            bevel(leg.move(0, -0.827, 0), 0.94, 0.362, 0.799, 0.059, walnut, .wood);
            d.shadow(end.move(0, -2.447, z * 2.451), 0.86, 0.761, 153);
            for ([_]f32{ -0.473, 0.414 }) |h| {
                bevel(leg.move(0, h, 0), 0.691, 0.195, 0.686, 0.031, steel, .metal);
                rect(leg, 0, h, 0.339 * z, 0.071, 0.071, 0.048, brass, .brass);
                rect(leg, 0.345 * side, h, 0, 0.048, 0.071, 0.071, brass, .brass);
            }
            box(leg.move(0, 0.109, -0.742 * z).pitch(-0.825 * z), 0.287, 1.765, 0.275, oak, .beam);
        }
        const apron = t.move(0, -0.611, side * 3.11);
        bevel(apron, 8.483, 0.42, 0.26, 0.04, walnut, .wood);
        rect(apron, 0, -0.138, side * 0.135, 8.182, 0.056, 0.044, oak, .wood);
        for (0..5) |i| {
            const pin = apron.move((fl(i) - 2) * 1.913, 0, side * 0.139);
            box(pin.roll(d.pi / 4), 0.233, 0.233, 0.038, steel, .metal);
            box(pin.move(0, 0, side * 0.03).roll(d.pi / 4), 0.098, 0.098, 0.053, brass, .brass);
        }
    }
}

fn corner(t: T, x: f32, z: f32) void {
    // Wrap a split brass harness around both faces of each corner.
    const a = t.move(x * 5.456, 0, z * 3.376);
    rect(a, 0, -0.217, z * 0.243, 0.507, 0.444, 0.044, steel, .metal);
    rect(a, x * 0.243, -0.217, 0, 0.044, 0.444, 0.507, steel, .metal);
    rect(a, -0.38 * x, -0.207, z * 0.242, 0.282, 0.271, 0.052, brass, .brass);
    rect(a, x * 0.242, -0.207, -0.38 * z, 0.052, 0.271, 0.282, brass, .brass);
    rect(a, -0.15 * x, -0.011, 0.072 * z, 0.78, 0.041, 0.346, steel, .metal);
    rect(a, 0.072 * x, -0.012, -0.15 * z, 0.346, 0.041, 0.78, steel, .metal);
    box(a.move(-0.107 * x, -0.008, -0.107 * z).yaw(d.pi / 4), 0.419, 0.039, 0.419, steel, .metal);
    for ([_]f32{ -0.108, 0.107 }) |shift| {
        box(a.move(shift, -0.202, 0.271 * z), 0.066, 0.072, 0.041, gold, .brass);
        box(a.move(0.271 * x, -0.202, shift), 0.041, 0.072, 0.066, gold, .brass);
    }
    for ([_]f32{ -0.461, 0.15 }) |shift| {
        cyl(a.move(x * shift, 0.013, z * 0.029), 0.043, 0.012, 6, gold, .brass);
        cyl(a.move(x * 0.029, 0.013, z * shift), 0.043, 0.012, 6, gold, .brass);
    }
    const seal = a.move(-0.071 * x, 0.014, -0.071 * z).yaw(d.pi / 4);
    box(seal, 0.227, 0.007, 0.227, brass, .brass);
    box(seal.move(0, 0.004, 0), 0.142, 0.004, 0.142, shadow, .leather);
    box(seal.move(0, 0.008, 0), 0.075, 0.007, 0.075, gold, .brass);
    // The border turns into two tapering fillets beyond each escutcheon.
    const quill = a.move(-0.489 * x, 0.004, -0.489 * z);
    box(quill.yaw(d.pi / 4), 0.127, 0.003, 0.127, brass, .inlay);
    rect(quill, -0.255 * x, 0, 0, 0.294, 0.003, 0.018, brass, .inlay);
    rect(quill, 0, 0, -0.255 * z, 0.018, 0.003, 0.294, brass, .inlay);
}

fn marquetry(t: T, variant: usize) void {
    // Stag medallion on oiled oak, falcon diamond on red heartwood.
    // Engraved marks stay dimmer than coin markers and the aiming guide.
    const bronze: u32 = if (variant == 0) 0xa58450 else 0xc76f36;
    if (variant == 0) {
        d.arc(t.move(0, 0.003, 0), 1.055, 0.034, 48, 0x61301f, .inlay, 255, 0);
        d.arc(t.move(0, 0.004, 0), 0.998, 0.019, 48, bronze, .inlay, 255, 0);
        d.arc(t.move(0, 0.003, 0), 0.792, 0.036, 40, 0x623321, .inlay, 255, 5);
    } else {
        for (0..4) |i| {
            const a = t.yaw((0.5 + fl(i)) * d.pi / 2);
            rect(a, 0.827, 0.003, 0, 0.051, 0.003, 1.617, 0x58221a, .inlay);
            rect(a, 0.751, 0.003, 0, 0.021, 0.003, 1.518, bronze, .inlay);
            rect(a, 0.956, 0.003, 0, 0.042, 0.003, 0.671, bronze, .inlay);
        }
    }
    for (0..8) |i| {
        const a = t.yaw(fl(i) * d.tau / 8);
        const len: f32 = if (i % 2 == 0) 1.32 else 1.126;
        const p = a.move(0, 0.005, 0);
        const tip = p.at(d.v(len, 0, 0));
        const start = p.at(d.v(0.822, 0, 0));
        const low = p.at(d.v(0.946, 0, 0.078));
        const high = p.at(d.v(0.946, 0, -0.078));
        d.quad(start, low, tip, high, 0x71381f, .inlay);
        box(a.move(0.942, 0.007, 0).yaw(d.pi / 4), 0.069, 0.003, 0.069, bronze, .inlay);
    }
    m.badge(t.move(0, 0.001, 0), variant, 0.097, if (variant == 0) 0x6b3925 else 0xa75931);
}

fn marks(t: T, origin: T, variant: usize) void {
    // Faded ale rings, scratches and pools of old candle wax cluster at the rim.
    for (r.maps[variant].mugs ++ [_]d.V{d.v(-4.84, 0, 3.39)}) |pos| {
        const p = origin.move(pos[0], 0.002, pos[2]);
        d.arc(p, 0.383, 0.045, 24, 0x683326, .wood, 206, 7);
        d.arc(p.move(0.014, 0.001, 0.02), 0.34, 0.018, 24, 0x773923, .wood, 210, 4);
    }
    for (0..3) |j| {
        const p = t.move(if (j == 0) -5.01 else 4.758, 0, fl(j) * 3.07 - 2.979);
        for (0..6) |k| {
            const chip = p.move(d.rand(31 * j + k) * 0.34 - 0.17, 0.002, d.rand(39 * j + k) * 0.27 - 0.16);
            cyl(chip, 0.015 + 0.042 * d.rand(k + 17), 0.006, 7, 0xd5a763, .wax);
        }
    }
    for (0..29) |i| {
        const scar = t.move(9.67 * (d.rand(i) - 0.5), 0.002, 6.142 * (d.rand(i + 93) - 0.5)).yaw(0.38 * (d.rand(i + 81) - 0.5));
        box(scar, 0.051 + 0.271 * d.rand(33 + i), 0.002, 0.011, if (i % 3 == 0) 0x5e281e else 0xae6335, .wood);
    }
}

pub fn table(origin: T, variant: usize, active: bool, arrival: f32, role: u8) void {
    // Stretch the original joinery in plan only. Seats and cup rings stay
    // in the same world frame as the actors and rigid bodies.
    var t = origin;
    t.x *= d.s(r.halfW / 5.7);
    t.z *= d.s(r.halfL / 3.62);
    const planks = [2][7]u32{
        .{ 0x935031, 0x8f4a2b, 0x8a4728, 0x91522e, 0x995734, 0x874528, 0x924f2c },
        .{ 0x77342c, 0x7b3326, 0x7f3828, 0x7f3525, 0x8b3c2a, 0x793027, 0x86372a },
    };
    const border: u32 = if (variant == 0) 0xba8c55 else 0xb36a3a;
    joinery(t);
    bevel(t.move(0, -0.339, 0), 11.337, 0.276, 7.172, 0.045, walnut, .wood);
    rect(t, 0, -0.218, 0, 11.354, 0.25, 7.142, shadow, .wood);
    for (0..10) |i| {
        const p = t.move(0, -0.134, fl(i) * 0.724 - 3.258);
        bevel(p, 11.4, 0.268, 0.715, 0.02, planks[variant][(i * 3 + 2) % 7], .oak);
        for (r.sides) |side| {
            rect(p, 5.405 * side, 0.131, 0, 0.086, 0.011, 0.086, shadow, .leather);
            cyl(p.move(5.405 * side, 0.138, 0), 0.029, 0.007, 6, brass, .brass);
        }
    }
    for (r.sides) |side| {
        rect(t, 0, -0.286, side * 3.59, 11.37, 0.056, 0.049, brass, .brass);
        rect(t, side * 5.684, -0.286, 0, 0.033, 0.056, 7.14, brass, .brass);
        rect(t, 0, 0.002, 3.222 * side, 10.69, 0.003, 0.032, border, .inlay);
        rect(t, 5.293 * side, 0.002, 0, 0.032, 0.003, 6.53, border, .inlay);
        for (r.sides) |end| corner(t, side, end);
        for (0..7) |j| {
            const pin = t.move((fl(j) - 3) * 1.426, 0.003, side * 3.369);
            box(pin.yaw(d.pi / 4), 0.087, 0.004, 0.087, shadow, .wood);
            box(pin.move(0, 0.003, 0).yaw(d.pi / 4), 0.042, 0.004, 0.042, gold, .inlay);
        }
    }
    marquetry(t, variant);
    marks(t, origin, variant);
    const age = if (active) arrival else 0;
    const north = if (role == 0) seatOffset(age) else 0;
    chair(origin.move(r.seats[0][0], 0, r.seats[0][2]).yaw(d.pi), 0);
    chair(origin.move(r.seats[1][0], 0, r.seats[1][2] - north), 1);
    const sideAge = age - 1.35;
    // Park the west table's chair under the top to leave the aisle clear.
    // It first pulls out, then slides sideways while the knight turns.
    const x = if (variant == 0) seatOffset(sideAge) else -1.18 * (1 - d.ease(sideAge / 0.65));
    const z = if (variant == 1) slide(sideAge) else 0;
    chair(origin.move(r.seats[2][0] + x, 0, r.seats[2][2] + z).yaw(-d.pi / 2), 2);
}
