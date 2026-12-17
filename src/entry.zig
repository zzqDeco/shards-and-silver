const layout = @import("layout.zig");
// South entrance to the Argent Hart. The exterior faces +Z. The door and
// the traveller's hand share the same hinge in journey.zig.
const d = @import("draw.zig");
const m = @import("models.zig");
const r = @import("rules.zig");
const journey = @import("journey.zig");
const T = d.T;
const box = d.box;
const rect = d.rect;
const cyl = d.cyl;
const fl = d.fl;
const pi = d.pi;
const black = 0x201729;
const iron = 0x344156;
const brass = 0xbc7637;
const gold = 0xedb35d;
const timber = 0x492321;
const powder = 0xe6f2ff;
const ice = 0x92b3d5;
const stone = [_]u32{ 0x685a62, 0x64525a, 0x685258, 0x756468, 0x786368, 0x605366 };

fn hinge(t: T, length: f32) void {
    rect(t, length * 0.5, 0, 0, length, 0.17, 0.057, iron, .metal);
    rect(t, length * 0.5, 0.066, 0.029, length - 0.027, 0.021, 0.013, 0x7c8695, .metal);
    box(t.move(length, 0, 0).roll(pi / 4), 0.222, 0.222, 0.069, iron, .metal);
    for ([_]f32{ 0.176, 0.72, length }) |x|
        box(t.move(x, 0, 0.046).roll(pi / 4), 0.071, 0.071, 0.049, gold, .brass);
    for (r.sides) |s| {
        box(t.move(0.421, 0.137 * s, 0).roll(0.514 * s), 0.593, 0.078, 0.053, iron, .metal);
        box(t.move(0.732, 0.283 * s, 0).roll(pi / 4), 0.112, 0.112, 0.066, iron, .metal);
        rect(t, 0.732, 0.283 * s, 0.041, 0.055, 0.055, 0.027, brass, .brass);
    }
}

fn latch(t: T) void {
    box(t.roll(pi / 4), 0.408, 0.408, 0.062, iron, .metal);
    cyl(t.move(0, 0, 0.044).pitch(pi / 2), 0.173, 0.076, 10, brass, .brass);
    cyl(t.move(0, 0, 0.093).pitch(pi / 2), 0.112, 0.084, 8, gold, .brass);
    const ring = t.move(0, -0.219, 0.123).pitch(pi / 2);
    for (0..12) |i| {
        const link = ring.yaw(fl(i) * pi / 6);
        box(link.move(0.212, 0, 0), 0.061, 0.073, 0.124, brass, .brass);
    }
    rect(t, 0, -0.39, 0.002, 0.139, 0.515, 0.035, iron, .metal);
    rect(t, 0, -0.547, 0.029, 0.027, 0.109, 0.023, black, .flat);
}

fn leaf(t: T) void {
    // The outer face of the boards lies .11 from the pivot. The free
    // palm meets bare wood above the latch, below the grille.
    rect(t, 1.65, 2.91, 0, 3.281, 5.764, 0.171, black, .wood);
    const oak = [_]u32{ 0x955232, 0x864324, 0x8e4929, 0xa05a32, 0x90462a };
    for (0..10) |i| {
        const stave = t.move((fl(i) + 0.5) * 0.33, 2.91, 0);
        box(stave, 0.321, 5.754, 0.22, oak[i % oak.len], .beam);
        rect(stave, -0.152, 0, 0.108, 0.013, 5.746, 0.009, 0xc27844, .beam);
    }
    for ([_]f32{ 0.688, 2.51, 5.006 }, 0..) |y, i| {
        cyl(t.move(0, y, 0), 0.124, 0.625, 8, iron, .metal);
        for (r.sides) |s| cyl(t.move(0, y + s * 0.271, 0), 0.136, 0.073, 8, brass, .brass);
        hinge(t.move(0, y, 0.133), if (i == 1) 1.279 else 2.345);
        rect(t, 1.65, y, -0.161, 3.25, 0.254, 0.121, timber, .wood);
        for (0..5) |k| rect(t, 0.188 + fl(k) * 0.721, y, -0.225, 0.075, 0.075, 0.035, brass, .brass);
    }
    box(t.move(1.65, 1.59, -0.155).roll(0.474), 3.293, 0.225, 0.103, timber, .wood);
    for (r.sides) |s| {
        const face = t.move(1.65, 4.367, 0.116 * s).yaw(if (s < 0) pi else 0);
        box(face, 1.649, 0.832, 0.059, iron, .metal);
        rect(face, 0, 0, 0.042, 1.532, 0.704, 0.031, brass, .brass);
        rect(face, 0, 0, 0.061, 1.408, 0.567, 0.023, if (s > 0) 0xffa13d else 0x385f7f, .lit);
        for (0..5) |i| {
            const x = fl(i) * 0.296 - 0.592;
            for (r.sides) |sign| box(face.move(x, 0, 0.084).roll(sign * 0.426), 0.038, 0.662, 0.047, black, .metal);
        }
        for (r.sides) |side| rect(face, 0.759 * side, 0, 0.073, 0.082, 0.807, 0.052, iron, .metal);
        latch(t.move(2.80, 2.85, s * 0.134).yaw(if (s < 0) pi else 0));
    }
    rect(t, 1.65, 0.183, 0, 3.268, 0.282, 0.25, iron, .metal);
    for (0..7) |i| rect(t, 0.208 + fl(i) * 0.48, 0.196, 0.14, 0.046, 0.045, 0.034, brass, .brass);
}

