// The lesson owns the local table until the player explicitly queues.
// The door, hall, daily gift and normal drills keep their regular input paths.
const r = @import("rules.zig");
const d = @import("draw.zig");
const ui = @import("ui.zig");
const lesson = @import("lesson.zig");
const controls = @import("controls.zig");

fn setBoard(g: *r.Game, step: lesson.Step) void {
    // A restored ending needs a board underneath the conversation too.
    g.lesson = .{ .step = if (step == .ending) .shards else step, .resumeAt = step };
    g.puzzle();
    if (g.failure == null) g.enter(.setting);
}

fn practice(g: *r.Game) void {
    g.lesson = .{};
    g.players = r.maxPlayers;
    g.effects = .{};
    g.layout();
    if (g.failure == null) g.enter(.setting);
}

fn casual(g: *r.Game) void {
    const inn = g.inn;
    const view = g.camera.previousView;
    g.* = g.resetPreserving();
    g.inn = inn;
    g.inn.ranked = false;
    g.nextTable = 1;
    g.camera.fromRange = view;
    g.enter(.wait);
}

fn leave(g: *r.Game) void {
    // A completed hand has already dissolved. Do not redraw it as we rise.
    if (g.lesson.departure == .rise) g.n = 0;
    g.lesson = .{};
    g.enter(.returning);
    r.sound(0, 0.55);
}

fn finishShot(g: *r.Game, in: d.Input) void {
    const story = &g.lesson;
    g.clock += in.dt;
    g.time += in.dt;
    if (story.beat == .win) {
        if (story.beatTime < 1.24) return;
        switch (story.step) {
            .silver => setBoard(g, .duel),
            .duel => setBoard(g, .shards),
            .shards => {
                story.* = .{ .step = .ending };
                g.enter(.settle);
            },
            else => unreachable,
        }
    } else if (story.beatTime >= 1.10 or (in.pressed != 0 and story.beatTime >= 0.25)) {
        // Leave the player's hands on the table. Restage only on a new lesson.
        story.beat = .play;
        story.beatTime = 0;
        g.puzzle();
        if (g.failure == null) g.enter(.aim);
    }
}

fn board(g: *r.Game, in: d.Input) void {
    const story = &g.lesson;
    const press = in.pressed != 0;
    const escape = in.keys & 1 != 0;
    if (story.step == .choice) {
        g.clock += in.dt;
        g.time += in.dt;
        if (story.departure) |route| {
            if (story.lookingDown() == 1) switch (route) {
                .drill => practice(g),
                .casual => casual(g),
                .rise => leave(g),
            };
        } else if (press or escape) {
            story.departure = if (escape or ui.rise.hot(in)) .rise else if (ui.drill.hot(in)) .drill else if (ui.casual.hot(in)) .casual else null;
            story.beatTime = 0;
        }
        return;
    }
    if (!g.help and ((escape and !controls.cancellable(g, in)) or (press and ui.back.hot(in) and !g.drag))) return leave(g);
    if (g.phase == .settle) {
        if (r.toolbar(g, in)) return;
        if (story.step == .ending) {
            g.clock += in.dt;
            g.time += in.dt;
            if (story.time >= lesson.endingSeconds or (press and ui.fast.hot(in))) story.* = .{ .step = .choice };
        } else finishShot(g, in);
        return;
    }
    r.update(g, in);
    if (g.phase == .settle) {
        story.attempts += 1;
        story.beat = if (g.puzzleWon()) .win else .miss;
        story.beatTime = 0;
        if (story.beat == .win) r.sound(5, 0.37);
    } else if (story.resumeAt == .ending and g.phase == .aim) {
        g.enter(.settle);
        story.* = .{ .step = .ending };
    }
}

// Returns true if this frame belongs to local play. The network and warm-up
// must never operate on the puzzle world's body handles.
pub fn update(g: *r.Game, in: d.Input) bool {
    const story = &g.lesson;
    const press = in.pressed != 0;
    if (g.phase == .welcome and !g.help and g.inn.mode == .menu and press and ui.tutorial.hot(in)) {
        if (story.step != .off) {
            story.* = .{};
            g.inn.mode = .floor;
        } else {
            g.* = g.resetPreserving();
            g.lesson.step = .entrance;
        }
        return true;
    }

    if (story.step == .off) {
        if (!g.training) return false;
        // Free play chosen at the end has no lobby or matchmaking socket.
        if (press and !g.help and g.phase != .setting and g.phase != .returning and
            !g.drag and !g.controls.precision and ui.reset.hot(in))
        {
            practice(g);
        } else r.update(g, in);
        return true;
    }
    if (!g.help and g.inn.mode != .menu) {
        if (g.phase != .opening) story.time += in.dt;
        story.beatTime += in.dt;
    }
    if (story.onBoard()) {
        board(g, in);
        return g.phase != .wait;
    }
    if (g.phase != .welcome or g.help) return false;
    if (g.inn.mode == .floor and press and in.touch != 0 and ui.skipStory.hot(in)) {
        story.* = .{};
        g.inn.gesture = .idle;
        return true;
    }
    if (story.step != .bar) return false;
    // Do not pass a tap through the conversation to a hidden check-in button.
    if (r.toolbar(g, in)) return true;
    g.clock += in.dt;
    g.time += in.dt;
    if (story.time >= lesson.barSeconds or (press and ui.fast.hot(in)) or in.keys & 3 != 0) {
        story.* = .{ .step = .table };
    }
    return true;
}

pub fn after(g: *r.Game) void {
    if (g.phase != .welcome) return;
    switch (g.lesson.step) {
        .entrance => if (g.inn.mode == .gift) {
            g.lesson = .{ .step = .bar };
        },
        .table => if (g.inn.mode == .online) {
            setBoard(g, g.lesson.resumeAt);
        },
        else => {},
    }
}
