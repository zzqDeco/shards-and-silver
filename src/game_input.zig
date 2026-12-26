const r = @import("rules.zig");
const ui = @import("ui.zig");
const expect = @import("std").testing.expect;

pub fn walking(game: *const r.Game, locked: bool) bool {
    return !locked and game.phase == .welcome and game.inn.mode == .floor and !game.help;
}

// Publish the visible buttons with their frame. generate.zig emits their
// padded edges from ui.zig so a second finger needs no call into the game.
pub const Button = enum(u5) { help, mute, language, pause, interact, back, reset, duo, skipStory };
pub const anywhere = ~@as(u32, 0);
pub fn bit(button: Button) u32 {
    return @as(u32, 1) << @backingInt(button);
}
pub fn menuMask(game: *const r.Game, board: *const r.Game, locked: bool) u32 {
    const visible = if (game.phase == .wait) board else game;
    if (locked or visible.help or game.riichi()) return anywhere;
    const toolbar = bit(.help) | bit(.mute);
    switch (game.phase) {
        .choose, .finish, .settle => return anywhere,
        .welcome => {
            if (game.inn.mode != .floor) return anywhere;
            var mask = toolbar | bit(.language) | bit(.pause);
            if (game.lesson.step != .off) mask |= bit(.skipStory);
            if (game.inn.target(game.lesson.step) != null) mask |= bit(.interact);
            return mask;
        },
        .wait => {
            if (board.drag or board.controls.precision or (board.controls.orbit and board.controls.pulled)) return 0;
            var mask = toolbar | bit(.back);
            if (board.phase != .setting) mask |= bit(.reset);
            if (board.net.canStartShort) mask |= bit(.duo);
            return mask;
        },
        else => return 0,
    }
}

fn menu(game: *const r.Game, board: *const r.Game, locked: bool, x: f32, y: f32) bool {
    const mask = menuMask(game, board, locked);
    if (mask == anywhere) return true;
    inline for (@typeInfo(Button).@"enum".field_names) |name| {
        if (mask & bit(@field(Button, name)) != 0 and @field(ui, name).contains(x, y, true)) return true;
    }
    return false;
}

fn needsNetwork(game: *const r.Game) bool {
    return switch (game.net.mode) {
        .joining, .host, .guest => true,
        else => game.net.queue == .connecting or game.net.queue == .waiting,
    };
}

// Drain snapshots and keep LAN hosts simulating while minimized or waiting
// for the drawable. Never consume UI actions or write to the previous frame.
pub fn background(game: *r.Game, warmup: *@import("warmup.zig").Range, locked: bool, dt: f32) ?[*:0]const u8 {
    if (locked or !needsNetwork(game)) return null;
    const online = @import("online.zig");
    online.backgrounding = true;
    defer online.backgrounding = false;
    const neutral = @import("draw.zig").Input{ .dt = dt, .x = 0, .y = 0, .keys = 0, .down = 0, .pressed = 0, .released = 0, .cancel = 1 };
    const visible = warmup.update(game, neutral);
    visible.net.motion.count = 0;
    return game.failure orelse visible.failure;
}

test "current floor owns the stick and all visible touch buttons" {
    var game = r.Game{ .phase = .welcome };
    const board = r.Game{};
    try expect(walking(&game, false) and !walking(&game, true));
    for ([_]ui.Rect{ ui.pause, ui.language, ui.help, ui.mute }) |target| {
        try expect(menu(&game, &board, false, target.x, target.y));
    }
    try expect(!menu(&game, &board, false, 410, 440));
    game.help = true;
    try expect(!walking(&game, false) and menu(&game, &board, false, 410, 440));
    game.help = false;
    game.inn.mode = .menu;
    try expect(!walking(&game, false));
}

test "the door and overlays accept takeover before the first walk or shot" {
    var game = r.Game{ .phase = .aim };
    const board = r.Game{};
    try expect(menuMask(&game, &board, true) == anywhere);
    try expect(menuMask(&game, &board, false) == 0);
    game.help = true;
    try expect(menuMask(&game, &board, false) == anywhere);
    game.help = false;
    for ([_]r.State{ .choose, .finish, .settle }) |phase| {
        game.phase = phase;
        try expect(menuMask(&game, &board, false) == anywhere);
    }
}

test "practice toolbar uses the visible board and preserves drags" {
    const game = r.Game{ .phase = .wait, .help = true };
    var board = r.Game{ .phase = .setting };
    try expect(!walking(&game, false));
    for ([_]ui.Rect{ ui.back, ui.help, ui.mute }) |target| {
        try expect(menu(&game, &board, false, target.x, target.y));
    }
    try expect(!menu(&game, &board, false, ui.reset.x, ui.reset.y));
    try expect(!menu(&game, &board, false, ui.duo.x, ui.duo.y));
    board.phase = .aim;
    board.net.canStartShort = true;
    try expect(menu(&game, &board, false, ui.reset.x, ui.reset.y));
    try expect(menu(&game, &board, false, ui.duo.x, ui.duo.y));
    try expect(!menu(&game, &board, false, 500, 300));
    board.drag = true;
    try expect(!menu(&game, &board, false, ui.reset.x, ui.reset.y));
    board.drag = false;
    board.controls.precision = true;
    try expect(!menu(&game, &board, false, ui.back.x, ui.back.y));
    board.controls.precision = false;
    board.help = true;
    try expect(menu(&game, &board, false, 500, 300));
}

test "only active queues and network sessions run on skipped frames" {
    var game = r.Game{};
    try expect(!needsNetwork(&game));
    game.net.queue = .connecting;
    try expect(needsNetwork(&game));
    game.net.queue = .waiting;
    try expect(needsNetwork(&game));
    game.net.queue = .unavailable;
    try expect(!needsNetwork(&game));
    for ([_]@import("online.zig").Mode{ .joining, .host, .guest }) |mode| {
        game.net.mode = mode;
        try expect(needsNetwork(&game));
    }
}