// Small leaded windows are cut into the cellar frontage. Heavy shutters
// leave just enough amber light to find the sign from the lane.
fn window(t: T) void {
    box(t, 2.773, 2.678, 0.285, black, .beam);
    for (0..3) |i| {
        const pane = t.move((fl(i) - 1) * 0.768, 0, 0.155);
        box(pane, 0.687, 2.241, 0.117, 0xd67432, .lit);
        for (0..3) |k| {
            const y = (fl(k) - 1) * 0.721;
            rect(pane, 0, y, 0.072, 0.559, 0.642, 0.046, if (k == 1) 0xffbe5d else 0xf69c46, .lit);
            for (r.sides) |s| box(pane.move(0, y, 0.116).roll(0.72 * s), 0.033, 0.958, 0.044, timber, .metal);
        }
        rect(pane, -0.36, 0, 0.091, 0.087, 2.309, 0.095, timber, .beam);
    }
    for (r.sides) |s| {
        rect(t, 0, 1.314 * s, 0.147, 3.221, 0.214, 0.559, stone[3], .stone);
        for (0..7) |i| {
            const h = 0.047 + 0.067 * d.rand(i + 24);
            rect(t, (fl(i) - 3) * 0.45, 1.314 * s + 0.104 + h / 2, 0.361, 0.45, h, 0.172, powder, .flat);
        }
        const shutter = t.move(s * 1.357, 0, 0.216).yaw(-s * 0.621);
        for (0..3) |i| rect(shutter, (fl(i) + 0.5) * 0.275 * s, 0, 0, 0.262, 2.433, 0.124, 0x34484f, .beam);
        for (r.sides) |side| rect(shutter, s * 0.413, side * 0.774, 0.071, 0.834, 0.142, 0.087, iron, .metal);
    }
}

fn innSign(t: T, time: f32) void {
    rect(t, 0, 1.56, -0.811, 0.152, 0.134, 2.313, iron, .metal);
    box(t.move(0, 1.242, -1.131).pitch(-0.65), 0.085, 0.085, 1.242, iron, .metal);
    const crest = t.move(0, 1.50, 0).pitch(0.049 * @sin(time * 1.81)).move(0, -1.50, 0).yaw(0.411);
    for (r.sides) |s| rect(crest, 0.523 * s, 1.109, 0, 0.056, 0.754, 0.064, iron, .metal);
    rect(crest, 0, 1.522, 0, 1.264, 0.121, 0.109, iron, .metal);
    const disc = crest.pitch(pi / 2);
    cyl(disc, 1.138, 0.185, 12, black, .metal);
    cyl(disc.move(0, 0.092, 0), 1.041, 0.077, 12, brass, .brass);
    cyl(disc.move(0, 0.132, 0), 0.962, 0.047, 12, 0x104043, .wood);
    m.badge(disc.move(0, 0.166, 0), 0, 0.124, 0xffdf92);
}

