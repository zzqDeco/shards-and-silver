const std = @import("std");
const format = std.fmt.bufPrint;
const story = @import("story_hud.zig");
const ui = @import("ui.zig");
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const gesture = @import("controls.zig");
const catalog = @import("table_catalog.zig");
const nextChoice = @import("inn.zig").nextChoice;
const view = d.viewport;
const fl = d.fl;
const fill = d.fill;
const line = d.line;
const ink: u32 = 0x120f19;
const navy: u32 = 0x221c27;
const bronze: u32 = 0x96623a;
const brass: u32 = 0xd9974e;
const honey: u32 = 0xffcf79;
const paper: u32 = 0xffefd0;
const faded: u32 = 0xd0aa83;
extern fn glyph(u32) c_int;
fn next(str: []const u8, i: *usize) u32 {
    const start = i.*;
    i.* += 1;
    const len = std.unicode.utf8ByteSequenceLength(str[start]) catch return 0xfffd;
    if (len > str.len - start) return 0xfffd;
    const code = std.unicode.utf8Decode(str[start..][0..len]) catch return 0xfffd;
    i.* = start + len;
    return code;
}
fn decimal(n: usize, buffer: *[20]u8) []const u8 {
    var value = n;
    var from = buffer.len;
    while (true) {
        from -= 1;
        buffer[from] = @intCast(value % 10);
        value /= 10;
        if (value == 0) return buffer[from..];
    }
}
test "HUD scalar boundaries and score width" {
    var pos: usize = 0;
    const sample = "酒🍺A\xf0\x9f";
    for ([_]u32{ 0x9152, 0x1f37a, 'A', 0xfffd, 0xfffd }) |c| try std.testing.expectEqual(c, next(sample, &pos));
    try std.testing.expectEqual(sample.len, pos);
    var buffer: [20]u8 = undefined;
    try std.testing.expectEqualSlices(u8, &.{0}, decimal(0, &buffer));
    try std.testing.expectEqualSlices(u8, &.{ 1, 0, 0, 0 }, decimal(1000, &buffer));
    try std.testing.expectEqualSlices(u8, &.{ 1, 8, 4, 4, 6, 7, 4, 4, 0, 7, 3, 7, 0, 9, 5, 5, 1, 6, 1, 5 }, decimal(std.math.maxInt(usize), &buffer));
}
fn adv(code: u32) f32 {
    return if (code == 32) 0.41 else if (code < 128) 0.695 else 1.073;
}
pub fn textWidth(size: f32, str: []const u8) f32 {
    var i: usize = 0;
    var w: f32 = 0;
    while (i < str.len) w += size * adv(next(str, &i));
    return w;
}
pub fn text(x: f32, y: f32, size: f32, c: u32, str: []const u8) void {
    var px = x - textWidth(size, str) * 0.5;
    var i: usize = 0;
    while (i < str.len) {
        const code = next(str, &i);
        const gap = size * adv(code);
        if (code != 32) {
            const h = @round(size * 1.205);
            d.plane(@round(px + gap * 0.5 - h * 0.5), @round(y - h * 0.5), h, h, c, 255, fl(glyph(code)));
        }
        px += gap;
    }
}
pub fn fitted(x: f32, y: f32, size: f32, width: f32, c: u32, str: []const u8) void {
    const measured = textWidth(size, str);
    text(x, y, if (measured > width) size * width / measured else size, c, str);
}
// Seven-pixel figures use a constant advance so a moving meter never jitters.
const digits = [10][7]u8{
    .{ 14, 17, 17, 17, 17, 17, 14 },
    .{ 4, 12, 4, 4, 4, 4, 14 },
    .{ 14, 17, 1, 2, 4, 8, 31 },
    .{ 30, 1, 1, 14, 1, 1, 30 },
    .{ 2, 6, 10, 18, 31, 2, 2 },
    .{ 31, 16, 16, 30, 1, 1, 30 },
    .{ 6, 8, 16, 30, 17, 17, 14 },
    .{ 31, 1, 2, 4, 8, 8, 8 },
    .{ 14, 17, 17, 14, 17, 17, 14 },
    .{ 14, 17, 17, 15, 1, 2, 12 },
};
pub fn num(x: f32, y: f32, size: f32, c: u32, n: usize) void {
    const unit = @round(size / 8);
    var buffer: [20]u8 = undefined;
    const places = decimal(n, &buffer);
    const start = @round(x - (fl(places.len) * 6 - 1) * unit * 0.5);
    const top = @round(y - 3.5 * unit);
    for (places, 0..) |digit, i| {
        const left = start + fl(i) * 6 * unit;
        for (digits[digit], 0..) |bits, row| for (0..5) |col| {
            if (bits & (@as(u8, 1) << @intCast(4 - col)) != 0) fill(left + fl(col) * unit, top + fl(row) * unit, unit, unit, c, 255);
        };
    }
}

