const layout = @import("layout.zig");
// Argent Hart inn. All four walls continue behind the player as the view orbits.
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const bar = @import("bar.zig");
const art = @import("art.zig");
const people = @import("knights.zig");
const T = d.T;
const tr = d.tr;
const box = d.box;
const rect = d.rect;
const cyl = d.cyl;
const tube = d.tube;
const fl = d.fl;
const pi = d.pi;
const sides = r.sides;

const floor = layout.floor;
const eave = 6.72;
const west = layout.west;
const east = layout.east;
const north = layout.north;
const south = layout.south;
const hallWidth = east - west;
const hallDepth = south - north;
const midX = (west + east) * 0.5;
const midZ = (north + south) * 0.5;
const counter = r.bar;
const iron = 0x322936;
const brass = 0xca8142;
const dark = 0x311a1c;
const beam = 0x623223;
const grain = 0x915236;
const cream = 0xffda94;
const slate = [_]u32{ 0x725153, 0x735953, 0x856250, 0x694f4e, 0x6f5051, 0x856055 };

// Floorboards extend beyond the western sill for the overhead cutaway.
fn boards() void {
    box(tr(midX, floor - 0.194, midZ), hallWidth + 8.3, 0.14, hallDepth + 1, dark, .wood);
    const oak = [_]u32{ 0x734333, 0x784032, 0x854f38, 0x684035, 0x643a31, 0x774436 };
    const spacing: f32 = 0.694;
    const rows: usize = @intFromFloat(@ceil(hallDepth / spacing) + 1);
    for (0..rows) |j| {
        const z = north + fl(j) * spacing;
        const offset = 3.4 * d.rand(j * 35);
        for (0..6) |i| {
            const x = fl(i) * 8.86 + (west - 1.617) + offset;
            const c = oak[(i * 11 + j * 19 + i * j) % oak.len];
            box(tr(x, floor - 0.077, z), 8.83, 0.154, 0.677, c, .wood);
            if (z > 4) rect(tr(x, floor, z), -4.285, 0, 0.17, 0.066, 0.008, 0.063, dark, .flat);
        }
    }
}

fn wall(t: T, width: f32, bays: usize) void {
    rect(t, 0, 2, -0.14, width, 9.68, 0.28, 0x926451, .plaster);
    const gap = width / fl(bays);
    for (0..bays + 1) |i| art.draw(t.move(gap * fl(i) - width * 0.5, 0, 0.239), .house_pier);
    for ([_]f32{ -2.21, -0.56, 3.86, 5.68 }) |y| rect(t, 0, y, 0.147, width, 0.265, 0.35, dark, .wood);
    for (0..3) |j| for (0..bays * 3) |i| {
        const w = gap / 3;
        const x = (fl(i) + 0.5) * w - width * 0.5;
        rect(t, x, -2.05 + fl(j) * 0.547, 0.104, w - 0.045, 0.525, 0.217, slate[(j + 7 * i) % slate.len], .stone);
    };
}

fn trusses() void {
    art.draw(tr(midX, eave, midZ), .house_canopy);
    for ([_]f32{ -11.15, -8, 0, 4.75, 7.1, 13.35 }) |z|
        art.draw(tr(midX, eave, z), .house_truss);
}

// One uninterrupted view through each opening. A thin central mullion
// carries the weight of the arch without overlaying multiple lattices.
fn lancet(t: T) void {
    const spring = layout.window.spring;
    const radius = layout.window.radius;
    const sill = layout.window.sill;
    const glass = t.move(0, spring, 0.224);
    const base = sill - spring;
    d.quad(glass.move(-radius, base, 0).p, glass.move(radius, base, 0).p, glass.move(radius, 0, 0).p, glass.move(-radius, 0, 0).p, 0x638cb6, .pane);
    for (0..12) |i| {
        const a = fl(i) * pi / 12;
        const b = fl(i + 1) * pi / 12;
        const p = glass.move(radius * @cos(a), radius * @sin(a), 0).p;
        const q = glass.move(radius * @cos(b), radius * @sin(b), 0).p;
        d.quad(glass.p, p, q, q, 0x638cb6, .pane);
    }
    art.draw(t, .house_lancet);
}

