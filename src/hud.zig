const lan = @import("online.zig");
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const gesture = @import("controls.zig");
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
    const first: u32 = str[i.*];
    i.* += 1;
    if (first < 128) return first;
    if (first < 224) {
        i.* += 1;
        return ((first & 31) << 6) | (str[i.* - 1] & 63);
    }
    i.* += 2;
    return ((first & 15) << 12) | (@as(u32, str[i.* - 2] & 63) << 6) | (str[i.* - 1] & 63);
}
fn adv(code: u32) f32 {
    return if (code == 32) 0.41 else if (code < 128) 0.695 else 1.073;
}
pub fn text(x: f32, y: f32, size: f32, c: u32, str: []const u8) void {
    var i: usize = 0;
    var w: f32 = 0;
    while (i < str.len) w += size * adv(next(str, &i));
    var px = x - w * 0.5;
    i = 0;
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
fn typeShadow(x: f32, y: f32, size: f32, c: u32, str: []const u8) void {
    text(x + 2, y + 3, size, ink, str);
    text(x, y, size, c, str);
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
    const places = [_]usize{ n / 100, n / 10 % 10, n % 10 };
    const first: usize = if (n >= 100) 0 else if (n >= 10) 1 else 2;
    const start = @round(x - (fl(places.len - first) * 6 - 1) * unit * 0.5);
    const top = @round(y - 3.5 * unit);
    for (places[first..], 0..) |digit, i| {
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
pub fn icon(x: f32, y: f32, id: usize, size: f32, c: u32) void {
    for (m.emblems[id], 0..) |bits, row| for (0..11) |col| {
        if (bits & (@as(u16, 1) << @intCast(10 - col)) != 0) fill(x + size * (fl(col) - 5.5), y + size * (fl(row) - 5.5), size, size, c, 255);
    };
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
fn sign(x: f32, y: f32, word: []const u8, step: f32, gold: bool) void {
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
fn filigree(x: f32, y: f32, w: f32) void {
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
fn plaque(x: f32, y: f32, w: f32, h: f32, edge: u32) void {
    cut(x, y + 2, w + 4, h + 5, ink, 176);
    cut(x, y, w, h, edge, 234);
    cut(x, y, w - 4, h - 4, navy, 255);
    fill(x - w / 2 + 10, y - h / 2 + 3, w - 20, 2, 0x463039, 221);
}

fn folio(y: f32, w: f32, h: f32) void {
    fill(-160, -72, 1600, 864, ink, 118);
    plaque(640, y, w, h, brass);
    for (r.sides) |a| for (r.sides) |b| {
        const x0 = 640 + a * (w / 2 - 13);
        const y0 = y + b * (h / 2 - 13);
        line(x0, y0, x0 - a * 37, y0, 2, bronze, 245);
        line(x0, y0, x0, y0 - b * 25, 2, bronze, 245);
        diamond(x0, y0, 2, honey);
        diamond(x0, y0, 1, ink);
    };
}

fn button(in: d.Input, x: f32, y: f32, w: f32, title: []const u8) void {
    const hot = r.inside(in, x, y, w, 72);
    const cy = y + if (hot and in.down != 0) @as(f32, 3) else 0;
    cut(x, cy + 4, w + 6, 71, ink, 220);
    cut(x, cy + 4, w, 64, 0x8f401e, 255);
    cut(x, cy, w, 64, 0xffecaa, 255);
    cut(x, cy, w - 6, 58, 0x783e22, 255);
    cut(x, cy, w - 10, 54, if (hot) 0xffd374 else 0xe79d43, 255);
    fill(x - w / 2 + 9, cy - 22, w - 18, 22, 0xffdf83, if (hot) 222 else 190);
    fill(x - w / 2 + 13, cy + 19, w - 26, 4, 0xcc7731, 196);
    for (r.sides) |side| {
        const px = x + side * (w / 2 - 27);
        line(px, cy - 13, px, cy + 13, 2, 0x8f4623, 246);
        diamond(px, cy, 2.4, 0x803d21);
        diamond(px, cy, 1.1, 0xffefb2);
    }
    text(x, cy + 1, 27, 0xffdf86, title);
    text(x, cy - 1, 27, 0x392126, title);
}

fn welcome(g: *const r.Game, in: d.Input) void {
    const x: f32 = 196;
    sign(x, 56, "SHARDS", 6, true);
    sign(x, 123, "& SILVER", 4, false);
    filigree(x, 176, 228);
    const glint = @round(4 * @max(0, @sin(g.clock * 1.83)));
    fill(x - 130 - glint, 54, glint * 2 + 6, 2, 0xffffe0, 222);
    fill(x - 128, 51 - glint, 2, glint * 2 + 8, 0xffffe0, 222);
    button(in, x, 614, 282, "开 始 匹 配");
    const hot = r.inside(in, 442, 614, 170, 62);
    plaque(442, 614, 166, 53, if (hot) honey else bronze);
    text(442, 613, 23, if (hot) honey else paper, "好友同桌");
}

fn back(in: d.Input, caption: []const u8) void {
    const hot = r.inside(in, 76, 54, 100, 56);
    plaque(76, 54, 94, 45, if (hot) honey else bronze);
    for (r.sides) |signY| line(45, 54, 53, 54 + signY * 8, 3, honey, 255);
    text(84, 53, 20, paper, caption);
}

fn controls(g: *const r.Game, in: d.Input) void {
    if (g.phase != .welcome) back(in, "酒馆");
    if (g.phase == .aim or g.phase == .rolling) {
        const x: f32 = 1070;
        const hot = r.inside(in, x, 54, 60, 56);
        plaque(x, 54, 60, 45, if (hot or g.controls.top) honey else bronze);
        text(x, 53, 19, if (g.controls.top) honey else paper, if (g.controls.top) "桌边" else "俯视");
    }
    plaque(1146, 54, 46, 45, if (r.inside(in, 1146, 54, 60, 56)) honey else bronze);
    text(1146, 53, 26, honey, "?");
    plaque(1216, 54, 46, 45, if (r.inside(in, 1216, 54, 60, 56)) honey else bronze);
    fill(1203, 49, 6, 10, honey, 255);
    fill(1209, 46, 4, 16, honey, 255);
    fill(1213, 43, 3, 22, honey, 255);
    if (g.muted) {
        line(1220, 49, 1229, 59, 3, 0xf88863, 255);
        line(1229, 49, 1220, 59, 3, 0xf88863, 255);
    } else {
        fill(1220, 50, 3, 8, honey, 255);
        fill(1226, 46, 3, 16, honey, 255);
    }
}

fn cancelTarget(g: *const r.Game, in: d.Input) void {
    const p = gesture.cancelZone(g);
    const w = gesture.cancelWidth;
    const h = gesture.cancelHeight;
    const locked = g.controls.cancelled;
    const hot = g.controls.precision and r.inside(in, p.x, p.y, w, h);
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
    text(if (lift) p.x else p.x + 19, y, if (locked) 25 else 28, paper, if (locked) "松手取消" else "取消");
}

fn friends(in: d.Input) void {
    typeShadow(640, 70, 31, paper, "好友同桌");
    filigree(640, 103, 224);
    typeShadow(640, 539, 21, paper, "两台设备连接同一无线网络");
    for ([_]f32{ 461, 819 }, 0..) |x, i| {
        const hot = r.inside(in, x, 606, 312, 72);
        plaque(x, 606, 300, 62, if (hot) honey else bronze);
        text(x, 605, 24, if (hot) honey else paper, if (i == 0) "局域网开桌" else "加入好友");
        for (r.sides) |side| diamond(x + side * 106, 606, 1.25, brass);
    }
}

fn lobby(in: d.Input) void {
    if (lan.mode == .entering) {
        folio(360, 622, 566);
        text(640, 136, 29, honey, "输入好友的九位桌号");
        for (lan.digits, 0..) |ch, i| {
            const x = 456 + fl(i) * 46;
            fill(x - 17, 236, 34, 2, if (ch != ' ') honey else bronze, 255);
            if (ch != ' ') num(x, 208, 32, paper, ch - '0');
        }
        for (0..12) |i| {
            const x = 476 + fl(i % 3) * 164;
            const y = 320 + fl(i / 3) * 74;
            const hot = r.inside(in, x, y, 148, 66);
            const ready = lan.digits[8] != ' ';
            plaque(x, y, 145, 61, if (i == 11 and ready or hot) honey else bronze);
            switch (i) {
                9 => text(x, y, 22, if (lan.digits[0] != ' ') paper else bronze, "删除"),
                11 => text(x, y, 22, if (ready) honey else bronze, "加入"),
                else => num(x, y, 27, paper, if (i == 10) 0 else i + 1),
            }
        }
        text(640, 604, 19, faded, "两台设备请连接同一无线网络");
        return;
    }
    folio(360, 624, 366);
    filigree(640, 222, 312);
    switch (lan.mode) {
        .waiting => {
            text(640, 278, 33, honey, "等待好友入座");
            text(640, 341, 21, faded, "让好友在「加入好友」中输入桌号");
            for (lan.digits, 0..) |ch, i| num(451 + fl(i) * 43 + fl(i / 3) * 17, 405, 48, paper, ch - '0');
            text(640, 489, 20, faded, "房主执苍鹿，好友执赤隼");
        },
        .failed => {
            text(640, 278, 33, honey, "未能连接酒桌");
            text(640, 365, 22, paper, "请检查局域网、桌号和本地网络权限");
            text(640, 477, 23, honey, "轻点返回好友同桌");
        },
        .joining => {
            text(640, 278, 33, honey, "正在连接酒桌");
            text(640, 398, 22, paper, "你执赤隼，房主执苍鹿");
        },
        else => unreachable,
    }
}
fn playerLabel(g: *const r.Game, id: usize) []const u8 {
    return switch (id) {
        0 => if (g.role == 2) "苍鹿  房主" else "苍鹿  你",
        1 => if (g.role == 2) "赤隼  你" else if (g.role == 1) "赤隼  好友" else "赤隼",
        2 => "暮鸦",
        else => unreachable,
    };
}

fn scoreboard(g: *const r.Game) void {
    const xs = [_]f32{ 478, 640, 802 };
    plaque(194, 54, 109, 45, bronze);
    text(166, 53, 19, paper, "第");
    num(194, 53, 20, honey, g.round + 1);
    text(222, 53, 19, paper, "轮");
    if (g.controls.precision) {
        cut(640, 53, 478, 45, ink, 214);
        text(640, 53, 19, paper, "左右调向 · 上下调力 · 空格弹出 · 右键取消");
        return;
    }
    for (xs, 0..) |x, i| {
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
        text(x - 5, 40, 19, if (active) paper else 0xe0ccae, if (g.localPlayer() == i) "你" else r.names[i]);
        if (alive) {
            for (0..3) |j| diamond(x - 22 + fl(j) * 17, 61, 1.65, if (j + g.shots[i] < 3) c else 0x644851);
        } else text(x - 5, 61, 16, 0xef8159, "出局");
    }
}

fn matching(g: *const r.Game) void {
    cut(640, 644, 178, 49, ink, 201);
    if (g.time < 0.75) {
        text(617, 643, 22, paper, "匹配中");
        for (0..3) |i| diamond(667 + fl(i) * 14, 644, 1.5, if (g.time > 0.19 * fl(i)) honey else bronze);
    } else {
        text(640, 643, 22, honey, "匹配成功");
        for (r.sides) |side| diamond(640 + side * 65, 644, 1.3, brass);
    }
}

fn arrived(g: *const r.Game) void {
    // A single short nameplate accompanies each seated knight.
    const i: usize = if (g.time < 2.16) 1 - g.localPlayer() else 2;
    const age = if (i == 2) g.time - 2.16 else g.time;
    if (age < 0.17 or age > 2.06) return;
    // Keep the side-seat name clear of the guest's left wrist.
    const x = if (i == 2) @round(d.project(r.origin(g) + r.seats[i]).x) - 144 * fl(g.localPlayer()) else 640;
    const y = 646 + @round(23 * (1 - d.ease((age - 0.17) / 0.24)));
    cut(x, y, 144, 50, ink, 190);
    icon(x - 31, y, i, 3, r.colors[i]);
    text(x + 23, y, 22, paper, r.names[i]);
}

fn results(g: *const r.Game, in: d.Input) void {
    folio(355, 560, 550);
    filigree(640, 131, 298);
    if (g.phase == .settle) {
        text(640, 187, 34, honey, ([3][]const u8{ "第一轮结算", "第二轮结算", "第三轮结算" })[g.round]);
        for (0..3) |i| {
            const y = 258 + fl(i) * 62;
            const win = g.awarded[i];
            cut(455, y + 2, 40, 40, 0x6b7291, 255);
            cut(455, y - 1, 40, 39, 0xe5e7e7, 255);
            cut(455, y - 1, 34, 33, 0xa3bfd4, 255);
            num(455, y - 1, 25, ink, i + 1);
            if (win < 0) text(683, y, 22, faded, if (g.bodies[i + 3].alive) "银币无主" else "银币出界") else {
                const id: usize = @intCast(win);
                icon(556, y, id, 3, r.colors[id]);
                text(657, y, 23, paper, playerLabel(g, id));
                text(798, y, 22, honey, "+");
                num(829, y, 26, honey, i + 1);
            }
        }
        fill(416, 425, 448, 2, bronze, 255);
        for (0..3) |i| {
            const x = 482 + fl(i) * 158;
            text(x - 20, 465, 21, r.colors[i], r.names[i]);
            num(x + 42, 465, 24, paper, g.scores[i]);
        }
        if (g.role == 2) text(640, 541, 23, honey, "等待房主继续") else button(in, 640, 541, 310, if (g.round == 2) "查看总成绩" else "下一轮");
    } else {
        const win = g.winner();
        text(640, 190, 37, honey, if (win < 0) "并列夺魁" else ([3][]const u8{ "苍鹿获胜", "赤隼获胜", "暮鸦获胜" })[@intCast(win)]);
        const best = @max(g.scores[0], g.scores[1], g.scores[2]);
        for (0..3) |i| {
            const y = 273 + fl(i) * 66;
            if (g.scores[i] == best) cut(640, y, 440, 58, 0x553329, 162);
            icon(478, y, i, 3, r.colors[i]);
            text(607, y, 23, paper, playerLabel(g, i));
            num(754, y, 28, honey, g.scores[i]);
            text(813, y, 19, faded, "银币");
        }
        if (lan.mode == .ended) text(640, 520, 22, faded, "好友已离桌，轻点返回") else if (g.role == 2) text(640, 520, 23, honey, "等待房主重开") else {
            button(in, 640, 520, 320, "再来一局");
            text(640, 591, 21, if (r.inside(in, 640, 595, 260, 60)) honey else paper, "返回酒馆");
        }
    }
}

fn guide(g: *const r.Game, touch: bool) void {
    folio(360, 814, 620);
    text(640, 111, 33, honey, "弹射规则");
    filigree(640, 153, 330);
    const actions = [_][]const u8{
        if (touch) "按住家徽反向回拉，松手弹出。拉得越远，力度越大。" else "左键按住家徽反向回拉，松手弹出。偏心击打会旋转。",
        if (touch) "按下的位置就是击点。按在中心两侧会产生不同方向的旋转。" else "拖入「取消」或拖回起点松手。右键或 Esc 也能取消。",
        if (touch) "拖回起点松手可取消。滑进「取消」后，移开也不会弹出。" else "单击家徽精调。左右键调向，上下键或滚轮调力，空格或回车弹出。",
        if (touch) "拖动空处观察。点「俯视」看全桌，点「桌边」返回。" else "精调时点「取消」或空处退出。拖动空处观察，V 切换俯视。",
    };
    for (actions, 0..) |msg, i| text(640, 200 + fl(i) * 40, 21, if (i == 0) honey else paper, msg);
    fill(330, 363, 620, 2, bronze, 227);
    const rules = [_][]const u8{
        if (g.role == 0 and !g.friends) "你执苍鹿，对阵两名电脑骑士。三轮总分最高者胜。" else "房主执苍鹿，好友执赤隼，电脑执暮鸦。三轮总分最高者胜。",
        "轮换先手，每人每轮最多三弹。用完仍在场，出界才退场。",
        "从上次落点继续，可借碎剑反弹。银币掉下桌无人得。",
        "数字是面值，彩边预示归属。轮末银币归最近的家徽，等距无主。",
        "停稳后只剩一枚家徽，立即结算，桌上银币全归它。",
    };
    for (rules, 0..) |msg, i| text(640, 402 + fl(i) * 39, 21, paper, msg);
    text(640, 619, 20, honey, "轻点任意位置继续");
}

pub fn draw(g: *const r.Game, in: d.Input) void {
    d.ui();
    if (g.help) return guide(g, in.touch != 0);
    switch (g.phase) {
        .welcome => welcome(g, in),
        .buy => return,
        .choose => switch (lan.mode) {
            .solo => if (g.friends) friends(in) else return,
            .waiting, .entering, .joining, .failed => {
                lobby(in);
                back(in, "返回");
                return;
            },
            .host, .guest => return,
            .ended => unreachable,
        },
        .walk => {},
        .wait => matching(g),
        .arrive => arrived(g),
        .aim => {
            scoreboard(g);
            if (g.player == g.localPlayer() and (g.drag or g.controls.precision)) cancelTarget(g, in);
        },
        .rolling => scoreboard(g),
        .settle => if (g.time < 1.5) scoreboard(g) else results(g, in),
        .finish => results(g, in),
    }
    controls(g, in);
}