pub fn diamond(x: f32, y: f32, n: f32, c: u32) void {
    for (0..5) |i| {
        const w = fl(@min(i + 1, 5 - i));
        fill(x - w * n, y + (fl(i) - 2.5) * n, n * w * 2, n, c, 255);
    }
}
pub fn cut(x: f32, y: f32, w: f32, h: f32, c: u32, a: u32) void {
    fill(x - w / 2 + 8, y - h / 2, w - 16, 4, c, a);
    fill(x - w / 2 + 4, y - h / 2 + 4, w - 8, 4, c, a);
    fill(x - w / 2, y - h / 2 + 8, w, h - 16, c, a);
    fill(x - w / 2 + 4, y + h / 2 - 8, w - 8, 4, c, a);
    fill(x - w / 2 + 8, y + h / 2 - 4, w - 16, 4, c, a);
}
fn stamp(x: f32, y: f32, rows: [11]u16, size: f32, c: u32) void {
    for (rows, 0..) |bits, row| for (0..11) |col| {
        if (bits & (@as(u16, 1) << @intCast(10 - col)) != 0) fill(x + size * (fl(col) - 5.5), y + size * (fl(row) - 5.5), size, size, c, 255);
    };
}
pub fn icon(x: f32, y: f32, id: usize, size: f32, c: u32) void {
    stamp(x, y, m.emblems[id], size, c);
}
// Nine-row carved lettering designed for the tavern sign.
fn letter(ch: u8) [9]u8 {
    return switch (ch) {
        'S' => .{ 62, 99, 97, 112, 62, 7, 67, 99, 62 },
        'H' => .{ 119, 99, 99, 99, 127, 99, 99, 99, 119 },
        'A' => .{ 8, 28, 54, 54, 99, 127, 99, 99, 119 },
        'R' => .{ 126, 99, 99, 99, 126, 108, 102, 99, 115 },
        'D' => .{ 124, 102, 99, 99, 99, 99, 99, 102, 124 },
        'I' => .{ 126, 24, 24, 24, 24, 24, 24, 24, 126 },
        'L' => .{ 120, 96, 96, 96, 96, 96, 97, 99, 127 },
        'V' => .{ 119, 99, 99, 99, 54, 54, 28, 28, 8 },
        'E' => .{ 127, 99, 97, 100, 124, 100, 97, 99, 127 },
        '&' => .{ 56, 108, 108, 56, 61, 103, 102, 102, 59 },
        ' ' => .{ 0, 0, 0, 0, 0, 0, 0, 0, 0 },
        else => unreachable,
    };
}
pub fn sign(x: f32, y: f32, word: []const u8, step: f32, gold: bool) void {
    const left = x - (fl(word.len) * 8 - 1) * step / 2;
    for (0..3) |pass| for (word, 0..) |ch, idx| {
        const rows = letter(ch);
        for (rows, 0..) |bits, row| for (0..7) |i| {
            const mask = @as(u8, 1) << @intCast(6 - i);
            if (bits & mask == 0) continue;
            const px = left + fl(idx * 8 + i) * step;
            const py = y + fl(row) * step;
            if (pass == 0) fill(px - 2, py - 2, step + 4, step + 8, 0x180f1e, 255) else if (pass == 1) fill(px, py + 3, step, step, if (gold) 0x9c4926 else 0x485067, 255) else {
                const c = if (gold) ([_]u32{ 0xfff7cc, 0xffe9a1, 0xffe198, 0xffda74, 0xf3ae44, 0xffcc63, 0xffc769, 0xffb94a, 0xe89339 })[row] else ([_]u32{ 0xfffbe6, 0xfff5dc, 0xffe5b0, 0xe8dcc7, 0xadbcc7, 0xd0ddde, 0xe6e9dc, 0xbac5ca, 0x99aebc })[row];
                fill(px, py, step, step, c, 255);
                if (row == 0 or rows[row - 1] & mask == 0) fill(px, py, step, 1, 0xfffae6, 255);
            }
        };
    };
}
pub fn filigree(x: f32, y: f32, w: f32) void {
    diamond(x, y, 2.6, honey);
    diamond(x, y, 1.2, ink);
    for (r.sides) |dir| {
        diamond(x + dir * 17, y, 1.1, brass);
        const edge = x + dir * w * 0.5;
        line(x + dir * 24, y, edge, y, 2, brass, 200);
        fill(edge - 2, y - 2, 4, 4, honey, 255);
    }
}

// Brass hanging signs for the actions. Let the wood, people and fire show through gaps.
pub fn plaque(x: f32, y: f32, w: f32, h: f32, edge: u32) void {
    cut(x, y + 2, w + 4, h + 5, ink, 176);
    cut(x, y, w, h, edge, 234);
    cut(x, y, w - 4, h - 4, navy, 255);
    fill(x - w / 2 + 10, y - h / 2 + 3, w - 20, 2, 0x463039, 221);
}

fn folio(y: f32, w: f32, h: f32) void {
    fill(view.left, view.top, view.fullWidth, view.fullHeight, ink, 118);
    plaque(view.cx, y, w, h, brass);
    for (r.sides) |a| for (r.sides) |b| {
        const x0 = view.cx + a * (w / 2 - 13);
        const y0 = y + b * (h / 2 - 13);
        line(x0, y0, x0 - a * 37, y0, 2, bronze, 245);
        line(x0, y0, x0, y0 - b * 25, 2, bronze, 245);
        diamond(x0, y0, 2, honey);
        diamond(x0, y0, 1, ink);
    };
}

pub fn button(in: d.Input, area: ui.Rect, title: []const u8) void {
    const x = area.x;
    const y = area.y;
    const w = area.w;
    const h = area.h;
    const hot = area.hot(in);
    const cy = y + if (hot and in.down != 0) @as(f32, 3) else 0;
    cut(x, cy + 4, w + 6, h - 1, ink, 220);
    cut(x, cy + 4, w, h - 8, 0x8f401e, 255);
    cut(x, cy, w, h - 8, 0xffecaa, 255);
    cut(x, cy, w - 6, h - 14, 0x783e22, 255);
    cut(x, cy, w - 10, h - 18, if (hot) 0xffd374 else 0xe79d43, 255);
    fill(x - w / 2 + 9, cy - h / 2 + 14, w - 18, h / 2 - 14, 0xffdf83, if (hot) 222 else 190);
    fill(x - w / 2 + 13, cy + h / 2 - 17, w - 26, 4, 0xcc7731, 196);
    for (r.sides) |side| {
        const px = x + side * (w / 2 - 27);
        line(px, cy - 13, px, cy + 13, 2, 0x8f4623, 246);
        diamond(px, cy, 2.4, 0x803d21);
        diamond(px, cy, 1.1, 0xffefb2);
    }
    fitted(x, cy + 1, 27, w - 78, 0xffdf86, title);
    fitted(x, cy - 1, 27, w - 78, 0x392126, title);
}

const epoch = @import("std").time.epoch;
const clock = struct {
    extern fn time(t: ?*isize) isize;
};

fn calendarDay(period: u64, now: isize) ?epoch.EpochDay {
    // The server period wins. Only preview the inn's 04:00 UTC+8 day
    // from a valid local clock while waiting for the profile.
    const day = if (period != 0) period else if (now >= 0) (@as(u64, @intCast(now)) + 4 * 3600) / 86400 else return null;
    if (day > @import("rank.zig").lastCalendarDay) return null;
    return .{ .day = @intCast(day) };
}

