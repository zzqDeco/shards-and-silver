// Tutorial performances. The actors pose in room units, even when the
// camera and the actual pieces are using the smaller physics coordinates.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const inn = @import("inn.zig");
const room = @import("layout.zig");
const lesson = @import("lesson.zig");
const staging = @import("staging.zig");
const bar = @import("bar.zig");
const cast = @import("knights.zig");
const Hand = cast.Hand;
const T = d.T;
const v = d.v;
const s = d.s;

fn span(t: f32, start: f32, end: f32) f32 {
    return d.ease((t - start) / (end - start));
}

fn speak(t: f32, start: f32, end: f32) f32 {
    const breath = span(t, start, start + 0.14) - span(t, end - 0.22, end);
    return breath * (0.49 + 0.32 * @sin(t * 24.7) + 0.18 * @sin(t * 14.1));
}

fn barKeeper(g: *const r.Game, t: f32, fetch: f32) void {
    const pour = span(t, 0, 0.38) - span(t, 1.89, 2.47);
    const tilt = span(t, 0.36, 0.76) - span(t, 1.42, 1.92);
    const admit = span(t, 2.41, 2.95) - span(t, 4.16, 4.77);
    const aside = span(t, 4.7, 5.06) - span(t, 6.71, 7.22);
    const order = span(t, 6.12, 6.59) - span(t, 7.08, 7.73);
    const turn = span(t, 0, 0.43);
    const mug = bar.drink(t);
    const pot = bar.jug(t);
    const root = room.keeper.move(0.37 * pour - 0.82 * tilt, 0, -0.74 * fetch).yaw(1.57 * fetch);
    const speech = speak(t, 0, 2.22) + speak(t, 2.32, 4.61) + speak(t, 6.22, 7.68);
    const idle = Hand{ .p = v(-1.044, 3.105, 0.72), .roll = 2.75, .curl = 0.316 };
    const grip = Hand{
        .p = cast.localPoint(root, mug.move(-0.467, 0.04, -0.20).p),
        .yaw = -0.28 + 0.15 * span(t, bar.slideStart, bar.slideEnd),
        .roll = 1.47,
        .curl = 1.31,
    };
    const cupHand = idle.mix(grip, span(t, 0, 0.24) - span(t, bar.slideEnd, 2.64));
    const resting = Hand{ .p = v(0.862 + 0.24 * @sin(g.clock * 1.4), 2.934 + 0.025 * @cos(g.clock * 2.8), 0.855 + 0.1 * @cos(g.clock * 1.4)), .yaw = -0.208, .curl = 0.433 };
    const handle = Hand{
        .p = cast.localPoint(root, pot.move(0.465, 0.54, -0.154).p),
        .yaw = -0.204 * (1 - tilt),
        .roll = -1.48 + 0.82 * tilt,
        .curl = 1.57,
    };
    const jugHand = resting.mix(handle, span(t, 0, 0.27) - span(t, 1.99, 2.48));
    const summon = Hand{ .p = v(-1.04, 3.42 + 0.064 * speech, 1.28), .yaw = -0.59, .roll = 0.31, .point = 1 };
    const chest = Hand{ .p = v(0.47, 3.03 + 0.12 * speech, 0.57), .yaw = -1.30, .roll = -1.37 };
    cast.host(root, g.clock, .{
        .crouch = fetch,
        .lean = 0.56 * pour + 0.14 * admit + 0.16 * order,
        .yaw = (-0.116 + 0.06 * @sin(g.clock * 1.19)) * (1 - turn) + 0.19 * turn - 0.39 * pour + 0.48 * tilt - 1.12 * aside,
        .pitch = 0.048 + 0.19 * pour - 0.22 * aside - 0.13 * turn + 0.056 * speech,
        .eyes = 0.48 * turn - 0.75 * pour - 1.34 * aside,
        .voice = speech,
        .smile = 0.448 + 0.34 * admit - 0.4 * aside,
        .glare = 0.48 * aside,
        .hands = .{
            cupHand.mix(summon, 0.75 * admit + order).mix(.{ .p = v(-0.8, 0.58, 1.41) }, fetch),
            jugHand.mix(chest, admit).mix(.{ .p = v(0.8, 0.58, 1.41) }, fetch),
        },
    });
}