// The wind carries snow in from beyond the eaves. Keep the flakes in
// world space so the player walks past them on the way to the sheltered door.
fn snowfall(time: f32) void {
    for (0..288) |i| {
        const n = 5 * i;
        const phase = d.tau * d.rand(n);
        const weight = d.rand(n + 2);
        const fall = @mod(9.1 * d.rand(n + 1) + time * (0.73 + 0.44 * weight), 9.1);
        const sway = @sin(time * 1.49 + phase);
        const x = 12 * (d.rand(n + 3) - 0.5) + 0.18 * (fall - 4.55) + 0.17 * sway;
        const z = 3.37 + 4.88 * d.rand(n + 4) - 0.216 * fall + 0.07 * @sin(time * 0.78 + phase);
        const p = layout.facade.move(x, 6.69 - fall, z).p;
        if (!d.visible(p)) continue;
        const depth = d.dot(p - d.scene.eye, d.scene.front);
        if (depth <= 0.9) continue;
        // Small square crystals, with a stepped outline on the larger ones.
        // Taper the nearest flakes before they can fill the lens.
        const size = (0.008 + 0.011 * weight) * d.ease((depth - 0.9) / 1.32);
        const a = d.scene.right * d.s(size);
        const b = d.scene.up * d.s(size);
        if (i % 7 == 0) {
            const arm = d.s(1.5);
            const core = d.s(0.5);
            crystal(p, a * arm, b * core, powder);
            crystal(p, a * core, b * arm, powder);
        } else crystal(p, a, b, if (i % 3 == 0) 0x97a9b3 else 0xc0d5de);
    }
}

fn crystal(p: d.V, a: d.V, b: d.V, color: u32) void {
    d.quad(p - a - b, p + a - b, p + a + b, p - a + b, color, .lit);
}