fn calendar(g: *const r.Game, in: d.Input) void {
    const p = &g.inn.profile;
    const w = g.words();
    var buf: [96]u8 = undefined;
    const cx = ui.checkIn.x;
    cut(cx, 392, 543, 562, ink, 190);
    cut(cx, 384, 538, 559, brass, 255);
    cut(cx, 384, 532, 553, 0x2d1c26, 253);
    cut(cx, 384, 517, 538, 0x211924, 250);
    for (r.sides) |side| {
        diamond(cx + 244 * side, 132, 5, honey);
        diamond(cx + 244 * side, 636, 5, honey);
    }
    text(cx, 158, 34, honey, w.daily);
    filigree(cx, 192, 419);
    const day = calendarDay(p.period, if (p.period == 0) clock.time(null) else 0) orelse {
        fitted(cx, 358, 20, 458, paper, if (p.loading()) w.dialing else w.giftHint);
        if (p.status == .unavailable) button(in, ui.checkIn, w.retryGift);
        return;
    };
    const year = day.calculateYearDay();
    const date = year.calculateMonthDay();
    const offset = (day.day + 3 - date.day_index) % 7;
    text(cx, 219, 23, paper, format(&buf, "{d} / {d:0>2}", .{ year.year, @backingInt(date.month) }) catch unreachable);
    for (w.weekdays, 0..) |name, i| text(cx + (fl(i) - 3) * 65, 257, 19, honey, name);
    const count = epoch.getDaysInMonth(year.year, date.month);
    for (0..count) |i| {
        const pos = offset + i;
        const x = cx + (fl(pos % 7) - 3) * 65;
        const y = 296 + fl(pos / 7) * 39;
        const today = i == date.day_index;
        const confirmed = today and p.status == .ready and p.claimed;
        if (today) cut(x, y, 54, 35, if (confirmed) 0x266758 else honey, 255);
        if (confirmed) {
            line(x - 11, y, x - 3, y + 8, 5, 0xfff1ba, 255);
            line(x - 3, y + 8, x + 12, y - 9, 5, 0xfff1ba, 255);
        } else {
            text(x, y, 22, if (today) ink else paper, format(&buf, "{d}", .{i + 1}) catch unreachable);
        }
    }
    const note = switch (p.status) {
        .ready => format(&buf, "+{s}     {s}   {s}", .{ p.amount(1), w.balance, p.amount(0) }) catch unreachable,
        .unavailable => w.giftHint,
        else => w.dialing,
    };
    fitted(cx, 531, 20, 458, paper, note);
    if (p.status == .ready and p.claimed) {
        text(cx, ui.checkIn.y, 25, 0xa4e5b1, w.claimed);
    } else if (!p.loading()) {
        button(in, ui.checkIn, switch (p.status) {
            .ready => w.claim,
            else => w.retryGift,
        });
    }
}

fn welcome(g: *const r.Game, in: d.Input) void {
    if (g.inn.mode == .menu) {
        sign(172.5, 31, "SHARDS", 5, true);
        sign(172.5, 86, "& SILVER", 3, false);
        const glint = @round(4 * @max(0, @sin(g.clock * 1.83)));
        fill(63 - glint, 29, glint * 2 + 6, 2, 0xffffe0, 222);
        fill(65, 26 - glint, 2, glint * 2 + 8, 0xffffe0, 222);
    }
    const lang = ui.language;
    plaque(lang.x, lang.y, lang.w - 6, lang.h - 11, if (lang.hot(in)) honey else bronze);
    text(lang.x, lang.y - 1, 21, paper, g.locale().other().copy().language);
    const w = g.words();
    const a = g.inn;
    if (g.net.errorHint) |hint| {
        cut(view.cx, 139, 640, 47, ink, 215);
        fitted(view.cx, 139, 21, 600, 0xffb588, hint.text(g.locale()));
    }
    switch (a.mode) {
        .menu => {
            if (in.touch != 0) folio(318, 478, 411) else folio(360, 478, 495);
            text(view.cx, 170, 33, honey, w.menu);
            filigree(view.cx, 207, 210);
            button(in, ui.tutorial, story.menuCaption(g));
            button(in, ui.resumeWalk, w.resumeWalk);
            if (in.touch == 0) button(in, ui.quit, w.quit);
            button(in, ui.account, w.signOut);
        },
        .floor => {
            if (a.target(g.lesson.step)) |seat| {
                button(in, ui.interact, if (g.lesson.step == .off) seat.prompt(w) else w.sit);
            }
            if (in.touch != 0) {
                const pause = ui.pause;
                plaque(pause.x, pause.y, pause.w - 8, pause.h - 10, if (pause.hot(in)) honey else bronze);
                for (r.sides) |dir| fill(pause.x + dir * 8 - 4, pause.y - 12, 8, 24, honey, 255);
                const stick = @import("inn.zig").movement(in);
                const x = if (in.stickHeld != 0) in.stickStartX else 139;
                const y = if (in.stickHeld != 0) in.stickStartY else 569;
                for (0..24) |i| {
                    const p = d.circle(fl(i) * d.tau / 24);
                    const q = d.circle(fl(i + 1) * d.tau / 24);
                    line(x + p[0] * 67, y + p[2] * 67, x + q[0] * 67, y + q[2] * 67, 3, honey, 153);
                }
                diamond(x + stick[0] * 57, y + stick[2] * 57, 9, honey);
            }
        },
        .sitting, .rising => {},
        .stool, .gift => {
            if (a.mode == .gift) calendar(g, in);
            button(in, ui.stand, w.stand);
        },
        .online, .entry => onlineTable(g, in),
        .lan => {
            folio(365, 756, 462);
            closeTable(in, w.close);
            text(view.cx, 200, 33, honey, w.tableTwo);
            fitted(view.cx, 265, 22, 437, paper, w.nearby);
            if (g.net.foundCount > 4) {
                const page = ui.page;
                plaque(page.x, page.y, page.w, page.h, if (page.hot(in)) honey else brass);
                num(page.x - 22, page.y, 19, honey, g.net.offset / 4 + 1);
                text(page.x, page.y, 19, faded, "/");
                num(page.x + 22, page.y, 19, honey, (g.net.foundCount + 3) / 4);
            }
            if (g.net.foundCount == 0) fitted(view.cx, 340, 21, 640, faded, if (g.net.discoveryFailed) w.useCode else w.looking);
            for (g.net.visibleTables(), 0..) |code, i| {
                const area = ui.found(i);
                plaque(area.x, area.y, area.w, area.h, if (area.hot(in)) honey else bronze);
                var n = code;
                for (0..9) |j| {
                    num(area.x + 80 - fl(j) * 18 - fl(j / 3) * 8, area.y, 22, honey, n % 10);
                    n /= 10;
                }
            }
            const zh = g.locale() == .zh;
            choice(in, ui.lanGame, catalog.gameTitle(g.nextTable, zh));
            if (nextChoice(g.nextTable, .map, .lan) != null) {
                choice(in, ui.layout, catalog.title(g.nextTable, zh));
            } else if (catalog.isRiichi(g.nextTable)) {
                fitted(ui.layout.x, ui.layout.y, 21, ui.layout.w, paper, w.eastSetup);
            }
            button(in, ui.host, w.host);
            button(in, ui.join, w.manual);
        },
    }
}