fn atBar(g: *const r.Game) void {
    const t = if (g.lesson.step == .bar) g.lesson.time else lesson.barSeconds + g.lesson.time;
    // Reach below the counter for the old set as the player sits. Even
    // from the two seats facing the rail nobody vanishes in plain view.
    const fetch = if (g.inn.mode == .sitting and g.inn.seat != null) span(g.inn.sit, 0, 0.96) else 0;
    bar.serve(t);
    barKeeper(g, t, fetch);
    barPage(g, t, fetch);
}

fn barPage(g: *const r.Game, t: f32, fetch: f32) void {
    // Approach along the runner behind the counter, lean past the cup rack,
    // then head back towards the staff exit to fetch the serving tray.
    const arrive = span(t, 3.14, 4.83);
    const leave = span(t, 6.31, 10.94);
    const distance = 6.14 * (1 - arrive) + 13.85 * leave;
    const talk = speak(t, 4.7, 6.2);
    const lean = span(t, 4.51, 4.94) - span(t, 6.09, 6.47);
    const step = @sin(d.tau * (3 * arrive + 7 * leave)) * (1 - fetch);
    const turn = 1.57 - 0.93 * arrive - 2.21 * span(t, 6.2, 6.81) + 1.27 * span(t, 10.24, 10.94);
    const root = room.bar.move(-2.30 - distance, room.floor, -1.72 - 0.4 * d.clamp(distance / 6)).yaw(turn - (turn + 1.57) * fetch);
    cast.attendant(g, root, .{
        .crouch = fetch,
        .step = step,
        .lean = 0.66 * lean,
        .eyes = 0.83 * lean,
        .smile = lean,
        .voice = talk,
        .yaw = 0.57 * lean,
        .pitch = 0.24 * lean + 0.081 * talk + 0.14 * (1 - arrive),
        .hands = .{
            .{ .p = v(-0.91, 3.16 - 2.41 * fetch, 0.51 + 0.34 * step + 0.61 * fetch), .roll = 2.8 },
            .{ .p = v(0.84, 3.11 + 0.87 * lean + 0.17 * talk - 2.41 * fetch, 0.62 - 0.34 * step + 0.61 * fetch), .roll = -2.94 * lean, .pitch = -0.45 * lean },
        },
    }, null);
}

fn desk(g: *const r.Game) T {
    return staging.inRoom(g, (T{}).scale(1.0 / inn.tableScale));
}

fn keeperMark(g: *const r.Game) T {
    return desk(g).move(1.44, room.floor, -3.60);
}

fn endTime(g: *const r.Game) f32 {
    return if (g.lesson.step == .choice) lesson.endingSeconds + g.lesson.time else g.lesson.time;
}

const grasp = 0.84;
const tucked = 2.47;

// The old crest can be knocked across the board or off the table. Only
// take it out of the ordinary draw list if the keeper can really pick it up.
fn reachable(g: *const r.Game) bool {
    if (g.n < 2 or !g.bodies[1].alive) return false;
    const p = cast.localPoint(keeperMark(g), r.stage(g).at(g.bodies[1].pos()));
    const reach = p - v(-0.82, 2.63, 0);
    return p[1] > 2.43 and p[1] < 2.66 and p[2] > 0.65 and d.dot(reach, reach) < 3.84;
}

pub fn collected(g: *const r.Game) bool {
    return (g.lesson.step == .ending or g.lesson.step == .choice) and endTime(g) >= grasp and reachable(g);
}