fn pennant(t: T, id: usize) void {
    const tint = [r.maxPlayers]u32{ 0x285353, 0x912d28, 0x3e3b62, 0x975516 };
    art.tinted(t, .guild_banner, tint[id]);
    m.badge(t.move(0, 0.091, 0.157).pitch(pi / 2), id, 0.113, cream);
}

// Notices pinned by the side window. Chipped red seals and uneven edges
// pick out the three sheets even when they are only a handful of pixels.
fn ledger(t: T, time: f32) void {
    box(t, 2.821, 2.183, 0.126, dark, .wood);
    for (0..5) |i| rect(t, 0, 0.403 * (fl(i) - 2), 0.068, 2.612, 0.387, 0.064, beam, .wood);
    for (sides) |s| {
        rect(t, s * 1.359, 0, 0.107, 0.122, 2.237, 0.163, grain, .beam);
        rect(t, 0, 1.036 * s, 0.107, 2.632, 0.138, 0.156, grain, .wood);
    }
    for (0..3) |i| {
        const page = t.move((fl(i) - 1) * 0.812, 0.184 - 0.16 * fl(i % 2), 0.12).roll(if (i == 1) 0.087 else -0.092);
        box(page, 0.674, 1.07, 0.018, if (i == 1) 0xe3b36b else 0xc48b54, .flat);
        cyl(page.move(0, 0.453, 0.018).pitch(pi / 2), 0.045, 0.041, 6, iron, .metal);
        for (0..4) |j| rect(page, -0.046, 0.262 - 0.109 * fl(j), 0.017, 0.267 + 0.214 * d.rand(i * 4 + j), 0.037, 0.012, 0x8d542b, .flat);
        cyl(page.move(0.116, -0.296, 0.032).pitch(pi / 2), 0.126, 0.041, 7, 0x922423, .wax);
        box(page.move(0.116, -0.296, 0.056).roll(pi / 4), 0.079, 0.079, 0.013, 0xc24c26, .wax);
    }
    rect(t, 0, -1.178, 0.146, 2.946, 0.143, 0.845, grain, .wood);
    m.candle(t.move(0.834, -1.078, 0.226).scale(0.826), time, 0.3);
    bottle(t.move(-0.992, -1.107, 0.231), 3);
}