const jade = 0x94dfc9;
const die = [11]u16{
    0,             0b01111111110, 0b01000000010, 0b01010001010, 0b01000000010,
    0b01000100010, 0b01000000010, 0b01010001010, 0b01000000010, 0b01111111110,
    0,
};
const crown = [11]u16{
    0,             0b00000100000, 0b10001110001, 0b11001110011, 0b11111111111,
    0b01111111110, 0b01101110110, 0b00111111100, 0,             0b00111111100,
    0,
};

fn modeTab(in: d.Input, tab: enum { casual, ranked }, title: []const u8, active: bool) void {
    const ranked = tab == .ranked;
    const area = if (ranked) ui.rankedTab else ui.casualTab;
    const accent: u32 = if (ranked) honey else jade;
    const edge = if (active) accent else if (area.hot(in)) paper else bronze;
    const bottom = area.y + area.h / 2;
    cut(area.x, area.y, area.w, area.h, edge, if (active) 230 else 163);
    cut(area.x, area.y, area.w - 4, area.h - 4, if (!active) ink else if (ranked) 0x51301f else 0x1f4142, 255);
    const label = if (active) paper else if (area.hot(in)) honey else faded;
    stamp(area.x - textWidth(27, title) / 2 - 10, area.y, if (ranked) crown else die, 3, if (active) accent else label);
    text(area.x + 23, area.y, 27, label, title);
    if (active) {
        fill(area.x - area.w / 2 + 8, bottom - 4, area.w - 16, 4, accent, 255);
        diamond(area.x, bottom, 3, accent);
        diamond(area.x, bottom, 1.4, ink);
    }
}

fn onlineTable(g: *const r.Game, in: d.Input) void {
    const w = g.words();
    const ranked = g.inn.mode == .entry;
    folio(369, 756, 492);
    closeTable(in, w.close);
    text(view.cx, ui.closeTable.y, 30, honey, w.tableOne);
    modeTab(in, .casual, w.casual, !ranked);
    modeTab(in, .ranked, w.ranked, ranked);

    if (!ranked) {
        const zh = g.locale() == .zh;
        const configured = @import("online.zig").configured();
        text(420, ui.gameChoice.y, 23, jade, w.gameLabel);
        choice(in, ui.gameChoice, catalog.gameTitle(g.choice, zh));
        if (nextChoice(g.choice, .map, .casual) != null) {
            text(420, ui.mapChoice.y, 23, jade, w.mapLabel);
            choice(in, ui.mapChoice, catalog.title(g.choice, zh));
        } else if (catalog.isRiichi(g.choice)) {
            fitted(view.cx, ui.mapChoice.y, 22, 636, honey, w.eastPoints);
        }
        const preview = !configured and catalog.isRiichi(g.choice);
        fitted(view.cx, 481, 21, 636, paper, if (configured) w.matchmaking else if (preview) w.door.offline else w.offline);
        button(in, ui.startMatch, if (configured) w.casualStart else if (preview) w.previewCourt else w.practice);
        return;
    }

    const p = &g.inn.profile;
    if (p.loading()) {
        text(view.cx, 393, 24, faded, w.dialing);
        return;
    }
    if (p.status == .ready) {
        var buf: [128]u8 = undefined;
        fitted(view.cx, 361, 29, 612, paper, p.rank.label(w, &buf));
        diamond(view.cx, 422, 2, brass);
        fitted(ui.casualTab.x, 422, 23, 285, faded, format(&buf, "{s}  {s}", .{ w.balance, p.amount(0) }) catch unreachable);
        fitted(ui.rankedTab.x, 422, 23, 285, honey, format(&buf, "{s}  {s}", .{ w.entryFee, p.amount(2) }) catch unreachable);
        fitted(view.cx, 481, 21, 636, paper, if (p.canQueue()) w.searchInfo else w.ineligible);
    } else fitted(view.cx, 393, 23, 620, faded, w.noRank);
    button(in, ui.startMatch, if (p.canQueue()) w.confirmRanked else w.practice);
}

fn choice(in: d.Input, area: ui.Rect, title: []const u8) void {
    const hot = area.hot(in);
    plaque(area.x, area.y, area.w, area.h - 3, if (hot) honey else brass);
    fitted(area.x - 10, area.y, 24, area.w - 52, if (hot) honey else paper, title);
    for (r.sides) |side| line(area.x + area.w * 0.5 - 26, area.y + side * 7, area.x + area.w * 0.5 - 19, area.y, 3, honey, 255);
}

fn closeTable(in: d.Input, caption: []const u8) void {
    const area = ui.closeTable;
    const hot = area.hot(in);
    plaque(area.x, area.y, area.w, area.h - 4, if (hot) honey else brass);
    for (r.sides) |signY| line(area.x - 45, area.y - signY * 8, area.x - 29, area.y + signY * 8, 3, honey, 255);
    fitted(area.x + 13, area.y, 21, area.w - 52, if (hot) honey else paper, caption);
}