fn farewell(g: *const r.Game) void {
    const t = endTime(g);
    const base = keeperMark(g);
    const lift = span(t, grasp, 1.55);
    const stash = span(t, 1.89, tucked);
    const reach = span(t, 0.09, grasp) - span(t, tucked, 2.95);
    const aside = span(t, 4.34, 4.96) - span(t, 5.65, 6.37);
    const glare = span(t, 4.77, 5.08) - span(t, 5.68, 6.34);
    const speech = speak(t, 0.15, 2.79);
    var left = Hand{ .p = v(-0.87, 2.79, 0.77), .roll = 0.24 };
    var right = Hand{ .p = v(0.97, 2.79, 0.76) };
    const canTake = reachable(g);
    if (canTake) {
        const initial = staging.inRoom(g, d.rigid(g.bodies[1].pose));
        const start = cast.localPoint(base, initial.p);
        const show = d.mix(start, v(-0.78, 3.15, 1.01), lift) + v(0, 0.14 * @sin(lift * d.pi), 0);
        const token = d.mix(show, v(-0.32, 2.15, 0.36), stash);
        if (t >= grasp and t < tucked) {
            var crest = initial.pitch(1.24 * lift);
            crest.p = base.at(token);
            m.crest(crest, 1);
        }
        const grip = Hand{ .p = token + v(-0.081, 0.17 - 0.19 * lift, -0.226), .pitch = 0.21 - 0.27 * lift, .roll = 1.29 * lift, .curl = 0.59 + 0.67 * lift };
        left = left.mix(grip, reach);
    } else {
        const rub = 0.098 * @sin(13 * t);
        left = left.mix(.{ .p = v(-0.094, 2.93 + rub, 0.86), .roll = 1.56 }, reach);
        right = right.mix(.{ .p = v(0.094, 2.93 - rub, 0.86), .roll = -1.56 }, reach);
    }
    const dismiss = Hand{ .p = v(-1.24, 3.01, 0.98), .yaw = -1.1, .point = 1 };
    cast.host(base, g.clock, .{
        .lean = (if (canTake) @as(f32, 0.92) else 0.31) * reach * (1 - lift) + 0.26 * glare,
        .yaw = -0.17 - 0.23 * reach - 1.04 * aside,
        .pitch = 0.12 + 0.43 * reach * (1 - lift) + 0.18 * stash * reach - 0.32 * aside + 0.055 * speech,
        .eyes = -0.71 * aside,
        .glare = glare,
        .smile = (0.48 + 0.47 * reach) * (1 - aside),
        .voice = speech,
        .hands = .{ left.mix(dismiss, glare), right },
    });
}

fn guide(g: *const r.Game) void {
    const t = g.lesson.time;
    const first = g.phase == .setting and (g.lesson.step == .silver or g.camera.setupStart.bar > 0.5);
    // The first turn towards the tray takes the keeper off camera. He
    // walks in from the opposite aisle and stays through every retry.
    if (first and t < 0.49) return;
    const walk = if (first) span(t, 0.49, 1.87) else 1;
    const turn = if (first) span(t, 1.02, 1.91) else 1;
    const root = keeperMark(g).move(4.61 * (1 - walk), 0, -0.26 * @sin(walk * d.pi)).yaw(-1.57 * (1 - turn));
    const step = @sin(2.5 * d.tau * walk);
    const miss = g.lesson.beat == .miss;
    const beat = g.lesson.beatTime;
    const react = if (miss) span(beat, 0, 0.24) - span(beat, 0.64, 1.08) else 0;
    const nod = if (g.lesson.beat == .win) @sin(d.pi * span(beat, 0, 0.71)) else 0;
    const cue = span(t, 1.55, 2.14) - span(t, 2.85, 3.53);
    const point = @max(cue, react);
    const coin = r.coinIndex(if (g.lesson.step == .silver) 0 else 2);
    const target = if (coin < g.n and g.bodies[coin].alive) g.bodies[coin].pos() else d.zero;
    const look = cast.localPoint(root, r.stage(g).at(target));
    const angle = std.math.atan2(look[0] + 0.82, look[2]);
    const hand = Hand{ .p = v(-0.82 + 1.36 * @sin(angle), 3.08, 1.39 * @cos(angle)), .pitch = 0.34, .yaw = angle, .point = 1 };
    const left = Hand{ .p = v(-0.87, 2.79, 0.77 + step * 0.47), .roll = 0.24 };
    const voice = if (g.lesson.resumeAt == .ending) 0 else if (miss) speak(beat, 0, 1.04) else speak(t, 0.24, 2.51) + if (g.lesson.step != .silver) speak(t, 2.65, 4.56) else 0;
    cast.host(root, g.clock, .{
        .step = step,
        .lean = 0.34 * point + 0.25 * nod,
        .yaw = -0.17 + 0.36 * angle * point + 0.051 * @sin(g.clock * 1.4),
        .pitch = 0.12 + 0.23 * point + 0.29 * nod + 0.035 * voice,
        .eyes = @sin(angle) * point,
        .smile = 0.48 + 0.44 * nod - 0.37 * react,
        .voice = voice,
        .hands = .{ left.mix(hand, point), .{ .p = v(0.97, 2.79, 0.76 - step * 0.47) } },
    });
}