fn hearth(time: f32) void {
    const t = layout.hearth;
    art.draw(t, .house_hearth);
    for (sides) |s| {
        for (0..3) |i| m.candle(t.move(s * (1.409 + fl(i) * 0.428), 4.752, 1.19).scale(0.81 + fl(i) * 0.166), time, s + fl(i));
    }
    m.badge(t.move(0, 4.88, 1.953).pitch(pi / 2), 0, 0.136, cream);

    // Each tongue has a red foot, a folding amber crown and a short hot core.
    for (0..7) |i| {
        const x = (fl(i) - 3) * 0.403;
        const p = t.move(x, 0.51, 1.14 + d.rand(53 * i) * 0.184);
        const y = (1.921 - x * x * 0.676) * (0.923 + 0.179 * @sin(fl(i) * 2.4 + time * 5.68));
        const bend = 0.179 * @sin(time * 5.4 + fl(i) * 2.718);
        const flame = p.roll(bend);
        tube(flame.move(0, y * 0.246, 0), 0.412, 0.31, y * 0.49, 6, 0xdf3d16, .ember);
        tube(flame.move(0, y * 0.692, 0).roll(-1.68 * bend), 0.306, 0.111, y * 0.462, 6, 0xff6120, .ember);
        tube(flame.move(bend, y * 0.963, 0), 0.118, 0.049, y * 0.234, 5, 0xff8734, .ember);
        tube(flame.move(0, y * 0.297, 0.261), 0.305, 0.083, y * 0.622, 5, 0xffbc32, .ember);
        box(p.move(0, y * 0.165, 0.421), 0.373, y * 0.288, 0.25, 0xfff0a1, .lit);
    }
    // Fast sparks leave the coals, slow down in the draught, then cool.
    for (0..56) |i| {
        const seed = d.rand(i * 47 + 121);
        const clock = time * (0.51 + 0.76 * seed) + d.rand(i + 53);
        const u = @mod(clock, 1);
        const phase = fl(i) * 2.39 + @floor(clock) * 1.72;
        const height = 0.81 + (2.42 + 0.68 * @sin(phase)) * (1.54 * u - 0.54 * u * u);
        const x = 2.06 * (seed - 0.5) + 0.27 * u * @sin(phase + u * 9.4);
        const z = 1.28 + 0.44 * d.rand(i * 7) + 0.1 * @sin(u * 8 + phase);
        const p = t.move(x, height, z).roll(0.48 * @cos(phase + 8 * u));
        const w = (0.025 + 0.048 * d.rand(7 + i)) * (1 - u * u);
        const hot: u32 = if (u < 0.29) 0xffef9e else if (u < 0.66) 0xffaf3b else 0xe95022;
        box(p, w, w * (1.19 + seed), w, hot, .ember);
        if (i % 3 == 0) rect(p, 0, -w * 2.1, 0, w * 0.65, w * 1.32, w * 0.7, 0xea5624, .ember);
    }
}

fn bottle(t: T, k: usize) void {
    const glass = [_]u32{ 0x397361, 0x747b4c, 0x923735, 0x397385, 0x713148 };
    // The shelf slot selects a vessel independently of its glaze.
    const shapes = [_]art.Id{ .cellar_bottle, .cellar_flask, .cellar_decanter, .cellar_demijohn };
    art.tinted(t, shapes[(k + k / shapes.len) % shapes.len], glass[k % glass.len]);
}

fn rack(t: T, seed: usize) void {
    art.draw(t, .cellar_hutch);
    for (0..4) |row| {
        const shelf = t.move(0, fl(row) * 1.026 - 0.804, 0);
        for (0..8) |i| {
            const k = i + 19 * row + seed;
            if (d.rand(k * 11) < 0.216) continue;
            const p = shelf.move((fl(i) - 3.5) * 0.478, 0, d.rand(k) * 0.17);
            bottle(p.scale(0.654 + 0.32 * d.rand(k + 97)), k);
        }
    }
}

fn tallSeat(t: T) void {
    drawStool(t, .tap_stool, 0x942e26);
}

// Top of the unscaled leather cushion. Seated actors share this height.
pub const stoolHeight = 1.5345;
pub fn stool(t: T, leather: u32) void {
    drawStool(t, .guild_stool, leather);
}

fn drawStool(t: T, kind: art.Id, leather: u32) void {
    d.shadow(t.move(0, 0.006, 0), 0.887, 0.73, 124);
    art.tinted(t, kind, leather);
}

fn cask(t: T, kind: art.Id) void {
    d.shadow(t.move(0, 0.007, 0), 0.889, 0.824, 144);
    art.draw(t, kind);
}

fn litCask(t: T, time: f32) void {
    cask(t, .coopers_cask);
    m.candle(t.move(0.106, 1.727, 0.026), time, t.p[0]);
}

fn lantern(t: T, time: f32) void {
    m.lamp(t, time);
    // Dust is brightest as it drifts through a pool of lamplight.
    for (0..9) |i| {
        const a = fl(i) * 2.38 + t.p[0];
        const phase = time * 0.34 + a;
        const glint = 0.021 + 0.016 * @sin(phase * 2.6);
        const p = t.move(0.83 * @sin(a) + 0.23 * @sin(phase), -0.92 + 0.54 * @cos(phase), 0.84 * @cos(a));
        box(p, glint, glint, glint, 0xdb9654, .lit);
    }
}