pub fn back(in: d.Input, caption: []const u8) void {
    const hot = ui.back.hot(in);
    plaque(ui.back.x, ui.back.y, ui.back.w - 6, ui.back.h - 11, if (hot) honey else bronze);
    for (r.sides) |signY| line(ui.back.x - 31, ui.back.y, ui.back.x - 23, ui.back.y + signY * 8, 3, honey, 255);
    fitted(ui.back.x + 8, ui.back.y - 1, 20, 62, paper, caption);
}

fn controls(g: *const r.Game, in: d.Input) void {
    if (!g.rankedActive() and g.phase != .welcome and g.phase != .finish) back(in, g.words().tavern);
    plaque(ui.help.x, ui.help.y, 46, 45, if (ui.help.hot(in)) honey else bronze);
    text(ui.help.x, ui.help.y - 1, 26, honey, "?");
    mute(g, in);
}

pub fn mute(g: *const r.Game, in: d.Input) void {
    plaque(ui.mute.x, ui.mute.y, 46, 45, if (ui.mute.hot(in)) honey else bronze);
    fill(ui.mute.x - 13, ui.mute.y - 5, 6, 10, honey, 255);
    fill(ui.mute.x - 7, ui.mute.y - 8, 4, 16, honey, 255);
    fill(ui.mute.x - 3, ui.mute.y - 11, 3, 22, honey, 255);
    if (g.muted) {
        line(ui.mute.x + 4, ui.mute.y - 5, ui.mute.x + 13, ui.mute.y + 5, 3, 0xf88863, 255);
        line(ui.mute.x + 13, ui.mute.y - 5, ui.mute.x + 4, ui.mute.y + 5, 3, 0xf88863, 255);
    } else {
        fill(ui.mute.x + 4, ui.mute.y - 4, 3, 8, honey, 255);
        fill(ui.mute.x + 10, ui.mute.y - 8, 3, 16, honey, 255);
    }
}

fn cancelTarget(g: *const r.Game, in: d.Input) void {
    const p = gesture.cancelZone(g);
    const w = gesture.cancelWidth;
    const h = gesture.cancelHeight;
    const locked = g.controls.cancelled;
    const hot = g.controls.precision and ui.pad(g.start.x).hot(in);
    const edge: u32 = if (locked) paper else if (hot) honey else 0xe87e59;
    const face: u32 = if (locked) 0xa52b30 else if (hot) 0x732e30 else 0x301b25;

    cut(p.x, p.y + 3, w + 4, h + 4, ink, 184);
    cut(p.x, p.y, w, h, edge, 255);
    cut(p.x, p.y, w - 6, h - 6, face, 255);
    fill(p.x - w / 2 + 12, p.y - h / 2 + 5, w - 24, 3, edge, 98);
    for (r.sides) |s| diamond(p.x + s * (w / 2 - 13), p.y, 1.4, edge);

    // A fingertip can cover the middle of the target after the pull locks.
    const lift = locked and in.touch != 0;
    const x = if (lift) p.x else if (locked) p.x - 61 else p.x - 37;
    const step: f32 = if (lift) 6 else 4;
    for (0..7) |i| {
        const t = fl(i) - 3;
        for (r.sides) |s| fill(x + t * step - step, p.y + s * t * step - step, 2 * step, 2 * step, edge, 255);
    }
    const y = if (lift) p.y - h / 2 - 34 else p.y;
    if (lift) plaque(p.x, y, 154, 48, edge);
    fitted(if (lift) p.x else p.x + 19, y, if (locked) 25 else 28, 95, paper, if (locked) g.words().release else g.words().cancel);
}

fn codeDigit(ch: u8) ?u8 {
    return if (std.ascii.isDigit(ch)) ch - '0' else null;
}

fn keypad(g: *const r.Game, in: d.Input) void {
    folio(view.cy, 622, 566);
    text(view.cx, 136, 29, honey, g.words().keypad);
    for (g.net.digits, 0..) |ch, i| {
        const slot = ui.codeSlot(i);
        if (g.net.editing == i) cut(slot.x, slot.y + 1, slot.w - 2, slot.h - 6, 0x834925, 248);
        fill(slot.x - slot.w / 2 + 5, slot.y + slot.h / 2 - 4, slot.w - 10, 2, if (ch != ' ') honey else bronze, 255);
        if (codeDigit(ch)) |value| num(slot.x, slot.y, 32, paper, value);
    }
    const ready = g.net.digits[8] != ' ';
    for (0..12) |i| {
        const key = ui.key(i);
        const x = key.x;
        const y = key.y;
        const hot = key.hot(in);
        plaque(x, y, key.w - 3, key.h - 5, if (i == 11 and ready or hot) honey else bronze);
        switch (i) {
            9 => text(x, y, 22, if (g.net.digits[0] != ' ') paper else bronze, g.words().erase),
            11 => text(x, y, 22, if (ready) honey else bronze, g.words().enter),
            else => num(x, y, 27, paper, if (i == 10) 0 else i + 1),
        }
    }
    if (g.net.errorHint) |hint| fitted(view.cx, 604, 19, 567, 0xffb588, hint.text(g.locale())) else text(view.cx, 604, 19, faded, g.words().network);
}

fn playerLabel(g: *const r.Game, id: usize) []const u8 {
    if (g.localPlayer() == id) return g.words().self[id];
    return if (id == 0 and g.net.matchID == 0) g.words().owner else g.words().names[id];
}

const powerBarInset: f32 = 12;

fn powerBarMark(power: f32) f32 {
    const bar = ui.powerBar;
    const left = bar.x - bar.w / 2 + powerBarInset;
    const span = bar.w - 2 * powerBarInset;
    return left + span * (power - 0.04) / 0.96;
}

