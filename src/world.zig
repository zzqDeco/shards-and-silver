const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const fl = d.fl;
const tr = d.tr;
const box = d.box;
const rect = d.rect;
const cyl = d.cyl;
const tube = d.tube;
const arc = d.arc;
const iron = 0x293347;
const dark = 0x1a1521;
const gold = 0xe7a84e;
const brass = 0x9f582b;
const beam = 0x502621;
const board = [_]u32{ 0x9d512b, 0x914729, 0x8f4425, 0x99492a, 0x984826, 0x97492b, 0x884026 };
fn bottle(t: T, k: usize) void {
    const glass = [_]u32{ 0x236456, 0x525636, 0x733333, 0x2d555e, 0x4c5149 };
    const hue = glass[k % glass.len];
    cyl(t.move(0, 0.26, 0), 0.163, 0.499, 7, hue, .flat);
    tube(t.move(0, 0.553, 0), 0.162, 0.078, 0.128, 7, hue, .flat);
    cyl(t.move(0, 0.699, 0), 0.075, 0.232, 7, hue, .flat);
    cyl(t.move(0, 0.81, 0), 0.094, 0.055, 7, 0xad8046, .flat);
    cyl(t.move(0, 0.865, 0), 0.057, 0.081, 7, 0x8f4524, .flat);
    if (k % 3 != 0) rect(t, 0, 0.276, 0.155, 0.201, 0.212, 0.02, 0xd5a05f, .flat);
    rect(t, -0.084, 0.4, 0.143, 0.026, 0.144, 0.022, 0xa2b3a2, .lit);
}
fn shelf(t: T) void {
    rect(t, 0, 1.3, -0.35, 3.55, 3.96, 0.172, 0x21141b, .wood);
    for (r.sides) |dir| rect(t, 1.81 * dir, 1.36, 0, 0.183, 4.09, 0.63, beam, .beam);
    for (0..4) |row| {
        const plank = t.move(0, fl(row) * 1.08 - 0.09, 0);
        box(plank, 3.62, 0.17, 0.85, 0x6a3424, .wood);
        rect(plank, 0, 0.047, 0.422, 3.6, 0.051, 0.056, 0xb56832, .wood);
        for (0..7) |i| {
            const k = row * 21 + i * 13;
            if (d.rand(k + 3) < 0.21) continue;
            bottle(plank.move((fl(i) - 3) * 0.47, 0.084, d.rand(k) * 0.31).scale(0.63 + 0.44 * d.rand(k + 29)), k);
        }
    }
}
fn window(t: T) void {
    rect(t, 0, 0, 0, 3.39, 5.56, 0.28, 0x332737, .stone);
    for (0..10) |i| {
        rect(t, 0, fl(i) * 0.45 - 2.09, 0.169, 2.95, 0.454, 0.131, if (i < 4) 0x263452 else if (i < 7) 0x365982 else 0x537ea6, .lit);
    }
    for (r.sides) |side| {
        for (0..7) |i| box(t.move(0, -1.79 + fl(i) * 0.584, 0.253).roll(0.51 * side), 3.36, 0.054, 0.065, 0x22253b, .flat);
        rect(t, 1.569 * side, 0, 0.23, 0.247, 5.56, 0.276, beam, .beam);
        rect(t, 0.775 * side, 0, 0.33, 0.085, 5.38, 0.134, 0x362137, .flat);
    }
    rect(t, 0, 0, 0.348, 0.161, 5.46, 0.21, 0x2d2230, .flat);
    rect(t, 0, -0.18, 0.335, 3.1, 0.19, 0.192, 0x332233, .flat);
    for (0..29) |i| rect(t, (d.rand(28 * i) - 0.5) * 2.94, (d.rand(i * 33) - 0.5) * 3.75, 0.25, 0.041, 0.042, 0.036, 0xffedc3, .lit);
}
fn flag(t: T, id: usize) void {
    const bg = if (id == 1) @as(u32, 0x7d2525) else 0x243451;
    box(t, 2.19, 3.65, 0.132, bg, .flat);
    for (r.sides) |a| {
        rect(t, a * 0.961, 0, 0.08, 0.065, 3.64, 0.048, gold, .flat);
        box(t.move(a * 0.495, -1.805, 0).roll(a * 0.78), 1.441, 1.441, 0.117, bg, .flat);
        rect(t, a * 1.14, 1.855, 0, 0.275, 0.281, 0.245, gold, .metal);
    }
    rect(t, 0, 1.804, 0, 2.417, 0.123, 0.224, brass, .metal);
    m.badge(t.move(0, 0.072, 0.084).pitch(d.pi / 2), id, 0.134, 0xf3ba68);
}
fn bar(time: f32) void {
    for ([_]f32{ -7.53, -3.49, 0.52, 8.48 }) |x| shelf(tr(x, -0.524, -12.731));
    window(tr(4.89, 1.351, -13.106));
    for ([_]f32{ -5.45, -1.48, 2.49, 6.959 }) |x| {
        rect(tr(x, 1.2, -12.165), 0, 0, 0, 0.38, 7.72, 0.56, 0x592a22, .beam);
        for ([_]f32{ -0.743, 0.16, 3.204, 4.468 }) |h| box(tr(x, h, -12.165), 0.491, 0.16, 0.649, iron, .metal);
    }
    flag(tr(-1.64, 2.625, -12.074), 1);
    m.lamp(tr(-0.375, 3.614, -9.675), time);
    m.lamp(tr(4.301, 3.18, -10.484).scale(0.9), time);
    m.knight(tr(1.914, -2.11, -10.508).yaw(-0.112), 0, time, 0, 0, true);
    const counter = tr(0, 0, -8.97);
    rect(counter, 0, -1.341, 0, 17.2, 2.642, 1.729, 0x663023, .beam);
    for (0..6) |i| rect(counter, 0, 0.049, (fl(i) - 2.5) * 0.416, 17.55, 0.228, 0.409, board[i], .wood);
    rect(counter, 0, -0.083, 1.244, 17.6, 0.103, 0.059, brass, .metal);
    for (0..44) |i| rect(counter, (fl(i) - 22) * 0.4, -0.084, 1.283, 0.057, 0.057, 0.028, gold, .metal);
    const top = counter.move(0, 0.17, 0);
    for ([_]f32{ -4.15, -3.91, -3.26, 3.85, 4.16, 5.2 }) |x| bottle(top.move(x, 0, -0.629), @intFromFloat(@abs(x) * 43));
    for (0..3) |i| m.candle(top.move(0.017 + fl(i) * 0.286, 0, -0.197 * fl(i)).scale(1.18 - 0.26 * fl(i)), time, fl(i));
    const stein = top.move(2.705, 0, 0.437);
    d.shadow(stein, 0.643, 0.49, 140);
    m.mug(stein.move(0, 0.534, 0).scale(1.16).yaw(-0.41));
    m.mug(top.move(-2.936, 0.419, 0.125).scale(0.92).yaw(1.19));
    for (0..8) |i| {
        const pos = top.move(1.04 + d.rand(76 * i) * 1.05, 0, 0.255 + d.rand(i * 42) * 0.671);
        m.coin(pos.move(0, 0.031, 0).scale(0.48));
    }
    const map = top.move(-0.82, 0.013, 0.819).yaw(-0.29);
    box(map, 1.93, 0.029, 0.87, 0xe7bd7a, .flat);
    for (r.sides) |side| cyl(map.move(0.933 * side, 0.075, 0).pitch(d.pi / 2), 0.099, 0.9, 9, 0xd3a262, .flat);
    for (0..6) |i| rect(map, -0.285, 0.017, -0.285 + 0.094 * fl(i), 0.455 + d.rand(i) * 0.427, 0.01, 0.019, 0x6c3224, .flat);
    cyl(map.move(0.56, 0.054, 0.134), 0.163, 0.038, 8, 0xb73524, .flat);
    box(map.move(0.56, 0.081, 0.134).yaw(0.76), 0.138, 0.012, 0.138, brass, .metal);
}
fn hall(time: f32, near: bool) void {
    const stone = [_]u32{ 0x53404a, 0x473947, 0x574049, 0x68463e, 0x5c4346, 0x433241 };
    for (0..12) |j| for (0..25) |i| {
        const col = stone[(j * 37 + i * 11 + i * j) % stone.len];
        box(tr((fl(i) - 13) * 1.699 + fl(j % 2) * 0.854, -2.074 + fl(j) * 0.748, -13.69), 1.66, 0.704, 0.471, col, .stone);
    };
    for (0..9) |i| {
        const x = (fl(i) - 5) * 4.45;
        const support = tr(x, 1.34, -12.936);
        box(support, 0.44, 8.1, 0.564, beam, .beam);
        for (r.sides) |side| box(support.move(side * 0.77, 2.567, 0).roll(-side * 0.728), 0.323, 2.411, 0.463, beam, .beam);
    }
    for ([_]f32{ 3.748, 5.038, 5.603 }) |y| box(tr(0, y, -12.624), 47, 0.402, 0.66, 0x4e221a, .wood);
    bar(time);
    if (!near) {
        // Side walls and the exposed rafters stay in frame on wider phones.
        for ([_]f32{ -21.5, 11.8 }) |side| {
            const wall = tr(side, 1.5, -2.5).yaw(if (side > 0) -d.pi / 2 else d.pi / 2);
            box(wall, 25, 8.4, 0.34, 0x442736, .stone);
            for (0..6) |i| {
                const support = wall.move(fl(i) * 4 - 10, 0, 0.29);
                box(support, 0.45, 8.75, 0.456, beam, .beam);
                if (i % 2 == 0) window(support.move(2.0, 0, 0.026)) else flag(support.move(2.0, 0, 0.28), 1);
                m.lamp(support.move(0, 0.85, 0.675), time);
            }
        }
        box(tr(-4.85, 5.942, 0), 34, 0.435, 28, 0x321b25, .wood);
        for (0..9) |i| box(tr(-4.85, 5.416, fl(i) * 3.5 - 12), 34, 0.594, 0.396, 0x502424, .wood);
        for (0..38) |i| box(tr(-5, -2.591, (fl(i) - 19) * 0.747), 45, 0.266, 0.739, if (i % 3 == 0) 0x503034 else 0x44252b, .wood);
        for ([_]f32{ -18.54, -9.89, 9.335 }) |x| {
            for ([_]f32{ -7.85, 4.5 }) |z| {
                const post = tr(x, 1.462, z);
                box(post, 0.71, 8.31, 0.713, beam, .beam);
                for ([_]f32{ -3.276, -2.994, 1.679, 2.32 }) |y| rect(post, 0, y, 0, 0.775, 0.183, 0.767, iron, .metal);
                m.lamp(post.move(0.624, 1.07, 0), time);
            }
        }
        for ([_]f32{ -18.091, -12.815, 11.641 }) |x| flag(tr(x, 1.352, -12.129), 2);
        for (0..6) |i| {
            const x = if (i < 3) @as(f32, 6.57) else -10.493;
            m.barrel(tr(x + fl(i % 3) * 1.42, -2.46, -6.84));
        }
        for ([_]f32{ -6.936, 7.76, -20.54 }) |x| for ([_]f32{ -3.315, 3.595 }) |z| {
            m.barrel(tr(x, -2.46, z));
            m.candle(tr(x, -0.742, z), time, z);
        };
    }
    for (0..143) |i| {
        const size = 0.009 + d.rand(53 * i) * 0.025;
        const x = (d.rand(47 * i) - 0.5) * 15;
        const y = @mod(d.rand(13 * i) * 6 + time * 0.144, 6) - 1.7;
        const z = if (near) -7.6 - d.rand(i * 67) * 5.0 else -6.574 + d.rand(i * 67) * 3;
        box(tr(x + 0.184 * @sin(time + fl(i)), y, z), size, size, size, if (i % 4 == 0) 0xffde8a else 0xb68049, .lit);
    }
}
fn stool(t: T) void {
    cyl(t.move(0, -1.494, 0), 0.987, 0.241, 12, 0x572b24, .wood);
    cyl(t.move(0, -1.331, 0), 0.914, 0.132, 12, 0x762d25, .flat);
    for (0..4) |i| box(t.yaw(d.pi * 0.5 * fl(i)).move(0.65, -2, 0), 0.232, 0.913, 0.253, beam, .beam);
}
fn table(t: T, variant: usize) void {
    const under = if (variant == 0) @as(u32, 0x623022) else 0x4a2b2a;
    rect(t, 0, -0.38, 0, 11.23, 0.557, 7.063, under, .wood);
    for (0..10) |i| {
        const y = fl(i) * 0.724 - 3.258;
        const lumber = if (variant == 0) board[(i * 3 + 2) % 7] else ([3]u32{ 0x774231, 0x73412d, 0x7c4936 })[i % 3];
        rect(t, 0, -0.092, y, 11.4, 0.184, 0.718, lumber, .wood);
        rect(t, 0, 0.0007, y - 0.349, 11.34, 0.002, 0.019, 0xbb6a38, .wood);
        for (r.sides) |side| {
            rect(t, 5.405 * side, 0.002, y, 0.078, 0.01, 0.078, 0x47211d, .flat);
            rect(t, 5.405 * side, 0.009, y, 0.046, 0.012, 0.045, 0xc3854e, .metal);
        }
    }
    const inset = if (variant == 0) @as(u32, 0xc0874a) else 0xa4724c;
    for (r.sides) |side| {
        rect(t, 0, 0.003, 3.312 * side, 10.764, 0.007, 0.026, inset, .flat);
        rect(t, 5.141 * side, 0.003, 0, 0.026, 0.007, 6.644, inset, .flat);
        rect(t, 0, -0.12, 3.624 * side, 11.42, 0.073, 0.013, brass, .metal);
        rect(t, 5.7 * side, -0.12, 0, 0.015, 0.073, 7.12, brass, .metal);
        for (r.sides) |end| {
            rect(t, side * 4.708, -1.491, end * 2.763, 0.68, 2.235, 0.683, beam, .beam);
            const corner = t.move(side * 5.368, 0.008, end * 3.359);
            box(corner, 0.606, 0.019, 0.486, iron, .metal);
            box(corner.move(-0.382 * side, 0.003, 0), 0.453, 0.019, 0.337, brass, .metal);
            box(corner.move(0, 0.003, -0.374 * end), 0.326, 0.019, 0.349, brass, .metal);
            box(corner.move(0, 0.023, 0).yaw(0.78), 0.175, 0.036, 0.175, gold, .metal);
            const mark = t.move(side * 4.969, 0.008, end * 3.137);
            box(mark.yaw(0.785), 0.144, 0.005, 0.144, inset, .flat);
            rect(mark, -0.266 * side, 0, 0, 0.344, 0.004, 0.033, inset, .flat);
            rect(mark, 0, 0, -0.264 * end, 0.034, 0.004, 0.376, inset, .flat);
        }
    }
    arc(t.move(0, 0.006, 0), 1.018, 0.027, 64, 0x622f23, .flat, 185, 0);
    arc(t.move(0, 0.007, 0), 1.17, 0.062, 64, 0xdb9549, .flat, 134, 4);
    for (0..8) |i| {
        const spoke = t.yaw(fl(i) * d.pi / 4);
        box(spoke.move(0.776, 0.007, 0).yaw(0.785), 0.119, 0.009, 0.119, 0xc58a4c, .flat);
    }
    for (r.sides) |side| {
        stool(t.move(0, 0, side * 4.763));
        stool(t.move(6.921 * side, 0, 0));
    }
}
fn actors(g: *const r.Game, t: T) void {
    const k = if (g.phase == .arrive) g.time else @as(f32, 5.55);
    for (0..2) |i| {
        const tm = k - fl(i) * 1.35;
        if (tm < 0) continue;
        const walk = d.ease(tm / 2.18);
        const sit = d.ease((tm - 2.18) / 0.59);
        const gait = @sin(tm * 10.6) * (1 - d.ease((tm - 1.89) / 0.35));
        const p = if (i == 0) v(7.94 * (1 - walk), -2.459, -4.99) else v(6.824, -2.459, -7.39 * (1 - walk));
        const yaw = if (i == 0) -d.pi * 0.5 * (1 - d.ease((tm - 1.68) / 0.66)) else -d.pi * 0.5 * d.ease((tm - 1.68) / 0.66);
        const pos = t.move(p[0], p[1], p[2]);
        d.shadow(pos.move(0, 0.007, 0), 1.07, 0.817, 147);
        m.knight(pos.yaw(yaw), i + 1, g.clock, gait, sit, false);
    }
}
fn pieces(g: *const r.Game, t: T) void {
    for (g.bodies[0..g.n]) |b| {
        if (!b.alive or b.pose.y < 0) continue;
        const p = b.pos();
        const spot = t.move(p[0], 0.012, p[2]);
        const length = if (b.kind == .log or b.kind == .shard) b.dim[0] * 0.63 else b.dim[0] * 1.19;
        const width = if (b.kind == .shard or b.kind == .log) b.dim[2] * 0.85 else b.dim[0];
        d.shadow(spot.move(0.068, 0.001, 0.071), length + 0.038, width + 0.053, 81);
        d.shadow(spot.move(0.011, 0.003, 0.013), length * 0.947, width * 0.94, 122);
    }
    if (g.phase == .aim) {
        const p = g.bodies[g.player].pos();
        const spot = t.move(p[0], 0.027, p[2]);
        arc(spot, 0.557 + 0.038 * @sin(g.clock * 4.8), 0.036, 48, r.colors[g.player], .ink, 255, 0);
        arc(spot.yaw(0.68 * g.clock), 0.644, 0.033, 36, 0xffdda0, .ink, 214, 3);
        if (g.power > 0.02) {
            const length = 0.83 + 3.82 * g.power;
            for (0..22) |i| {
                const step = 0.61 + fl(i) * 0.183 + @mod(g.clock, 0.31) * 0.58;
                if (step > length) break;
                const pos = p + g.aim * s(step);
                if (@abs(pos[0]) > 5.69 or @abs(pos[2]) > 3.59) break;
                cyl(t.move(pos[0], 0.062, pos[2]), 0.041, 0.025, 7, 0xffecaa, .ink);
            }
        }
    }
    if (g.phase == .rolling) {
        for (g.trail[0..g.trailCount], 0..) |p, i| {
            if (p[1] < 0) continue;
            const a = fl(i + 1) / fl(g.trailCount);
            d.shadow(t.move(p[0], 0.026 + fl(i) * 0.0001, p[2]), 0.27 * a, 0.19 * a, @intFromFloat(49 * a));
            cyl(t.move(p[0], 0.052, p[2]), 0.058 * a, 0.014, 6, r.colors[g.player], .ink);
        }
        if (g.flash > 0) {
            const spot = t.move(g.ring[0], 0.102, g.ring[2]);
            for (0..14) |i| {
                const a = spot.yaw(fl(i) * d.tau / 14);
                box(a.move(0.46 + (1 - g.flash) * (0.7 + 0.42 * d.rand(i)), 0.284 * @sin(g.flash * d.pi), 0), 0.16 * g.flash, 0.038, 0.041, 0xffda77, .lit);
            }
        }
    }
    for (g.bodies[0..g.n], 0..) |b, i| {
        if (!b.alive) continue;
        var a = d.rigid(b.pose);
        a.p += t.p;
        switch (b.kind) {
            .crest => m.crest(a, i),
            .coin => m.coin(a),
            .cup => m.mug(a),
            .shard => m.shard(a, b.dim[0]),
            .log => m.log(a),
        }
    }
}
pub fn draw(g: *const r.Game, f: *d.Frame) void {
    const time = g.clock;
    const shift = r.shift[g.table];
    const here = v(shift, 0, 0);
    const start = v(0.065 * @sin(time * 0.44), 1.722 + 0.03 * @sin(time * 0.78), -4.265);
    const counter = v(0, 1.258, -10.286);
    const seat = here + v(-0.975, 2.88, 6.761);
    const boardEye = here + v(0, 14.261, 8.87);
    const boardCenter = here + v(0, 0, 0.561);
    const focus = here + v(0.34, 0.56, -1.08);
    var pos = start;
    var look = counter;
    var zoom: f32 = 2.017;
    var glow: f32 = 1;
    var shade: f32 = 0;
    switch (g.phase) {
        .welcome => shade = 1,
        .choose => {
            const k = d.ease(g.time / 0.75);
            pos = d.mix(start, v(0, 2.108, -3.74), k);
            shade = 0.28;
        },
        .walk => {
            const k = d.ease(g.time / 3.4);
            const step = d.ease(g.time / 1.48);
            const bend = @sin(k * d.pi);
            const edge = if (g.table == 0) @as(f32, -6.35) else 3.95;
            pos = d.mix(v(0, 2.108, -3.74), seat, k) + v(edge * bend, bend * (1.224 + 0.095 * @sin(g.time * 11)), 0);
            look = d.mix(counter, focus, d.ease(g.time / 2.98));
            glow = 1 - step;
            zoom = 2.017 - 0.37 * bend;
        },
        .arrive => {
            const k = d.ease((g.time - 4.06) / 1.49);
            const glance = d.ease((g.time - 1.25) / 1.71);
            pos = d.mix(seat + v(-1.42 * glance, 0.325, 0), boardEye, k);
            look = d.mix(focus + v(1.06 + glance, 0, -0.345), boardCenter, k);
            zoom = 1.585 + 1.884 * k;
            glow = 0;
        },
        else => {
            pos = boardEye + v(0.038 * g.hit * @sin(86 * time), 0.037 * g.hit, 0);
            look = boardCenter;
            zoom = 3.469;
            glow = 0;
        },
    }
    d.camera(f, pos, look, zoom, time, glow, shade, shift);
    if (g.phase == .welcome or g.phase == .choose) {
        hall(time, true);
        return;
    }
    if (g.phase == .walk or g.phase == .arrive) hall(time, false) else {
        for (0..24) |i| box(tr(shift, -2.59, (fl(i) - 12) * 0.881), 34, 0.26, 0.869, if (i % 2 == 0) 0x453038 else 0x37212a, .wood);
    }
    if (g.phase == .walk or g.phase == .arrive) table(tr(r.shift[1 - g.table], 0, 0), 1 - g.table);
    const t = tr(shift, 0, 0);
    table(t, g.table);
    for (r.sides) |dir| {
        const a = t.move(-6.725, -2.46, dir * 2.74);
        m.barrel(a);
        m.candle(a.move(0, 1.722, 0), time, dir);
        if (dir > 0) m.mug(a.move(0.373, 1.987, 0.167).scale(0.56));
    }
    if (g.phase != .walk) actors(g, t);
    pieces(g, t);
}