fn aleRack() void {
    const back = tr(east - 0.57, 0, counter.p[2]).yaw(-pi / 2);
    art.draw(back, .guild_taps);
    for (0..r.maxPlayers) |i| {
        const tap = back.move(1.26 * (fl(i) - 1.5), 1.108, 0.178).scale(0.84);
        m.barrel(tap.pitch(pi * 0.5).scale(0.846));
        const front = tap.move(0, 0, 1.72 * 0.846 + 0.014);
        art.draw(front, .draught_tap);
        m.badge(front.move(0, 0.091, 0.029).pitch(pi * 0.5), i, 0.032, 0xcf894c);
    }
    const shelf = back.move(0, 2.049, 0.421);
    for (0..10) |k| {
        const place = shelf.move(fl(k) * 0.482 - 2.157, 0.073, 0.034);
        if (k != 3 and k != 6) bottle(place.scale(0.82 + d.rand(k) * 0.48), k);
    }
}

fn snug(top: T, time: f32) void {
    d.shadow(top.move(0, -2.133, 0), 1.638, 1.352, 122);
    art.draw(top, .snug_table);
    for (sides) |s| {
        const chair = top.move(0.145 * s, -2.142, s * 2.388).yaw(if (s > 0) pi + 0.09 else 0.237);
        tallSeat(chair);
        people.patron(chair.move(0, 0.32, 0), if (s > 0) 0 else 1, time);
    }
    bottle(top.move(0.934, 0, -0.341), 0);
    m.candle(top.move(0.904, 0.033, 0.257), time, 3);
    cyl(top.move(-0.531, 0.038, 0.021), 0.513, 0.073, 12, brass, .brass);
    for (0..4) |i| {
        const roll = top.move(-0.531, 0.131, 0.021).yaw(fl(i) * pi / 2).move(0.233, 0, 0);
        d.tube(roll, 0.159, 0.124, 0.116, 7, 0xc37b32, .wood);
    }
}

fn taproom(time: f32) void {
    // The door faces the short return. From the stool the long rail runs
    // left into the room, with a clear staff entrance at its far end.
    const corner = layout.corner;
    art.draw(corner, .hart_counter);
    m.badge(corner.move(0, 0.296, 0), 0, 0.035, cream);
    aleRack();
    for ([_]f32{ -9.04, -4.29, 3.07 }, 0..) |z, i| {
        rack(tr(east - 1.031, 0, z).yaw(-pi / 2), i * 19);
    }
    pennant(tr(east - 0.91, 1.21, -0.64).yaw(-pi / 2).scale(0.78), 1);
    const runner = counter.move(-2.16, floor + 0.007, -2.16);
    box(runner, 9.47, 0.012, 1.77, 0x702528, .cloth);
    for (sides) |s| rect(runner, 0, 0.009, s * 0.778, 9.47, 0.008, 0.051, brass, .cloth);

    tallSeat(r.barSeat);
    for (layout.stools, 0..) |x, i| {
        const chair = layout.highStool(i);
        tallSeat(chair);
        const mark = counter.move(x, 0.285, 0.26);
        d.arc(mark, 0.318, 0.044, 17, 0x4b201c, .wood, 180, 5);
        if (layout.atCounter(i)) {
            people.barPatron(chair.move(0, 0.32, 0).yaw(pi + 0.087), if (i == 0) 2 else 0, time);
        } else if (i == 2 or i == 4) m.mug(mark.move(0.218, 0.451, 0.197).scale(0.93).yaw(0.364 * fl(i)));
        if (i < 6) bottle(counter.move(x + 0.55, 0.281, -0.49), 6 * i);
    }
    // No candle stands on either worktop. The lanterns are fastened to
    // the continuous beam above the serving rail.
    if (d.scene.eye[1] < 5.45) {
        for (layout.barLights) |lamp| {
            rect(lamp.move(0, 2.25, 0), 0, 0, 0, 0.402, 0.494, 0.206, iron, .metal);
            lantern(lamp.scale(0.78), time);
        }
    }
    bar.service();
    cask(tr(16.46, floor, 13.66).yaw(-0.91), .vintners_tun);
    cask(tr(15.26, floor, 14.49), .orchard_bin);
    // Stock waits on the service side of the return, clear of the door.
    const cider = tr(13.56, floor, 15.1).yaw(0.23);
    d.shadow(cider.move(0, 0.007, 0), 0.91, 0.68, 144);
    art.draw(cider, .cider_case);
}