fn fineAim(g: *const r.Game, in: d.Input) void {
    const ring = ui.rim;
    const color = r.colors[g.player];
    cut(646, 98, 804, 168, ink, 236);
    const right = gesture.dialRight();
    const forward = d.cross(d.Y, right);
    const x = ring.x + ui.dialRadius * d.dot(g.strike, right) / r.radius;
    const y = ring.y - ui.dialRadius * d.dot(g.strike, forward) / r.radius;
    // The center is the seat emblem. Only the perimeter accepts a mark.
    for (0..48) |i| {
        const dir = d.circle(d.tau * fl(i) / 48);
        const rx = ring.x + ui.dialRadius * dir[0];
        const ry = ring.y + ui.dialRadius * dir[2];
        const n: f32 = if (i % 6 == 0) 8 else 4;
        line(rx, ry, rx + n * dir[0], ry + n * dir[2], 3, if (i % 6 == 0) honey else bronze, 255);
    }
    icon(ring.x, ring.y, g.player, 4, color);
    diamond(x, y, 5, ink);
    diamond(x, y, 4, honey);
    diamond(x, y, 2, color);

    const bar = ui.powerBar;
    const left = bar.x - bar.w / 2 + powerBarInset;
    const span = bar.w - 2 * powerBarInset;
    const mark = powerBarMark(g.power);
    fitted(565, 51, 22, 94, paper, g.words().powerLabel);
    num(656, 51, 29, honey, @intFromFloat(@round(100 * g.power)));
    text(711, 51, 22, honey, "%");
    fill(left, bar.y - 3, span, 6, bronze, 255);
    fill(left, bar.y - 3, mark - left, 6, color, 255);
    for (0..13) |i| {
        const tick = left + fl(i) * span / 12;
        fill(tick - 1, bar.y - 9, 2, 18, if (tick < mark) color else brass, 212);
    }
    diamond(mark, bar.y, 6, ink);
    diamond(mark, bar.y, 4.5, honey);
    for ([_]ui.Rect{ ui.less, ui.more }, 0..) |item, i| {
        plaque(item.x, item.y, item.w - 10, item.h - 10, if (item.hot(in)) honey else bronze);
        fill(item.x - 11, item.y - 2, 22, 4, paper, 255);
        if (i == 1) fill(item.x - 2, item.y - 11, 4, 22, paper, 255);
    }
    fitted(view.cx, 154, 18, 500, faded, g.words().precision);
    button(in, ui.flick, g.words().flick);
}

fn scoreboard(g: *const r.Game, in: d.Input) void {
    plaque(190, 54, 94, 45, bronze);
    fitted(190, 53, 19, 82, paper, g.words().rounds[g.round]);
    if (g.controls.precision) return fineAim(g, in);
    for (0..g.players) |i| {
        const x = view.cx + (2 * fl(i) + 1 - fl(g.players)) * 81;
        const alive = g.bodies[i].alive;
        const c = if (alive) r.colors[i] else 0x948082;
        const active = g.player == i and alive;
        cut(x, 48, 154, 54, ink, if (active) 223 else 172);
        if (active) {
            fill(x - 67, 20, 134, 3, c, 255);
            diamond(x, 20, 1.9, c);
        }
        icon(x - 51, 48, i, 3, c);
        num(x + 48, 47, 25, if (active) honey else paper, g.scores[i]);
        fitted(x - 5, 40, 19, 62, if (active) paper else 0xe0ccae, if (g.localPlayer() == i) g.words().you else g.words().names[i]);
        if (alive) {
            for (0..3) |j| diamond(x - 22 + fl(j) * 17, 61, 1.65, if (j + g.shots[i] < 3) c else 0x644851);
        } else text(x - 5, 61, 16, 0xef8159, g.words().out);
    }
}

fn arrived(g: *const r.Game) void {
    if (g.time < 1.6) {
        cut(view.cx, 54, 421, 50, ink, 205);
        fitted(view.cx, 54, 22, 394, honey, g.words().matched);
    }
    for (0..g.players) |i| {
        if (i == g.localPlayer()) continue;
        const age = g.time - fl(r.arrivalIndex(g, i)) * r.guestStagger - 0.32;
        if (age < 0) continue;
        const x = view.cx + (2 * fl(r.arrivalIndex(g, i)) + 2 - fl(g.players)) * 80;
        const y = 646 + @round(18 * (1 - d.ease(age / 0.24)));
        cut(x, y, 144, 50, ink, 190);
        icon(x - 31, y, i, 3, r.colors[i]);
        fitted(x + 23, y, 22, 76, paper, g.words().names[i]);
    }
}

pub fn rankChange(buf: []u8, title: []const u8, delta: i64) []const u8 {
    return format(buf, "{s}   ({s}{d})", .{ title, if (delta > 0) "+" else "", delta }) catch unreachable;
}

test "calendar bounds and server reset day override" {
    const expect = std.testing.expect;
    const last = @import("rank.zig").lastCalendarDay;
    try expect(calendarDay(last, -1).?.calculateYearDay().year == 9999);
    try expect(calendarDay(last + 1, 0) == null and calendarDay(std.math.maxInt(u64), 0) == null);
    try expect(calendarDay(0, -1) == null and calendarDay(0, std.math.maxInt(isize)) == null);
    try expect(calendarDay(0, 20 * 3600 - 1).?.day == 0 and calendarDay(0, 20 * 3600).?.day == 1);
}

test "LAN blanks, signed rank changes and restored seat cover" {
    const expect = std.testing.expect;
    var g = r.Game{};
    for (g.net.digits) |ch| try expect(codeDigit(ch) == null);
    try expect(codeDigit('0') == 0 and codeDigit('9') == 9 and codeDigit(':') == null);
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("LP   (+25)", rankChange(&buf, "LP", 25));
    try std.testing.expectEqualStrings("LP   (-25)", rankChange(&buf, "LP", -25));
    try std.testing.expectEqualStrings("LP   (0)", rankChange(&buf, "LP", 0));
    g.phase = .aim;
    g.net = .{ .matchID = 123, .paused = true, .rejoin = .awaiting_snapshot };
    try expect(g.awaitingBoard());
    g.net.live = true;
    try expect(!g.awaitingBoard());
    g.variant = 2;
    g.net = .{ .matchID = 123 };
    g.mahjong = .{};
    try expect(g.awaitingBoard());
    g.net.live = true;
    g.mahjong.phase = 'd';
    try expect(!g.awaitingBoard());
}

const settleStride: f32 = 68;
const settleNameOffset: f32 = -20;
const settleScoreOffset: f32 = 38;