fn street(time: f32) void {
    const wall = layout.facade;
    // Foot traffic has worn through to wet stone down the middle of the lane.
    rect(wall, 0, -2.587, 4.4, 22, 0.217, 9.81, black, .stone);
    for (0..14) |row| for (0..18) |i| {
        const n = row * 18 + i;
        const x = (fl(i) - 8.52) * 1.11 + fl(row % 2) * 0.559;
        const z = fl(row) * 0.621 + 0.192;
        const p = wall.move(x, -2.501 + d.rand(n) * 0.026, z);
        box(p, 1.07, 0.113, 0.592, stone[(i * 7 + row) % stone.len], .stone);
        const edge = 0.84 + 0.39 * d.rand(n * 3) + 0.09 * @sin(z * 1.62);
        const width = @min(1.11, @abs(x) + 0.555 - edge);
        if (width > 0.03) {
            const h = 0.046 + 0.116 * d.clamp((@abs(x) - 1) * 0.47) + 0.031 * d.rand(n * 7);
            const bank = (1.11 - width) / 2;
            rect(p, if (x < 0) -bank else bank, 0.052 + h / 2, 0, width, h, 0.621, if (width < 1.11) ice else powder, .foam);
            // Alternate heel and toe prints in the packed edge of the trail.
            const side = r.sides[row % 2];
            const offset = -1.57 + 0.09 * side + 0.039 * @sin(z) - x;
            if (@abs(offset) < 0.45 and row > 0) {
                const boot = p.move(offset, 0.054 + h, 0).yaw(-0.12 * side);
                rect(boot, 0, 0, -0.076, 0.153, 0.006, 0.184, 0x728eae, .foam);
                rect(boot, 0, 0, 0.117, 0.129, 0.006, 0.106, 0x7187a4, .foam);
            }
        } else if (d.rand(n * 3) > 0.64) {
            rect(p, 0, 0.061, 0.137, 0.236 + d.rand(n * 5) * 0.552, 0.006, 0.017 + d.rand(n) * 0.084, if (x > 0) 0xa66b39 else 0x405d71, .lit);
        }
    };
    for (r.sides) |s| {
        const face = wall.move(6.889 * s, 0, 0);
        rect(face, 0, 1.75, 0.039, 9.675, 9.693, 0.16, 0x695263, .plaster);
        for (0..7) |row| for (0..8) |i| {
            const x = (fl(i) + 0.5) * 1.193;
            rect(face, (x - 4.8) * s, -2.115 + fl(row) * 0.652, 0.139, 1.158, 0.623, 0.136, stone[(row + i * 3) % stone.len], .stone);
        };
        window(face.move(-1.321 * s, 0.294, 0.207));
        for ([_]f32{ 3.52, 7.67 }) |x| {
            const post = wall.move(x * s, 0, 0.214);
            box(post, 0.336, 8.1, 0.366, timber, .beam);
            box(post.move(0.839 * s, 3.045, 0).roll(-s * 0.784), 0.257, 2.54, 0.296, timber, .beam);
        }
        const lamp = layout.porch[@intFromBool(s > 0)];
        const scale: f32 = if (s < 0) 0.711 else 0.845;
        m.lamp(lamp.scale(scale), time);
        rect(lamp, 0, 2.814 * scale, -0.291, 0.118, 0.115, 1.33, iron, .metal);
        for (0..9) |i| {
            const p = wall.move(1.886 * s, fl(i) * 0.659 - 2.141, 0.016);
            box(p, 0.477 + 0.108 * fl(i % 2), 0.626, 0.545, stone[i % stone.len], .stone);
        }
        for (0..6) |i| {
            const a = (fl(i) + 0.5) * pi / 12;
            const p = wall.move(2.044 * s * @cos(a), 3.146 + 1.204 * @sin(a), 0.164).roll(s * a);
            box(p, 0.578, 0.503, 0.667, stone[(i + 2) % stone.len], .stone);
        }
    }
    rect(wall, 0, 4.653, 0.344, 22, 0.432, 0.791, timber, .wood);
    rect(wall, 0, 5.724, 0.619, 22, 1.873, 0.437, 0x554553, .plaster);
    for (0..21) |i| {
        const x = (fl(i) - 10) * 1.096;
        rect(wall, x, 4.739, 0.976, 0.176, 0.434, 1.11, 0x362434, .beam);
        rect(wall, x, 5.66, 0.778, 0.142, 1.711, 0.187, timber, .beam);
    }
    const roof = wall.move(0, 5.369, 1.317).pitch(0.382);
    box(roof, 22, 0.256, 3.05, 0x363448, .wood);
    rect(roof, 0, 0.197, 0, 22, 0.15, 3.14, powder, .flat);
    innSign(wall.move(-3.888, 1.394, 1.127).scale(0.693), time);
    for ([_]d.V{ d.v(-4.364, -2.435, 1.94), d.v(-5.466, -2.433, 1.14), d.v(4.046, -2.443, 1.294) }) |p| {
        const barrel = wall.move(p[0], p[1], p[2]);
        m.barrel(barrel);
        d.tube(barrel.move(0, 1.757, 0), 0.581, 0.516, 0.081, 12, powder, .flat);
    }
    // The alley turns on each side. A roof and two returns fill the outer
    // corners of the wide phone frame.
    for (r.sides) |s| {
        const side = wall.move(6.88 * s, 0, 5.783).yaw(-s * 1.35);
        box(side, 6.91, 12.8, 0.413, 0x373145, .stone);
        for (0..6) |i| rect(side, (fl(i) - 2.5) * 1.157, 1.43, 0.315, 0.278, 7.919, 0.234, timber, .beam);
        rect(side, 0, 2.88, 0.401, 6.98, 0.32, 0.423, timber, .wood);
        rect(side, 0, 0.822, 0.401, 6.98, 0.24, 0.423, timber, .wood);
    }
    rect(wall, 0, 7.145, 0, 25, 2.679, 0.743, 0x1c2234, .stone);
    if (d.scene.eye[2] > wall.p[2]) snowfall(time);
}

pub fn door(g: *const r.Game) void {
    const frame = layout.door;
    rect(frame, 0, 5.105, 0.113, 4.011, 3.51, 0.394, 0x6d4650, .plaster);
    rect(frame, 0, 3.589, -0.11, 4.471, 0.473, 0.773, timber, .wood);
    rect(frame, 0, -2.43, 0, 4.083, 0.073, 0.65, stone[1], .stone);
    for (r.sides) |s| {
        rect(frame, 1.914 * s, 0.531, 0.012, 0.462, 5.982, 0.69, timber, .beam);
        rect(frame, 1.694 * s, 0.531, 0.195, 0.103, 5.982, 0.149, black, .beam);
        for ([_]f32{ -1.94, 0.19, 2.324 }) |y| rect(frame, 1.89 * s, y, -0.057, 0.465, 0.182, 0.705, iron, .metal);
    }
    leaf(journey.door(g));
    if (g.phase == .opening and d.scene.eye[2] > layout.south - 0.42) street(d.scene.out.camera.eye[3]);
}
