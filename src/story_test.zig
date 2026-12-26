// First-person tutorial regression. Use production controls, camera and Jolt,
// with no profile requests, credentials, lobby or matchmaking connection.
const d = @import("draw.zig");
const r = @import("rules.zig");
const ui = @import("ui.zig");
const night = @import("first_night.zig");
const lesson = @import("lesson.zig");
const inn = @import("inn.zig");
const camera = @import("camera.zig");
const std = @import("std");
extern fn printf([*:0]const u8, ...) c_int;

const Run = struct {
    g: r.Game,
    idle: d.Input,
    fn tick(self: *Run, in: d.Input) void {
        const g = &self.g;
        if (!night.update(g, in)) r.update(g, in);
        night.after(g);
        camera.update(g, d.scene.out, in.dt);
    }
    fn rest(self: *Run, n: usize) void {
        for (0..n) |_| self.tick(self.idle);
    }
    fn click(self: *Run, rect: ui.Rect) void {
        var tap = self.idle;
        tap.x = rect.x;
        tap.y = rect.y;
        tap.pressX = rect.x;
        tap.pressY = rect.y;
        tap.pressed = 1;
        tap.released = 1;
        self.tick(tap);
    }
    fn interact(self: *Run) void {
        if (self.idle.touch != 0) return self.click(ui.interact);
        var key = self.idle;
        key.keys = 16;
        self.tick(key);
    }
    fn walk(self: *Run, x: f32, z: f32) !void {
        const a = &self.g.inn;
        var f = self.idle;
        const yaw = std.math.atan2(x - a.pos[0], a.pos[2] - z);
        if (f.touch != 0) {
            f.pressed = 1;
            f.down = 1;
            f.x = 590;
            f.y = 335;
            f.pressX = f.x;
            f.pressY = f.y;
            self.tick(f);
            f.pressed = 0;
            f.x += (yaw - a.yaw) / 0.005;
            f.stickHeld = 1;
            f.stickY = -66;
        } else {
            f.lookX = (yaw - a.yaw) / 0.0032;
            f.keys = 64;
        }
        for (0..150) |_| {
            const gap = d.v(x - a.pos[0], 0, z - a.pos[2]);
            if (d.dot(gap, gap) < 0.014) break;
            self.tick(f);
            f.lookX = 0;
        } else return error.BlockedTutorialWalk;
        self.tick(self.idle);
    }
    fn shot(self: *Run, distance: f32) !void {
        const g = &self.g;
        const body = g.bodies[0];
        const p = d.project(body.pos() + d.Y * d.s(r.crestHalf));
        if (p.x < 0 or p.x > 1280 or p.y < 0 or p.y + distance > 720) return error.TutorialPullOutside;
        var input = self.idle;
        input.x = p.x;
        input.y = p.y;
        input.pressX = p.x;
        input.pressY = p.y;
        input.pressed = 1;
        input.down = 1;
        self.tick(input);
        if (!g.drag) return error.TutorialMissedCrest;
        input.pressed = 0;
        for (1..13) |k| {
            input.y = p.y + distance * d.fl(k) / 12;
            self.tick(input);
        }
        if (distance == 0) input.y = p.y + 55;
        self.tick(input);
        input.down = 0;
        input.released = 1;
        input.y = p.y + distance;
        self.tick(input);
        if (distance == 0) {
            if (g.phase != .aim or g.drag or g.controls.precision or g.lesson.attempts != 0) return error.CancelSpentAttempt;
        } else if (g.phase != .rolling) return error.NoTutorialShot;
    }
};

