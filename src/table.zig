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

// The chair, its knight and both hands share +Z towards the playing surface.
pub fn seat(id: usize) T {
    const forward = @import("journey.zig").inward(id);
    return .{ .p = r.seats[id] * d.v(1, 0, 1), .x = d.cross(d.Y, forward), .z = forward };
}

pub fn arrivalAge(g: *const r.Game, id: usize) f32 {
    return 1.67 + (g.time - r.arriveTime(g, id));
}

// The local lens and the arriving knight pass beside the pulled-out
// chair. Both use the same displacement when they settle onto the cushion.
pub fn chairBack(g: *const r.Game, id: usize) f32 {
    if (id == g.localPlayer()) {
        const retrace = g.phase == .returning and g.turningBack();
        if (g.phase == .walk or retrace) {
            const t = if (retrace) g.leftAt - g.time else g.time;
            return 1.22 * (d.ease((t - 0.56) / 0.37) - d.ease((t - 1.31) / 0.51));
        }
        if (g.phase == .returning and g.seated(id))
            return 1.22 * (d.ease((g.time - 1.25) / 0.37) - d.ease((g.time - 2.16) / 0.41));
        return 0;
    }
    if (g.phase != .arrive or id >= g.players) return 0;
    const age = arrivalAge(g, id);
    return 1.22 * (d.ease((age - 0.33) / 0.32) - d.ease((age - 1.24) / 0.32));
}