fn settleColumnX(players: usize, i: usize) f32 {
    return view.cx + (2 * fl(i) + 1 - fl(players)) * settleStride;
}

test "4-player settle totals fit inside folio bounds and fine-aim diamond clears side plaques" {
    const expect = std.testing.expect;
    const folioLeft = view.cx - 280;
    const folioRight = view.cx + 280;
    const scoreHalf: f32 = (2 * 6 - 1) * @round(@as(f32, 24) / 8) * 0.5;
    for ([_]@import("i18n.zig").Language{ .en, .zh }) |lang| {
        const names = lang.copy().names;
        var prevRight: f32 = folioLeft;
        for (names, 0..) |name, i| {
            const x = settleColumnX(4, i);
            const nameHalf = textWidth(21, name) * 0.5;
            const nameLeft = x + settleNameOffset - nameHalf;
            const nameRight = x + settleNameOffset + nameHalf;
            const scoreLeft = x + settleScoreOffset - scoreHalf;
            const scoreRight = x + settleScoreOffset + scoreHalf;
            try expect(nameLeft >= folioLeft + 16);
            try expect(nameLeft > prevRight);
            try expect(nameRight < scoreLeft);
            try expect(scoreRight <= folioRight - 16);
            prevRight = scoreRight;
        }
    }
    const lessShadowRight = ui.less.x + (ui.less.w - 10 + 4) * 0.5;
    const moreShadowLeft = ui.more.x - (ui.more.w - 10 + 4) * 0.5;
    const diamondHalf: f32 = 3 * 6;
    try expect(powerBarMark(0.04) - diamondHalf > lessShadowRight);
    try expect(powerBarMark(1.0) + diamondHalf < moreShadowLeft);
}

fn results(g: *const r.Game, in: d.Input) void {
    folio(355, 560, 550);
    filigree(view.cx, 131, 298);
    if (g.phase == .settle) {
        text(view.cx, 168, 32, honey, g.words().results[g.round]);
        for (r.coinValues, 0..) |amount, i| {
            const y = 222 + fl(i) * 54;
            const win = g.awarded[i];
            const diameter: f32 = if (amount == 3) 46 else 36;
            cut(455, y + 2, diameter, diameter, 0x6b7291, 255);
            cut(455, y - 1, diameter, diameter, 0xe5e7e7, 255);
            cut(455, y - 1, diameter - 6, diameter - 6, 0xa3bfd4, 255);
            num(455, y - 1, 23, ink, amount);
            if (win < 0) text(683, y, 22, faded, if (g.bodies[r.coinIndex(i)].alive) g.words().ownerless else g.words().lost_coin) else {
                const id: usize = @intCast(win);
                icon(556, y, id, 3, r.colors[id]);
                fitted(668, y, 23, 167, paper, playerLabel(g, id));
                text(798, y, 22, honey, "+");
                num(829, y, 26, honey, amount);
            }
        }
        fill(416, 425, 448, 2, bronze, 255);
        for (0..g.players) |i| {
            const x = settleColumnX(g.players, i);
            text(x + settleNameOffset, 465, 21, r.colors[i], g.words().names[i]);
            num(x + settleScoreOffset, 465, 24, paper, g.scores[i]);
        }
        if (g.net.matchID != 0) text(view.cx, 541, 22, honey, g.words().automatic) else if (g.role != 1) text(view.cx, 541, 23, honey, g.words().wait_next) else button(in, ui.next, if (g.round == 2) g.words().totals else g.words().next);
    } else if (g.net.matchID != 0 and !g.net.receivedReceipt) {
        // Forfeited seats affect the winner. Wait for the receipt before
        // announcing either the result or a change to the player's rank.
        fitted(view.cx, 330, 27, 480, honey, if (g.net.receiptClosed) g.words().resultsUnavailable else g.words().resultsPending);
    } else {
        const win = g.winner();
        text(view.cx, 190, 37, honey, if (win < 0) g.words().tie else g.words().winners[@intCast(win)]);
        const best = g.highScore();
        for (0..g.players) |i| {
            const y = 339 + (2 * fl(i) + 1 - fl(g.players)) * 33;
            if (!g.forfeited(i) and g.scores[i] == best) cut(view.cx, y, 440, 58, 0x553329, 162);
            icon(478, y, i, 3, r.colors[i]);
            fitted(607, y, 23, 185, paper, playerLabel(g, i));
            num(754, y, 28, honey, g.scores[i]);
            fitted(815, y, 19, 95, faded, if (g.forfeited(i)) g.words().forfeit else g.words().points);
        }
        if (g.net.matchID != 0) {
            const rank = g.inn.profile.rank;
            const delta = @as(i64, rank.lp) - g.net.receipt[0];
            var buf: [128]u8 = undefined;
            var detail: [164]u8 = undefined;
            const title = rank.label(g.words(), &buf);
            const tied = g.net.receipt[3] == 0 and g.scores[0] == g.scores[1] and g.scores[1] == g.scores[2] and g.scores[2] == g.scores[3];
            fitted(view.cx, 484, 24, 446, honey, if (tied) g.words().unscored else if (rank.played <= @import("rank.zig").placements) title else rankChange(&detail, title, delta));
            if (g.net.receipt[5] != 0) fitted(view.cx, 526, 22, 440, paper, format(&detail, "{s}  +{d}", .{ g.words().prize, g.net.receipt[4] }) catch unreachable);
        } else if (g.role == 1) {
            button(in, ui.rematch, g.words().rematch);
        } else {
            text(view.cx, 520, 23, honey, g.words().wait_rematch);
        }
    }
    if (g.phase == .finish) {
        const hot = ui.leave.hot(in);
        plaque(ui.leave.x, ui.leave.y, ui.leave.w - 22, ui.leave.h - 15, if (hot) honey else bronze);
        fitted(ui.leave.x, ui.leave.y - 1, 21, ui.leave.w - 18, if (hot) honey else paper, g.words().leave);
    }
}

