// One set of logical 1280x720 hit targets for both input devices and HUD.
const d = @import("draw.zig");
pub const Rect = struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    padX: f32 = 0,
    padY: f32 = 0,

    // Cover the raised trim and leave room for a thumb, up to the gutter
    // between neighbors. Do not change artwork, pointer picking or sliders.
    pub fn padded(self: Rect, dx: f32, dy: f32) Rect {
        var r = self;
        r.padX = dx;
        r.padY = dy;
        return r;
    }
    pub fn bounds(self: Rect, touch: bool) [4]f32 {
        const dx = self.w / 2 + (if (touch) self.padX else 0);
        const dy = self.h / 2 + (if (touch) self.padY else 0);
        return .{ self.x - dx, self.y - dy, self.x + dx, self.y + dy };
    }
    pub fn contains(self: Rect, x: f32, y: f32, touch: bool) bool {
        const b = self.bounds(touch);
        return x >= b[0] and y >= b[1] and x < b[2] and y < b[3];
    }
    pub fn hot(self: Rect, in: d.Input) bool {
        return if (in.pressed != 0) self.contains(in.pressX, in.pressY, in.touch != 0) else self.contains(in.x, in.y, in.touch != 0);
    }
};
pub fn area(x: f32, y: f32, w: f32, h: f32) Rect {
    return .{ .x = x, .y = y, .w = w, .h = h };
}
pub const back = area(76, 54, 100, 56).padded(15, 14);
pub const pause = area(74, 54, 76, 66).padded(10, 12);
pub const language = area(1020, 54, 156, 56).padded(8, 12);
pub const help = area(1146, 54, 60, 56).padded(5, 12);
pub const mute = area(1216, 54, 60, 56).padded(5, 12);
pub const rim = area(333, 92, 142, 144);
pub const dialRadius = 49;
pub const less = area(456, 106, 62, 60).padded(3, 9);
pub const powerBar = area(d.viewport.cx, 106, 296, 62);
pub const more = area(824, 106, 62, 60).padded(3, 9);
pub const flick = area(954, 102, 156, 76).padded(10, 10);
pub const casualTab = area(480, 278, 302, 64).padded(8, 7);
pub const rankedTab = area(800, 278, 302, 64).padded(8, 7);
pub const gameChoice = area(709, 357, 396, 60).padded(12, 6);
pub const mapChoice = area(gameChoice.x, 431, gameChoice.w, gameChoice.h).padded(12, 6);
pub const startMatch = area(d.viewport.cx, 544, 264, 70).padded(12, 12);
pub const lanGame = area(494, 441, 264, 54).padded(10, 4);
pub const layout = area(786, 441, 264, 54).padded(10, 4);
pub const host = area(494, 523, 264, 64).padded(12, 11);
pub const join = area(786, 523, 264, 64).padded(12, 11);
pub const duo = area(1106, 640, 244, 62).padded(12, 11);
pub const next = area(d.viewport.cx, 541, 310, 72).padded(12, 11);
pub const rematch = area(d.viewport.cx, 520, 320, 70).padded(12, 6);
pub const leave = area(d.viewport.cx, 595, 260, 60).padded(12, 4);

pub fn key(i: usize) Rect {
    return area(476 + 164 * d.fl(i % 3), 320 + 74 * d.fl(i / 3), 148, 66).padded(8, 4);
}
pub const cancelLeft = area(155, 542, 200, 88);
pub const cancelRight = area(1125, 542, 200, 88);
pub const padThreshold = 450;
pub fn pad(x: f32) Rect {
    return if (x < padThreshold) cancelRight else cancelLeft;
}

pub const closeTable = area(923, 198, 124, 56).padded(12, 8);
pub const tutorial = area(d.viewport.cx, 269, 308, 64).padded(12, 8);
pub const skipStory = area(218, 54, 170, 60).padded(6, 9);
pub const fast = area(1145, 636, 188, 68).padded(12, 10);
pub const drill = area(351, 622, 256, 74).padded(10, 10);
pub const casual = area(640, 622, 256, 74).padded(10, 10);
pub const rise = area(929, 622, 256, 74).padded(10, 10);
pub const resumeWalk = area(d.viewport.cx, 352, 308, 66).padded(12, 9);
pub const account = area(d.viewport.cx, 436, 308, 66).padded(12, 9);
pub const quit = area(d.viewport.cx, 520, 308, 66).padded(12, 9);
pub const interact = area(1044, 565, 294, 98).padded(14, 14);
pub const stand = area(1024, 608, 260, 85).padded(14, 14);
pub const checkIn = area(343, 595, 326, 80).padded(14, 14);
pub const reset = area(159, 640, 200, 58).padded(10, 11);
pub fn found(i: usize) Rect {
    return area(505 + 270 * d.fl(i % 2), 324 + 57 * d.fl(i / 2), 247, 50).padded(9, 3);
}

pub const page = area(919, 263, 91, 48).padded(9, 5);
pub fn codeSlot(i: usize) Rect {
    return area(446 + d.fl(i) * 44 + d.fl(i / 3) * 18, 208, 44, 64);
}

test "mobile targets cover the button trim without widening mouse clicks" {
    const expect = @import("std").testing.expect;
    try expect(checkIn.contains(343.82, 637.64, true));
    try expect(stand.contains(1024.55, 652.91, true));
    try expect(back.contains(75.45, 85.09, true));
    try expect(!stand.contains(1024.55, 652.91, false));
    try expect(!stand.contains(1024, 685, true));
    try expect(!help.contains(1181, 54, true) and mute.contains(1181, 54, true));
    try expect(!host.contains(640, 523, true) and !join.contains(640, 523, true));
    try expect(startMatch.contains(640, 523, false) and !startMatch.contains(host.x, host.y, true));
}

fn separated(a: Rect, b: Rect) bool {
    return @abs(a.x - b.x) >= (a.w + b.w) / 2 + a.padX + b.padX or
        @abs(a.y - b.y) >= (a.h + b.h) / 2 + a.padY + b.padY;
}

test "neighboring mobile actions do not overlap" {
    const expect = @import("std").testing.expect;
    for ([_][2]Rect{
        .{ account, quit },          .{ language, help },        .{ help, mute },
        .{ closeTable, page },       .{ found(2), lanGame },     .{ found(3), layout },
        .{ lanGame, layout },        .{ lanGame, host },         .{ layout, join },
        .{ join, host },             .{ resumeWalk, account },   .{ leave, rematch },
        .{ tutorial, resumeWalk },   .{ skipStory, pause },      .{ drill, casual },
        .{ casual, rise },           .{ less, powerBar },        .{ powerBar, more },
        .{ more, flick },            .{ closeTable, rankedTab }, .{ casualTab, rankedTab },
        .{ casualTab, gameChoice },  .{ rankedTab, mapChoice },  .{ gameChoice, mapChoice },
        .{ startMatch, gameChoice }, .{ startMatch, mapChoice }, .{ rankedTab, gameChoice },
    }) |pair| try expect(separated(pair[0], pair[1]));
    for (0..12) |i| {
        for (0..i) |j| try expect(separated(key(i), key(j)));
    }
}