pub fn run() !void {
    var f: d.Frame = undefined;
    d.scene.out = &f;
    for ([_]bool{ false, true }) |touch| {
        var it = Run{ .g = .{ .phase = .welcome, .inn = .{ .mode = .menu } }, .idle = .{ .dt = 1.0 / 60.0, .x = 0, .y = 0, .keys = 0, .pressed = 0, .released = 0, .cancel = 0, .down = 0, .touch = @intFromBool(touch), .viewWidth = if (touch) 1560 else 1280 } };
        const g = &it.g;
        it.click(ui.tutorial);
        it.rest(302);
        if (touch) it.click(ui.skipStory) else {
            var esc = it.idle;
            esc.keys = 1;
            it.tick(esc);
            it.click(ui.tutorial);
        }
        if (g.lesson.step != .off or g.inn.mode != .floor) return error.SkipTutorial;
        if (touch) it.click(ui.pause) else {
            var esc = it.idle;
            esc.keys = 1;
            it.tick(esc);
        }
        it.click(ui.tutorial);
        it.rest(302);
        if (g.phase != .welcome or g.lesson.step != .entrance) return error.MissedIntroduction;
        try it.walk(8.64, 9.6);
        it.interact();
        it.rest(43);
        if (g.lesson.step != .bar) return error.MissedBar;
        g.inn.profile = .{ .status = .ready, .period = 345 };
        it.click(ui.checkIn);
        if (g.inn.profile.status != .ready) return error.HiddenClaim;
        if (touch) it.click(ui.fast) else it.rest(475);
        if (g.inn.mode != .gift or g.lesson.step != .table) return error.MissedGift;
        it.click(ui.stand);
        it.rest(41);
        try it.walk(3.68, 9.70);
        try it.walk(3.68, 8.15);
        const aisle = g.inn.pos;
        it.interact();
        it.rest(220);
        if (g.lesson.step != .silver or g.phase != .aim) return error.MissedFirstTable;
        try it.shot(0);
        try it.shot(24);
        for (0..200) |_| {
            if (g.phase == .settle) break;
            it.tick(it.idle);
        }
        if (g.lesson.beat != .miss) return error.BadMiss;
        it.rest(74);
        if (g.lesson.step != .silver or g.phase != .aim or g.lesson.attempts != 1) return error.NoRetry;
        for ([_]lesson.Step{ .silver, .duel, .shards }, [_]f32{ 78, 120, 110 }) |step, pixels| {
            if (g.lesson.step != step or g.phase != .aim) return error.WrongPuzzle;
            try it.shot(pixels);
            for (0..480) |_| {
                if (g.phase == .settle) break;
                it.tick(it.idle);
            }
            if (g.lesson.beat != .win or g.totalShots != 0 or g.net.matchID != 0 or g.scores[0] != 0) {
                _ = printf("lesson failed: step %d, touch %d\n", @as(c_int, @backingInt(step)), it.idle.touch);
                return error.PuzzleNotSolved;
            }
            it.rest(if (step == .shards) 435 else 252);
        }
        if (g.lesson.step != .choice) return error.NoLessonEnding;
        it.click(ui.back);
        it.click(ui.help);
        if (g.phase != .settle or g.help or g.lesson.step != .choice) return error.HiddenToolbar;
        const final = g.*;
        it.click(ui.rise);
        it.click(ui.casual);
        if (g.lesson.departure != .rise or g.phase != .settle) return error.RepeatedChoice;
        it.rest(24);
        if (g.phase != .returning or g.n != 0) return error.TableReappeared;
        it.rest(68);
        if (g.phase != .welcome or g.inn.mode != .floor or @reduce(.Or, g.inn.pos != aisle) or g.lesson.step != .off) return error.TutorialReturn;
        g.* = final;
        it.click(ui.drill);
        it.rest(190);
        if (g.lesson.step != .off or g.phase != .aim or !g.training or g.net.queue != .off or g.bodies[1].alive) return error.BadFreePractice;
        it.click(ui.back);
        it.rest(68);
        if (g.phase != .welcome or g.inn.mode != .floor) return error.PracticeExit;
        g.* = final;
        it.click(ui.casual);
        it.rest(24);
        if (g.phase != .wait or g.inn.ranked or g.training or g.net.offer != 0 or g.n != 0 or g.camera.fromRange == null) return error.BadCasualEntry;
        for ([_]c_int{ 4, 6 }) |saved| {
            g.* = .{ .phase = .welcome, .inn = .{ .pos = aisle }, .lesson = lesson.State.restore(saved) };
            it.interact();
            it.rest(220);
            if (saved == 4) {
                if (g.phase != .aim or g.lesson.step != .duel) return error.ResumeDuel;
            } else {
                if (g.phase != .settle or g.lesson.step != .ending) return error.ResumeEnding;
                it.click(ui.fast);
                if (g.lesson.step != .choice) return error.SkipEnding;
            }
        }
        _ = printf("PASS First Snow touch=%d walk, sit, optional gift, cancel, retry, three physical shots, three exits, skip and resume\n", it.idle.touch);
    }
}