fn byTable(g: *const r.Game) void {
    const ending = g.lesson.step == .ending or g.lesson.step == .choice;
    if (ending) farewell(g) else guide(g);
    // The ordinary server owns the tray during setup. Follow his last step
    // into the aisle and bring the same, now empty, tray back for the aside.
    if (g.phase == .setting) return;
    const idle = staging.service(g, r.setSeconds);
    const home = staging.inRoom(g, idle.root);
    const t = if (ending) endTime(g) else 0;
    const rest = if (ending) 1 else span(g.lesson.time, r.setSeconds, r.setSeconds + 0.77);
    const ready = if (g.lesson.beat == .win and g.lesson.step != .shards) span(g.lesson.beatTime, 0.31, 1.18) else 0;
    const walk = span(t, 0, 2.64);
    const path = d.mix(home.p, desk(g).at(v(-3.79, room.floor, -2.20)), walk) - desk(g).x * s(1.69 * @sin(walk * d.pi));
    var root = home.yaw(2.98 * rest + 0.51 * @sin(walk * d.tau) - 2.44 * span(t, 1.83, 2.72));
    root.p = path;
    const step = @sin(4 * d.tau * walk);
    const whisper = span(t, 2.43, 2.89) - span(t, 4.71, 5.12);
    const flinch = span(t, 4.83, 5.1) - span(t, 5.66, 6.53);
    const talk = speak(t, 2.8, 4.96);
    const tray = root.move(-0.52, 3.39 + 0.054 * step - 0.29 * rest * (1 - ready), 1.24).pitch(0.055).scale(staging.trayScale);
    const finish = Hand{ .p = v(1.315, 3.846, 1.121), .curl = 0 };
    const palm = finish.mix(.{ .p = v(0.92, 3.04, 0.62 - 0.31 * step) }, rest).mix(.{ .p = v(0.221, 3.846, 1.121), .curl = 0.41 }, ready);
    const hush = Hand{ .p = v(0.47, 4.50, 0.84), .pitch = -1.08, .yaw = -0.31, .roll = -1.54, .curl = 0.46 };
    cast.attendant(g, root, .{
        .step = step,
        .lean = 1.02 * whisper - 0.52 * flinch,
        .yaw = 0.347 * (1 - rest) + 0.76 * flinch - 0.488 * ready,
        .pitch = -0.16 * (1 - rest + ready) + 0.19 * whisper + 0.13 * flinch + 0.052 * talk,
        .smile = whisper,
        .eyes = flinch - 0.43 * whisper,
        .voice = talk,
        .hands = .{ .{ .p = d.zero }, palm.mix(hush, whisper) },
    }, tray);
}

pub fn draw(g: *const r.Game) void {
    switch (g.lesson.step) {
        .off, .entrance => {
            bar.ewer(bar.pitcher);
            const greeting = if (g.lesson.step == .entrance and g.phase == .welcome) speak(g.lesson.time, 0, 2.74) else 0;
            cast.keeper(room.keeper, g.clock, g.phase != .opening and g.phase != .welcome and g.phase != .returning, if (g.phase == .welcome) g.inn.reply else 0, greeting);
            if (g.lesson.step == .entrance) barPage(g, 0, 0);
        },
        .bar, .table => atBar(g),
        else => {
            bar.serve(lesson.barSeconds);
            byTable(g);
        },
    }
}