fn guide(g: *const r.Game, touch: bool) void {
    const t = g.words();
    folio(view.cy, 958, 620);
    text(view.cx, 111, 33, honey, t.guide);
    filigree(view.cx, 153, 330);
    const actions = if (touch) t.touch else t.mouse;
    for (actions, 0..) |msg, i| fitted(view.cx, 200 + fl(i) * 40, 21, 882, if (i == 0) honey else paper, msg);
    fill(330, 363, 620, 2, bronze, 227);
    for (t.rules, 0..) |msg, i| fitted(view.cx, 395 + fl(i) * 36, 21, 882, paper, msg);
    text(view.cx, 619, 20, honey, t.resumeText);
}

fn queue(g: *const r.Game) void {
    const w = g.words();
    plaque(view.cx, 55, 503, 55, brass);
    if (g.net.queue == .off) {
        fitted(view.cx, 54, 21, 455, paper, if (g.riichi()) w.door.offline else w.solo);
        return;
    }
    const ranked = g.inn.ranked;
    const accent: u32 = if (ranked) honey else jade;
    stamp(430, 54, if (ranked) crown else die, 2, accent);
    text(513, 54, 21, accent, if (ranked) w.ranked else w.casual);
    switch (g.net.queue) {
        .off => unreachable,
        .connecting => fitted(722, 54, 21, 255, paper, w.dialing),
        .unavailable => fitted(722, 54, 21, 277, paper, if (g.riichi()) w.door.offline else w.unavailable),
        .waiting => {
            fitted(680, 54, 21, 180, paper, w.queueing);
            num(798, 53, 23, honey, g.net.connected);
            text(826, 53, 21, faded, "/4");
        },
    }
}

fn practice(g: *const r.Game, in: d.Input) void {
    const w = g.words();
    if (g.controls.precision) fineAim(g, in) else {
        if (g.inn.mode == .online) {
            queue(g);
        } else {
            roomCode(g, w.warmup);
        }
        if (!g.drag) {
            if (g.net.canStartShort) button(in, ui.duo, if (g.net.connected == 3) w.trio else w.duo);
            if (g.phase != .setting) button(in, ui.reset, w.fresh);
        }
    }
    if (g.phase == .aim and (g.drag or g.controls.precision)) cancelTarget(g, in);
    controls(g, in);
}

fn roomCode(g: *const r.Game, heading: []const u8) void {
    plaque(view.cx, 54, 636, 57, brass);
    fitted(445, 53, 21, 218, honey, heading);
    for (g.net.digits, 0..) |ch, i| {
        if (codeDigit(ch)) |value| num(583 + fl(i) * 29 + fl(i / 3) * 12, 53, 28, paper, value);
    }
    num(891, 53, 23, honey, g.net.connected);
    text(916, 53, 21, faded, "/4");
}

pub fn draw(g: *const r.Game, in: d.Input) void {
    if (g.riichi() and g.phase == .wait) {
        d.ui();
        if (g.inn.mode == .lan) {
            roomCode(g, g.words().roomCode);
        } else queue(g);
        back(in, g.words().tavern);
        mute(g, in);
        const zh = g.locale() == .zh;
        plaque(view.cx, 622, 340, 54, brass);
        fitted(view.cx, 621, 22, 306, honey, catalog.gameTitle(g.tableKey(), zh));
        return;
    }
    if (g.awaitingBoard()) {
        d.ui();
        fill(view.left, view.top, view.fullWidth, view.fullHeight, ink, 255);
        if (!g.riichi() and g.help) return guide(g, in.touch != 0);
        plaque(view.cx, view.cy, 620, 70, brass);
        fitted(view.cx, view.cy, 25, 585, honey, if (g.net.rejoin != .none) g.words().resuming else if (g.net.paused) g.words().paused else g.words().wait_seats);
        if (g.riichi()) return mute(g, in);
        return controls(g, in);
    }
    if (g.riichi() and g.phase != .returning) return @import("riichi_ui.zig").draw(g, in);
    d.ui();
    if (g.help) return guide(g, in.touch != 0);
    if (g.lesson.step != .off) {
        if (g.lesson.onBoard() or g.lesson.step == .bar) {
            if (g.lesson.step != .choice) controls(g, in);
            if (g.phase == .aim) {
                if (g.controls.precision) fineAim(g, in);
                if (g.drag or g.controls.precision) cancelTarget(g, in);
            }
            return story.draw(g, in);
        }
        story.draw(g, in);
    }
    if (g.phase == .returning) return;
    if (g.training) return practice(g, in);
    switch (g.phase) {
        .opening, .setting, .returning => return,
        .welcome => {
            if (g.inn.mode == .floor and in.touch == 0) {
                if (g.inn.target(g.lesson.step)) |seat| {
                    var buf: [90]u8 = undefined;
                    plaque(view.cx, 624, 320, 62, brass);
                    fitted(view.cx, 623, 24, 290, honey, format(&buf, "E   {s}", .{if (g.lesson.step == .off) seat.prompt(g.words()) else g.words().sit}) catch unreachable);
                }
                return;
            }
            welcome(g, in);
        },
        .choose => {
            if (g.net.mode == .entering) {
                keypad(g, in);
            } else if (g.net.mode == .joining) {
                plaque(view.cx, view.cy, 324, 70, brass);
                text(view.cx, view.cy, 25, honey, g.words().connecting);
            } else return;
            back(in, g.words().back);
            return;
        },
        .walk => {},
        .wait => unreachable, // A waiting lobby displays its own practice board.
        .arrive => arrived(g),
        .aim => if (g.net.live) {
            scoreboard(g, in);
            if (g.player == g.localPlayer() and (g.drag or g.controls.precision)) cancelTarget(g, in);
        } else {
            cut(view.cx, 54, 224, 48, ink, 220);
            text(view.cx, 54, 22, honey, g.words().wait_seats);
        },
        .rolling => scoreboard(g, in),
        .settle => if (g.time < r.resultsAt) scoreboard(g, in) else results(g, in),
        .finish => results(g, in),
    }
    if (g.net.paused and g.phase != .finish) {
        plaque(view.cx, 140, 620, 60, brass);
        fitted(view.cx, 140, 23, 585, honey, if (g.net.rejoin != .none) g.words().resuming else g.words().paused);
    }
    controls(g, in);
}