fn chair(t: T, player: usize) void {
    const color = ([_]u32{ 0x175657, 0x822831, 0x403365, 0x875419 })[player];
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
    const back = t.move(0, -0.444, -0.9).pitch(-0.067);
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
    const a = t.move(x * (r.halfW - 0.244), 0, z * (r.halfL - 0.244));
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

fn marquetry(t: T) void {
    // The inn keeps one inlaid stag table across layouts and rounds.
    const bronze: u32 = 0xa58450;
    d.arc(t.move(0, 0.003, 0), 1.055, 0.034, 48, 0x61301f, .inlay, 255, 0);
    d.arc(t.move(0, 0.004, 0), 0.998, 0.019, 48, bronze, .inlay, 255, 0);
    d.arc(t.move(0, 0.003, 0), 0.792, 0.036, 40, 0x623321, .inlay, 255, 5);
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
    m.badge(t.move(0, 0.001, 0), 0, 0.097, 0x6b3925);
}

// Shallow witness marks are drawn only on the oak. None is a physical prop.
fn cut(t: T, len: f32, depth: f32) void {
    const near = t.move(-len * 0.54, 0, 0).p;
    const far = t.move(len * 0.46, 0, -depth * 0.4).p;
    const line = t.move(0, 0, depth).p;
    d.quad(near, line, far, t.move(0.05 * len, 0, -depth * 0.28).p, 0x51271e, .wood);
    d.quad(near, t.move(-0.08 * len, 0, depth * 1.62).p, far, line, 0xc0824d, .wood);
}

fn split(t: T, len: f32) void {
    cut(t, len, 0.032);
    cut(t.move(-0.39 * len, 0.0005, -0.053).yaw(-0.21), 0.73, 0.014);
    // A pair of dark butterfly keys arrests the split. Each wing flares
    // away from the joint. The brass dowels are flush with the repair.
    for (r.sides) |s| {
        const key = t.move(0.18 * len * s, 0.001, 0).yaw(0.073 * s);
        for (r.sides) |dir| {
            const wing = key.yaw(if (dir < 0) d.pi else 0);
            d.quad(wing.move(-0.064, 0, 0).p, wing.move(-0.144, 0, 0.185).p, wing.move(0.144, 0, 0.185).p, wing.move(0.064, 0, 0).p, 0x4c281f, .wood);
            d.quad(wing.move(-0.045, 0.001, 0).p, wing.move(-0.112, 0.001, 0.162).p, wing.move(0.112, 0.001, 0.162).p, wing.move(0.045, 0.001, 0).p, 0xab6b36, .beam);
            cyl(wing.move(0, 0.002, 0.105), 0.033, 0.002, 7, 0x68422c, .wood);
        }
    }
}

fn spill(t: T, seed: usize) void {
    // Overlapping rings leave gaps where the tankard was lifted. Droplets
    // follow the grain towards the seam in the next board.
    const wet = t.move(0.085, 0, 0.036);
    d.shadow(wet, 0.495, 0.413, 51);
    d.shadow(wet.move(-0.34, 0.0005, 0.07), 0.272, 0.184, 38);
    for (0..27) |i| {
        const k = seed * 73 + i;
        const angle = fl(i) * d.tau / 27;
        const edge = wet.yaw(angle);
        if (d.rand(k) < 0.19) continue;
        const w = 0.016 + d.rand(k + 12) * 0.048;
        rect(edge, 0.344, 0.001, 0, w, 0.001, 0.089, if (i % 4 == 0) 0x884229 else 0x622e20, .wood);
    }
    d.arc(t.move(-0.071, 0.001, 0.098), 0.39, 0.023, 27, 0x593222, .wood, 174, 5);
    for (0..9) |i| {
        const k = seed * 17 + i;
        const p = wet.move(0.38 + 0.58 * d.rand(k), 0.0015, d.rand(k + 33) * 0.46 - 0.19);
        const size = 0.022 + d.rand(k + 18) * 0.062;
        d.shadow(p, size * 1.4, size, 91);
    }
}

fn marks(t: T) void {
    const surface = t.move(0, 0.002, 0);
    split(surface.move(-4.58, 0, 0.904), 2.99);
    split(surface.move(3.86, 0, -2.72), 2.18);
    for (r.maps[0].mugs ++ [_]d.V{ d.v(-5.31, 0, 3.07), d.v(4.45, 0, 2.69), d.v(-3.88, 0, -2.86) }, 0..) |pos, i| {
        spill(surface.move(pos[0], 0, pos[2]).yaw(0.06 + fl(i) * 2.5), i);
    }
    // Old tally notches are cut into the rail by the left elbow.
    for (0..2) |i| {
        const row = surface.move(-2.14 + 0.66 * fl(i), 0, r.halfL - 0.765);
        for (0..4) |j| cut(row.move(fl(j) * 0.116, 0, 0).yaw(1.27 + d.rand(j + i) * 0.25), 0.238 + 0.089 * d.rand(j), 0.024);
        if (i == 0) cut(row.move(0.186, 0.001, 0).yaw(-0.38), 0.622, 0.025);
    }
    for ([_]d.V{ d.v(2.56, 0, 0.21), d.v(-2.80, 0, 2.38), d.v(-4.95, 0, -1.67), d.v(2.34, 0, -3.66), d.v(5.59, 0, 0.96) }, 0..) |pos, j| {
        const cluster = surface.move(pos[0], 0, pos[2]).yaw(d.rand(67 + j) - 0.66);
        for (0..7) |i| {
            const k = 71 * j + i;
            const at = cluster.move(d.rand(k) - 0.4, 0.0002 * fl(i), 0.71 * (d.rand(k + 11) - 0.5));
            cut(at.yaw(0.24 * (d.rand(k + 17) - 0.5)), 0.105 + 0.79 * d.rand(k + 91), 0.008 + 0.019 * d.rand(k + 8));
        }
    }
}

fn tabletop(t: T) void {
    const w = r.halfW;
    const l = r.halfL;
    const planks = [_]u32{ 0x995837, 0x8b4a2d, 0x844126, 0x91522e, 0x9c5b36, 0x7e4229, 0x924f2c };
    const border: u32 = 0xba8c55;
    joinery(t);
    bevel(t.move(0, -0.339, 0), 2 * w - 0.08, 0.276, 2 * l - 0.086, 0.045, walnut, .wood);
    rect(t, 0, -0.218, 0, 2 * w - 0.057, 0.25, 2 * l - 0.122, shadow, .wood);
    const pitch = l * 0.2;
    for (0..10) |i| {
        const p = t.move(0, -0.134, (fl(i) - 4.5) * pitch);
        bevel(p, 2 * w, 0.268, pitch - 0.012, 0.022, planks[(i * 3 + 2) % planks.len], .oak);
        for (r.sides) |side| {
            const pin = p.move((w - 0.368) * side, 0.131, 0);
            box(pin, 0.113, 0.011, 0.113, shadow, .leather);
            cyl(pin.move(0, 0.007, 0), 0.038, 0.007, 6, brass, .brass);
            // Pale fibres show through where sleeves polish the bevel.
            for (0..7) |j| {
                const k = i * 23 + j;
                const x = (w - 0.54 - 1.25 * d.rand(k)) * side;
                rect(p, x, 0.1345, (pitch * 0.5 - 0.044 - 0.053 * d.rand(k + 11)), 0.082 + 0.47 * d.rand(k + 90), 0.001, 0.022, if (j % 3 == 0) 0x65341f else 0xb37341, .wood);
            }
        }
    }
    for (r.sides) |side| {
        rect(t, 0, -0.286, side * (l - 0.035), 2 * w - 0.04, 0.056, 0.049, brass, .brass);
        rect(t, side * (w - 0.035), -0.286, 0, 0.056, 0.056, 2 * l - 0.09, brass, .brass);
        rect(t, 0, 0.002, (l - 0.50) * side, 2 * w - 0.93, 0.003, 0.037, border, .inlay);
        rect(t, (w - 0.506) * side, 0.002, 0, 0.037, 0.003, 2 * l - 0.93, border, .inlay);
        for (r.sides) |end| corner(t, side, end);
        for (0..7) |j| {
            const pin = t.move((fl(j) - 3) * w * 0.25, 0.003, (l - 0.30) * side);
            box(pin.yaw(d.pi / 4), 0.103, 0.004, 0.103, shadow, .wood);
            box(pin.move(0, 0.003, 0).yaw(d.pi / 4), 0.051, 0.004, 0.051, gold, .inlay);
        }
    }
    marquetry(t);
    marks(t);
}

pub fn lobby(index: usize) void {
    const desk = @import("inn.zig").desks[index];
    tabletop(desk.stage);
    const leather: u32 = if (index == 0) 0x175657 else 0x822831;
    for (desk.chairs()) |seatMark| {
        const p = seatMark.pos;
        @import("hall.zig").stool(d.tr(p[0], p[1], p[2]).yaw(seatMark.yaw).scale(0.86), leather);
    }
    const tag = desk.stage.move(r.halfW - 1.14, 0.02, 0).yaw(d.pi / 2);
    bevel(tag, 1.76, 0.042, 1.10, 0.04, brass, .brass);
    rect(tag, 0, 0.024, 0, 1.64, 0.014, 0.99, leather, .leather);
    for (0..index + 1) |i| {
        const x = (fl(i) - fl(index) * 0.5) * 0.55;
        rect(tag, x, 0.04, 0, 0.14, 0.02, 0.66, 0xffdf92, .brass);
        for (r.sides) |end| rect(tag, x, 0.04, 0.33 * end, 0.40, 0.02, 0.09, 0xffdf92, .brass);
    }
}

pub fn table(g: *const r.Game) void {
    tabletop(.{});
    for (0..r.seats.len) |id| chair(seat(id).move(0, 0, -chairBack(g, id)), id);
}