// Smaller public tables frame the central aisle. Keep the play space open
// for the travelling camera on all four sides.
fn supperTable(top: T, time: f32, occupied: bool) void {
    d.shadow(top.move(0, -2.13, 0), 1.65, 1.6, 113);
    art.tinted(top, .supper_table, if (occupied) 0x884a28 else 0x773820);
    const glass = top.move(-0.586, 0.0, -0.188);
    bottle(glass, if (occupied) 2 else 5);
    for (sides) |side| {
        const seat = layout.supperSeat(top, side);
        tallSeat(seat);
        if (occupied and side < 0) people.patron(seat.move(0, 0.32, 0), 1, time);
        const mug = top.move(0.138 * side, 0, side * 0.978);
        d.arc(mug, 0.325, 0.046, 15, dark, .wood, 185, 4);
        m.mug(mug.move(0.03, 0.364, -0.04).yaw(side * 0.58).scale(0.75));
    }
    const plate = top.move(0.612, 0.048, -0.089);
    tube(plate, 0.346, 0.446, 0.092, 14, 0xb57942, .brass);
    for (0..3) |i| {
        const bun = plate.yaw(fl(i) * d.tau / 3).move(0.195, 0.113, 0);
        tube(bun, 0.151, 0.116, 0.14, 8, 0xc67e3b, .wood);
        cyl(bun.move(0, 0.078, 0), 0.088, 0.031, 8, 0xedad5d, .wood);
    }
}

fn backRoom(time: f32) void {
    // The inn's kitchen is tucked under the beam beside the chimney.
    rack(tr(-2.718, 0, -13.981), 266);
    pennant(tr(1.245, 1.99, -13.98), 1);

    pennant(tr(-6.811, 1.99, -13.98), 2);
    art.draw(tr(-6.891, -0.598, -12.712), .kitchen_counter);
    const runner = tr(-6.968, -0.31, -12.655);
    box(runner, 2.432, 0.019, 1.52, 0x882228, .cloth);
    rect(runner, 0, -0.743, 0.778, 2.432, 1.498, 0.047, 0x842527, .cloth);
    for (sides) |side| {
        rect(runner, 1.059 * side, 0.014, 0, 0.05, 0.011, 1.52, brass, .cloth);
        rect(runner, 1.059 * side, -0.743, 0.808, 0.05, 1.49, 0.012, brass, .cloth);
    }
    rect(runner, 0, -1.341, 0.808, 2.43, 0.069, 0.016, brass, .cloth);
    for (0..13) |i| rect(runner, (fl(i) - 6) * 0.186, -1.53, 0.79, 0.112, 0.109, 0.064, 0xb96f48, .cloth);
    for (0..2) |i| {
        const chair = layout.rearGuests.move(2.592 * fl(i), 0, 0);
        const x = chair.p[0];
        tallSeat(chair);
        bottle(tr(x + 0.531, -0.317, -13.14), i * 8);
        m.candle(tr(x, -0.286, -13.14), time, x);
        people.patron(chair.move(0, 0.32, 0).yaw(if (i == 0) pi - 0.454 else pi + 0.26), i, time);
    }
    // A copper chafing pot on an articulated hook above the service bench.
    const hook = tr(-4.137, 2.072, -12.36);
    rect(hook, 0, 2.275, 0, 0.043, 4.55, 0.047, iron, .metal);
    d.arc(hook.pitch(pi / 2), 0.388, 0.05, 12, iron, .metal, 255, 0);
    const pot = hook.move(0, -0.514, 0);
    tube(pot, 0.347, 0.526, 0.328, 12, 0xaa5428, .brass);
    cyl(pot.move(0, 0.156, 0), 0.538, 0.067, 12, brass, .brass);
    cask(tr(-2.237, floor, -13.393), .orchard_bin);
    litCask(tr(-0.836, floor, -13.393), time);
    cask(tr(0.565, floor, -13.393), .vintners_tun);
    if (d.scene.eye[1] < 5.45) {
        for (layout.backLights[0..2]) |lamp| lantern(lamp, time);
    }
    hearth(time);
}

