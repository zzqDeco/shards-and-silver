const lan = @import("online.zig");
const d = @import("draw.zig");
const r = @import("rules.zig");
const m = @import("models.zig");
const fl = d.fl;
const fill = d.fill;
const line = d.line;
const ink = 0x140f1b;
const navy = 0x211924;
const bronze = 0xa46839;
const brass = 0xd9974e;
const honey = 0xffd57c;
const paper = 0xffedca;
const faded = 0xd0aa83;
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
fn text(x: f32, y: f32, size: f32, c: u32, str: []const u8) void {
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
fn num(x: f32, y: f32, size: f32, c: u32, n: usize) void {
    if (n == 100) {
        text(x, y, size, c, "100");
        return;
    }
    const buf = [_]u8{ @intCast(48 + n / 10), @intCast(48 + n % 10) };
    text(x, y, size, c, if (n > 9) &buf else buf[1..]);
}
fn diamond(x: f32, y: f32, n: f32, c: u32) void {
    for (0..5) |i| {
        const w = fl(@min(i + 1, 5 - i));
        fill(x - w * n, y + (fl(i) - 2.5) * n, n * w * 2, n, c, 255);
    }
}
fn cut(x: f32, y: f32, w: f32, h: f32, c: u32, a: u32) void {
    fill(x - w / 2 + 8, y - h / 2, w - 16, 4, c, a);
    fill(x - w / 2 + 4, y - h / 2 + 4, w - 8, 4, c, a);
    fill(x - w / 2, y - h / 2 + 8, w, h - 16, c, a);
    fill(x - w / 2 + 4, y + h / 2 - 8, w - 8, 4, c, a);
    fill(x - w / 2 + 8, y + h / 2 - 4, w - 16, 4, c, a);
}
fn panel(x: f32, y: f32, w: f32, h: f32, c: u32) void {
    cut(x, y + 5, w + 6, h + 6, 0x0a0710, 176);
    cut(x, y, w, h, c, 255);
    cut(x, y, w - 4, h - 4, ink, 255);
    cut(x, y, w - 10, h - 10, navy, 255);
    fill(x - w / 2 + 12, y - h / 2 + 5, w - 24, 2, 0x533329, 255);
    for (r.sides) |side| for (r.sides) |end| diamond(x + side * (w / 2 - 8), y + end * (h / 2 - 8), 1.05, c);
}
fn ornament(x: f32, y: f32, w: f32, c: u32) void {
    diamond(x, y, 3, c);
    diamond(x, y, 1.5, ink);
    for (r.sides) |side| {
        const x0 = x + side * 24;
        diamond(x0, y, 1.6, c);
        line(x0 + side * 9, y, x + side * w / 2, y, 1.5, c, 230);
        diamond(x + side * w / 2, y, 1, c);
    }
}
fn button(input: d.Input, x: f32, y: f32, w: f32, title: []const u8) void {
    const hot = r.inside(input, x, y, w, 70);
    const cy = if (hot and input.down != 0) y + 3 else y;
    cut(x, cy + 6, w + 8, 76, ink, 252);
    cut(x, cy + 4, w, 70, 0x8e4723, 255);
    cut(x, cy, w, 70, 0xffe5a1, 255);
    cut(x, cy, w - 6, 64, 0x874120, 255);
    cut(x, cy, w - 10, 60, if (hot) 0xffdc89 else 0xefaf55, 255);
    fill(x - w / 2 + 9, cy - 25, w - 18, 24, 0xffdf8b, if (hot) 223 else 137);
    fill(x - w / 2 + 10, cy + 24, w - 20, 3, 0xd28038, 255);
    for (r.sides) |side| {
        diamond(x + side * (w / 2 - 29), cy, 2.45, 0x77351d);
        diamond(x + side * (w / 2 - 29), cy, 1.1, 0xffdf87);
    }
    text(x, cy - 1, 29, 0x381c1c, title);
}
fn icon(x: f32, y: f32, id: usize, size: f32, c: u32) void {
    for (m.emblems[id], 0..) |bits, row| for (0..11) |col| {
        if (bits & (@as(u16, 1) << @intCast(10 - col)) != 0) fill(x + size * (fl(col) - 5.5), y + size * (fl(row) - 5.5), size, size, c, 255);
    };
}
fn controls(g: *const r.Game, input: d.Input) void {
    if (g.phase != .welcome) {
        panel(76, 54, 98, 49, bronze);
        text(76, 53, 21, paper, "酒馆");
    }
    panel(1146, 54, 53, 50, if (r.inside(input, 1146, 54, 58, 58)) honey else bronze);
    text(1146, 53, 28, honey, "?");
    panel(1216, 54, 53, 50, if (r.inside(input, 1216, 54, 58, 58)) honey else bronze);
    fill(1202, 49, 7, 11, honey, 255);
    fill(1209, 46, 4, 17, honey, 255);
    fill(1213, 42, 4, 25, honey, 255);
    if (g.muted) {
        line(1221, 48, 1230, 60, 3, 0xf47953, 255);
        line(1230, 48, 1221, 60, 3, 0xf47953, 255);
    } else {
        fill(1221, 50, 3, 9, honey, 255);
        fill(1227, 47, 3, 15, honey, 255);
    }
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
        else => .{ 0, 0, 0, 0, 0, 0, 0, 0, 0 },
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
            if (pass == 0) fill(px - 3, py - 3, step + 7, step + 13, 0x180f1e, 255) else if (pass == 1) fill(px, py + 5, step, step, if (gold) 0x9c4926 else 0x485067, 255) else {
                const c = if (gold) ([_]u32{ 0xfff7cc, 0xffe9a1, 0xffe198, 0xffda74, 0xf3ae44, 0xffcc63, 0xffc769, 0xffb94a, 0xe89339 })[row] else ([_]u32{ 0xfffbe6, 0xfff5dc, 0xffe5b0, 0xe8dcc7, 0xadbcc7, 0xd0ddde, 0xe6e9dc, 0xbac5ca, 0x99aebc })[row];
                fill(px, py, step, step, c, 255);
                if (row == 0 or rows[row - 1] & mask == 0) fill(px, py, step, 2, 0xfffae6, 255);
            }
        };
    };
}
fn welcome(g: *const r.Game, in: d.Input) void {
    const x: f32 = 346;
    const bob = @round(2 * @sin(g.clock * 1.27));
    ornament(x, 109 + bob, 306, brass);
    sign(x, 145 + bob, "SHARDS", 10, true);
    sign(x, 258 + bob, "& SILVER", 8, false);
    typeShadow(x, 390, 27, paper, "碎 剑 与 银 币");
    for (r.sides) |side| {
        diamond(x + side * 124, 391, 2, brass);
        line(x + side * 137, 391, x + side * 205, 391, 2, brass, 201);
    }
    button(in, x, 488, 340, "开 始 匹 配");
    typeShadow(x, 566, 21, 0xefd0a2, "本地对局  ·  两名电脑骑士");
    const sparkle = 1.65 + @sin(4 * g.clock);
    fill(133, 137 + bob, 4, 10 * sparkle, 0xfff8d6, 215);
    fill(135 - 6 * sparkle, 147 + bob, sparkle * 12, 3, 0xfff8d6, 215);
}
fn choose(in: d.Input) void {
    fill(-160, -72, 1600, 864, ink, 134);
    typeShadow(640, 140, 43, paper, "挑一张酒桌");
    typeShadow(640, 201, 22, honey, if (lan.mode == .host) "好友已入座   /   选择一张长桌开局" else "三轮争银   /   你和两名电脑骑士");
    for (0..2) |i| {
        const x = 398 + 484 * fl(i);
        const hot = r.inside(in, x, 391, 418, 254);
        const edge = if (hot) @as(u32, honey) else bronze;
        panel(x, 391, 418, 254, edge);
        const color = if (i == 0) @as(u32, 0x8f5132) else 0xae5a30;
        cut(x, 361, 230, 103, 0x100d1b, 255);
        cut(x, 355, 226, 98, color, 255);
        for (1..6) |j| fill(x - 111, 306 + fl(j) * 16, 222, 2, 0x402027, 151);
        for (r.sides) |k| for (r.sides) |q| diamond(x + k * 99, 355 + q * 34, 2, brass);
        icon(x, 355, 1 - i, 5, paper);
        text(x, 447, 29, honey, if (i == 0) "赤隼长桌" else "苍鹿长桌");
        text(x, 487, 18, faded, if (i == 0) "深色橡木   /   西厅" else "暖色橡木   /   炉边");
    }
    if (lan.mode == .solo) {
        panel(461, 606, 308, 63, bronze);
        panel(819, 606, 308, 63, bronze);
        text(461, 605, 23, paper, "局域网开桌");
        text(819, 605, 23, paper, "加入好友");
    } else typeShadow(640, 608, 23, honey, "两位真人  ·  一名电脑骑士");
}
fn lobby() void {
    panel(640, 360, 688, 582, brass);
    if (lan.mode == .entering) {
        text(640, 141, 32, honey, "输入好友的九位桌号");
        for (lan.digits, 0..) |ch, i| {
            const x = 456 + fl(i) * 46;
            fill(x - 17, 245, 34, 2, bronze, 255);
            text(x, 212, 33, paper, &.{ch});
        }
        for (0..12) |i| {
            const x = 476 + fl(i % 3) * 164;
            const y = 320 + fl(i / 3) * 74;
            panel(x, y, 148, 61, if (i == 11) honey else bronze);
            if (i == 9 or i == 11) text(x, y, 22, honey, if (i == 9) "删去" else "加入") else num(x, y, 27, paper, if (i == 10) 0 else i + 1);
        }
        text(640, 604, 19, faded, "两台设备请连接同一无线网络");
        return;
    }
    ornament(640, 173, 341, bronze);
    text(640, 245, 33, honey, switch (lan.mode) {
        .waiting => "等待好友入座",
        .joining => "正在连接酒桌",
        .guest => "已连接，等待房主选桌",
        else => "未能连接酒桌",
    });
    if (lan.mode == .waiting) {
        text(640, 335, 24, faded, "让好友在加入界面输入桌号");
        text(640, 411, 45, paper, &lan.digits);
        text(640, 514, 21, faded, "同一无线网络  /  房主执苍鹿，好友执赤隼");
    } else if (lan.mode == .failed) {
        text(640, 359, 22, paper, "请确认同一网段、桌号和本地网络权限");
        text(640, 495, 23, honey, "点击返回选桌");
    } else text(640, 398, 24, paper, "你执赤隼  /  房主执苍鹿  /  暮鸦由电脑出手");
}
fn label(g: *const r.Game, id: usize) []const u8 {
    return switch (id) {
        0 => if (g.role == 2) "苍鹿  房主" else "苍鹿  /  你",
        1 => if (g.role == 2) "赤隼  /  你" else if (g.role == 1) "赤隼  好友" else "赤隼  电脑",
        else => "暮鸦  电脑",
    };
}
fn scoreBar(g: *const r.Game) void {
    panel(241, 54, 189, 54, bronze);
    text(241, 53, 22, honey, ([3][]const u8{ "第 1 / 3 轮", "第 2 / 3 轮", "第 3 / 3 轮" })[g.round]);
    for (0..3) |id| {
        const x = 469 + fl(id) * 245;
        const c = r.colors[id];
        const active = g.player == id and g.bodies[id].alive;
        panel(x, 54, 231, 68, if (active) c else 0x78503b);
        icon(x - 86, 53, id, 3, if (g.bodies[id].alive) c else 0x837575);
        text(x - 9, 43, 20, if (active) paper else faded, label(g, id));
        num(x + 81, 53, 33, honey, g.scores[id]);
        if (g.bodies[id].alive) {
            for (0..3) |j| diamond(x - 45 + fl(j) * 26, 69, 2, if (j + g.shots[id] < 3) c else 0x5e4847);
        } else text(x - 17, 68, 16, 0xef7653, "已出界");
    }
}
fn markers(g: *const r.Game) void {
    const base = d.v(r.shift[g.table], 0, 0);
    var occupied: [3]d.Point = undefined;
    for (0..3) |i| {
        occupied[i] = .{ .x = -100, .y = -100 };
        const b = g.bodies[i + 3];
        if (!b.alive) continue;
        const at = d.project(base + b.pos() + d.v(0, 0.085, 0));
        var p = at;
        for (occupied[0..i]) |other| if (@abs(p.x - other.x) < 36 and @abs(p.y - other.y) < 36) {
            p.y = other.y - 37;
        };
        occupied[i] = p;
        if (at.y != p.y) line(p.x, p.y, at.x, at.y, 2, paper, 255);
        cut(p.x, p.y + 2, 34, 34, 0x2c2738, 231);
        cut(p.x, p.y, 31, 31, 0xffeaba, 255);
        cut(p.x, p.y, 28, 28, 0xbaced9, 255);
        num(p.x, p.y - 1, 26, 0x1e1c2a, i + 1);
    }
    if (g.phase != .aim) return;
    const b = g.bodies[g.player];
    const center = base + b.pos() + d.v(0, 0.153, 0);
    const pos = d.project(center);
    if (g.power > 0.025) {
        const end = d.project(center + g.aim * d.s(0.86 + 3.81 * g.power));
        const dx = end.x - pos.x;
        const dy = end.y - pos.y;
        const len = @max(1, @sqrt(dx * dx + dy * dy));
        const x = dx / len;
        const y = dy / len;
        for (r.sides) |side| {
            const ex = end.x - 21 * x + side * 12 * y;
            const ey = end.y - 21 * y - side * 12 * x;
            line(end.x, end.y, ex, ey, 8, ink, 211);
            line(end.x, end.y, ex, ey, 5, honey, 255);
        }
        for (0..20) |i| {
            const k = fl(i) * 14 + 43;
            if (k > len - 8) break;
            fill(pos.x + x * k - 2, pos.y + y * k - 2, 5, 5, paper, 222);
        }
    } else if (g.player == @as(usize, @intFromBool(g.role == 2))) {
        const y = pos.y - 58 + 3 * @sin(g.clock * 4);
        for (r.sides) |side| line(pos.x, y, pos.x + side * 10, y - 11, 5, 0x69ffe2, 255);
    }
}
fn battle(g: *const r.Game) void {
    markers(g);
    scoreBar(g);
    if (g.phase == .aim and g.drag) {
        panel(640, 651, 549, 68, brass);
        text(480, 650, 20, paper, "力度");
        for (0..18) |i| {
            const color: u32 = if (i < 11) @as(u32, 0x4ceac3) else if (i < 15) honey else 0xff7951;
            fill(528 + fl(i) * 15, 642, 12, 19, if (fl(i) < g.power * 18) color else 0x564248, 255);
        }
        num(837, 650, 22, honey, @intFromFloat(@round(g.power * 100)));
        if (g.power > 0.04) typeShadow(640, 596, 19, paper, "松手弹射    /    拖回起点取消");
    } else {
        const note = if (g.drop > 0) (if (g.lost < 3) "家徽出界，本轮退场" else "银币落地，本轮作废") else if (g.phase == .rolling) "等待桌面停稳" else if (g.player == @as(usize, @intFromBool(g.role == 2))) "按住向后拖动，松手弹射" else if (g.role != 0 and g.player < 2) "等待好友弹射" else "电脑骑士正在瞄准";
        panel(640, 653, 442, 60, bronze);
        diamond(454, 652, 2.7, r.colors[g.player]);
        diamond(826, 652, 2.7, r.colors[g.player]);
        text(640, 652, 23, paper, note);
    }
}
fn results(g: *const r.Game, in: d.Input) void {
    fill(-160, -72, 1600, 864, ink, 141);
    panel(640, 355, 637, 554, brass);
    ornament(640, 132, 324, brass);
    if (g.phase == .settle) {
        text(640, 192, 38, honey, ([3][]const u8{ "第一轮结算", "第二轮结算", "第三轮结算" })[g.round]);
        for (0..3) |i| {
            const y = 266 + fl(i) * 63;
            const win = g.awarded[i];
            cut(454, y, 42, 42, 0xbed5df, 255);
            num(454, y, 28, ink, i + 1);
            if (win < 0) text(686, y, 23, faded, if (g.bodies[i + 3].alive) "无唯一最近家徽" else "落桌，无人领取") else {
                const id: usize = @intCast(win);
                icon(568, y, id, 3, r.colors[id]);
                text(665, y, 24, paper, r.names[id]);
                text(791, y, 23, honey, "+");
                num(832, y, 25, honey, i + 1);
            }
        }
        line(411, 435, 869, 435, 2, bronze, 255);
        for (0..3) |i| {
            const x = 487 + fl(i) * 153;
            text(x - 19, 468, 20, r.colors[i], r.names[i]);
            num(x + 34, 468, 24, paper, g.scores[i]);
        }
        if (g.role == 2) text(640, 542, 23, honey, "等待房主继续") else button(in, 640, 541, 310, if (g.round == 2) "查看总成绩" else "下一轮");
    } else {
        const w = g.winner();
        text(640, 191, 38, honey, if (w < 0) "并列夺魁" else ([3][]const u8{ "苍鹿获胜", "赤隼获胜", "暮鸦获胜" })[@intCast(w)]);
        for (0..3) |i| {
            const y = 277 + fl(i) * 65;
            icon(469, y, i, 4, r.colors[i]);
            text(608, y, 24, paper, label(g, i));
            num(778, y, 28, honey, g.scores[i]);
            text(835, y, 19, faded, "银币");
        }
        if (lan.mode == .ended) text(640, 522, 22, faded, "好友已离桌，轻点返回") else if (g.role == 2) text(640, 522, 23, honey, "等待房主重开") else button(in, 640, 520, 320, "再来一局");
        if (g.role != 2 and lan.mode != .ended) text(640, 595, 21, paper, "返回酒馆");
    }
}
pub fn draw(g: *const r.Game, in: d.Input) void {
    d.ui();
    switch (g.phase) {
        .welcome => welcome(g, in),
        .choose => if (lan.mode == .solo or lan.mode == .host) choose(in) else lobby(),
        .walk, .arrive => {
            panel(640, 644, 460, 58, bronze);
            const msg = if (g.phase == .walk) (if (g.role == 0) "正在入座  ·  本地匹配" else "正在入座  ·  好友同桌") else if (g.time < 1.35) (if (g.role == 0) "赤隼骑士加入  ·  电脑" else "赤隼骑士加入  ·  真人") else if (g.time < 4.17) "暮鸦骑士加入  ·  电脑" else "三位骑士已入座";
            text(640, 644, 23, paper, msg);
        },
        .aim, .rolling => battle(g),
        .settle, .finish => results(g, in),
    }
    if (g.phase == .choose and lan.mode != .solo and lan.mode != .host) {
        panel(76, 54, 98, 49, bronze);
        text(76, 53, 21, paper, "返回");
    } else controls(g, in);
    if (g.help) {
        fill(-160, -72, 1600, 864, ink, 167);
        panel(640, 360, 823, 573, brass);
        text(640, 146, 37, honey, "酒馆牌局");
        ornament(640, 194, 438, brass);
        const lines = [_][]const u8{
            if (g.role == 0) "你执苍鹿家徽，与两名电脑骑士轮流出手。" else "房主执苍鹿，好友执赤隼，电脑执暮鸦。",
            "按住任意空处向后拖，松手反向弹射。拖回起点取消。",
            "共三轮，轮换先手。每人每轮三弹，从上次落点继续。",
            "断剑固定可反弹。酒杯、木堆和银币都能撞动。",
            "家徽出界退出该轮，落桌的银币无人领取。",
            "每枚银币归平面距离最近的家徽，等距时无人得分。",
            "银币面值为 1、2、3。三轮总分最高者胜。",
        };
        for (lines, 0..) |s, i| text(640, 246 + fl(i) * 45, 22, if (i == 1) honey else paper, s);
        text(640, 588, 21, faded, "轻点任意位置继续");
    }
}