// The crown and all eight candle sockets move around the ceiling hook.
fn wheel(mount: T, time: f32) void {
    const t = mount.move(0, 1.35, 0).roll(0.026 * @sin(1.16 * time)).pitch(0.016 * @sin(1.65 * time)).move(0, -1.35, 0);
    art.draw(t, .house_corona);
    for (0..8) |i| {
        const socket = t.yaw(fl(i) * pi / 4).move(1.326, 0.225, 0);
        m.candle(socket.scale(0.855), time, fl(i));
    }
}

// Knee braces rise to a low lintel. Guests can see a second bay through
// the first as they round the corner with a tankard in hand.
fn arcade(t: T, width: f32) void {
    for (sides) |s| {
        const pier = t.move(s * width * 0.5, 0, 0);
        art.draw(pier, .guild_post);
        box(pier.move(-0.809 * s, 3.435, 0).roll(s * 0.727), 0.334, 2.445, 0.457, beam, .wood);
        box(pier.move(-1.612 * s, 4.084, 0).roll(0.276 * s), 2.018, 0.193, 0.397, grain, .wood);
        rect(pier, 0, 4.357, 0, 0.784, 0.214, 0.878, grain, .wood);
    }
    rect(t, 0, 4.724, 0, width + 0.799, 0.521, 0.638, 0x47211a, .wood);
    rect(t, 0, 4.513, 0, width + 0.762, 0.067, 0.693, grain, .wood);
    for (sides) |s| rect(t, 1.615 * s, 4.739, 0, 0.194, 0.603, 0.704, iron, .metal);
}

fn rug(t: T, length: f32) void {
    box(t, length, 0.018, 2.427, 0x5d2130, .cloth);
    for (sides) |s| {
        rect(t, 0, 0.011, s * 1.062, length - 0.038, 0.007, 0.061, 0xb9773a, .cloth);
        rect(t, 0, 0.011, s * 0.901, length - 0.038, 0.007, 0.137, 0x933932, .cloth);
        for (0..17) |i| rect(t, s * 0.5 * length, 0, 0.132 * (fl(i) - 8), 0.231 - 0.066 * d.rand(i), 0.014, 0.076, 0xbc854d, .cloth);
    }
    for (0..9) |i| {
        const p = t.move((fl(i) - 4) * length / 9, 0.012, 0).yaw(pi * 0.25);
        box(p, 0.891, 0.007, 0.891, 0xa14a36, .cloth);
        rect(p, 0, 0.005, 0, 0.707, 0.007, 0.707, 0x71222a, .cloth);
        rect(p, 0, 0.009, 0, 0.203, 0.009, 0.203, 0xc58d43, .cloth);
    }
}

fn gallery(time: f32) void {
    const arch = tr(-4.86, 0, 14.591).yaw(pi / 2);
    arcade(arch, 4.922);
    if (d.scene.eye[1] < 4.84) {
        rect(arch, 0, 5.324, -3.927, 6.188, 0.762, 8.26, 0x342023, .wood);
        for (0..5) |i| rect(arch, 0, 4.914, -0.561 - 1.69 * fl(i), 6.135, 0.221, 0.248, 0x5a3428, .wood);
        for (sides) |s| rect(arch, 2.469 * s, 4.754, -3.976, 0.442, 0.417, 8.168, beam, .beam);
        box(tr(-4.977, 4.708, 12.42), 2.23, 0.175, 0.163, beam, .wood);
        lantern(layout.backLights[2].scale(0.697), time);
        lantern(layout.backLights[3].scale(0.823), time);
        lantern(layout.backLights[4].scale(0.845), time);
    }
    const trunk = tr(-5.916, floor, 16.47).yaw(pi - 0.11);
    d.shadow(trunk.move(0, 0.007, 0), 0.95, 0.63, 144);
    art.draw(trunk, .cellar_trunk);
    litCask(tr(-3.904, floor, 16.723), time);
    rug(tr(1.51, floor + 0.012, 12.931), 8.113);
    snug(layout.snug, time);
}

fn farWall(g: *const r.Game) void {
    const left = layout.door.p[0] - 1.98;
    const right = layout.door.p[0] + 1.98;
    wall(tr((west + left) * 0.5, 0, south).yaw(pi), left - west, 5);
    wall(tr((right + east) * 0.5, 0, south).yaw(pi), east - right, 1);
    for (layout.southWindows) |p| lancet(p);
    for ([_]f32{ -5.57, 14.79 }, 0..) |x, i|
        pennant(tr(x, 1.74, south - 0.891).yaw(pi), i);
    @import("entry.zig").door(g);
}

// Fade the chandelier before the moving lens reaches its candles.
pub fn overhead(time: f32) void {
    const rise = d.ease((5.45 - d.scene.eye[1]) / 1.20);
    const t = layout.wheel;
    const gap = d.scene.eye - t.p;
    const opacity = rise * d.ease((@sqrt(d.dot(gap, gap)) - 3.3) / 2.53);
    if (opacity == 0) return;
    const prev = art.immediate;
    if (opacity < 1) art.immediate = true;
    defer art.immediate = prev;
    const first = d.scene.out.count;
    wheel(t, time);
    if (opacity < 1) {
        const alpha: u32 = @intFromFloat(opacity * 255);
        for (d.scene.out.vertices[first..d.scene.out.count]) |*p| p.rgba = (p.rgba & 0xffffff) | (alpha << 24);
    }
}

pub fn room(g: *const r.Game) void {
    const time = g.clock;
    // Cut away the west arch if the tracking lens crosses it.
    const follow = switch (g.phase) {
        .aim, .rolling, .settle, .finish => true,
        .returning => g.leftFrom != .walk and g.time < 0.84,
        else => false,
    };
    const eyeX = d.scene.eye[0];
    const eyeZ = d.scene.eye[2];
    const behindArch = follow and eyeX < -3.42 and eyeZ > 11.56;
    // The shadow pass shares these batches. All four wall groups cast
    // even when the viewer turns away. The ceiling lies above lightSpace.
    boards();
    if (d.scene.eye[1] < 5.45) trusses();
    wall(tr(midX, 0, north), hallWidth, 5);
    for (layout.northWindows) |p| lancet(p);
    backRoom(time);
    for (layout.suppers, 0..) |top, i| supperTable(top, time, i == 0);
    const left = tr(west, 0, midZ).yaw(pi / 2);
    wall(left, hallDepth, 6);
    for (layout.westWindows) |p| lancet(p);
    ledger(tr(west + 0.778, 1.342, -1.72).yaw(pi / 2), time);
    for ([r.maxPlayers]f32{ -9.85, 5.87, 14.5, -13.24 }, 0..) |z, i| pennant(tr(west + 0.959, 1.911, z).yaw(pi / 2), i);
    cask(tr(west + 1.797, floor, 6.08).yaw(pi / 2), .vintners_tun);
    litCask(tr(west + 1.797, floor, 7.534), time);
    wall(tr(east, 0, midZ).yaw(-pi / 2), hallDepth, 6);
    for (layout.eastWindows) |p| lancet(p);
    taproom(time);
    if (!behindArch) gallery(time);
    farWall(g);
}
