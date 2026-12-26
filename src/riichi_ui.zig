// The referee sends every legal action. Rendering and picking share one menu
// and one row, including the selected tile and the gap before a fresh draw.
const std = @import("std");
const fmt = std.fmt.bufPrint;
const r = @import("rules.zig");
const game = @import("riichi.zig");
const d = @import("draw.zig");
const faces = @import("riichi_tiles.zig");
const ui = @import("ui.zig");
const hud = @import("hud.zig");
const fl = d.fl;
const fill = d.fill;
const text = hud.text;
const fitted = hud.fitted;
const cut = hud.cut;
const ink = 0x181625;
const paper = 0xffefd0;
const gold = 0xffcd72;
const brass = 0xb57b40;
const jade = 0x55debe;
const red = 0xff886e;
const label = []const u8;

fn say(g: *const r.Game, en: label, zh: label) label {
    return if (g.locale() == .zh) zh else en;
}

const ranks = [_]label{ "一", "二", "三", "四", "五", "六", "七", "八", "九" };
const honors = [_]label{ "東", "南", "西", "北", "白", "發", "中" };
const letters = [_]label{ "E", "S", "W", "N", "Wh", "G", "R" };
const cinnabar = 0xb22924;
const pine = 0x126442;
const cobalt = 0x1d4373;

fn dot(x: f32, y: f32, radius: f32, color: u32) void {
    fill(x - radius, y - radius * 0.62, radius * 2, radius * 1.24, color, 255);
    fill(x - radius * 0.62, y - radius, radius * 1.24, radius * 2, color, 255);
}

fn pips(x: f32, y: f32, k: f32, value: u8, bamboo: bool) void {
    if (value == 1) {
        if (bamboo) {
            hud.icon(x, y, 1, 4 * k, pine);
            hud.diamond(x, y - 3 * k, 2 * k, cinnabar);
        } else {
            dot(x, y, 22 * k, cobalt);
            dot(x, y, 18 * k, paper);
            dot(x, y, 16 * k, pine);
            dot(x, y, 10 * k, paper);
            dot(x, y, 8 * k, cinnabar);
            hud.diamond(x, y, k, paper);
        }
        return;
    }
    const rows = faces.rows(value);
    const radius = (if (rows == 3) @as(f32, 7.9) else 6.0) * k;
    for (0..rows * 3) |i| {
        if ((faces.mask[value] >> @intCast(i)) & 1 == 0) continue;
        const px = x + (fl(i % 3) - 1) * 19 * k;
        const py = y + (fl(i / 3) * 2 + 1 - fl(rows)) * (29 * k / fl(rows));
        const color = faces.pipColor(value, i, bamboo);
        if (bamboo) {
            fill(px - 0.54 * radius, py - radius, radius * 1.08, 2 * radius, color, 255);
            fill(px - 0.25 * radius, py - radius * 0.75, 1.6 * k, radius * 1.5, 0x8aaa68, 255);
            fill(px - 0.75 * radius, py - k, 1.5 * radius, 2 * k, color, 255);
        } else {
            dot(px, py, radius, color);
            dot(px, py, radius * 0.55, paper);
            dot(px, py, radius * 0.28, color);
        }
    }
}

fn tile(g: *const r.Game, x: f32, y: f32, w: f32, id: u8) void {
    const k = w / 76;
    const h = k * 104;
    cut(x, y + 6 * k, w, h, 0x19443c, 255);
    cut(x, y + 3 * k, w, h, 0xc59559, 255);
    cut(x, y, w, h, 0xfff9e8, 255);
    cut(x, y + k, w - 5 * k, h - 5 * k, 0xffedc8, 255);
    const val = id % 9 + 1;
    if (w < 60) {
        // Compact faces on the dora rack and the chi options.
        if (id >= 27) {
            fitted(x, y, w * 0.77, w - 6, if (id == 33) cinnabar else if (id == 32) pine else ink, if (g.locale() == .zh) honors[id - 27] else letters[id - 27]);
        } else {
            hud.num(x, y - w * 0.3, 16, ink, val);
            text(x, y + w * 0.29, w * 0.56, if (id < 9) cinnabar else if (id < 18) cobalt else pine, if (id < 9) say(g, "m", "萬") else if (id < 18) say(g, "p", "筒") else say(g, "s", "索"));
        }
        return;
    }
    if (id >= 27) {
        const color: u32 = if (id == 33) cinnabar else if (id == 32) pine else if (id == 31) cobalt else ink;
        text(x - 20 * k, y - 35 * k, 16 * k, color, letters[id - 27]);
        if (id == 31) {
            cut(x, y + 7 * k, 45 * k, 57 * k, cobalt, 255);
            cut(x, y + 7 * k, 38 * k, 50 * k, paper, 255);
        } else text(x, y + 6 * k, 48 * k, color, honors[id - 27]);
        return;
    }
    hud.num(x - 23 * k, y - 36 * k, 16 * k, ink, val);
    text(x + 21 * k, y - 36 * k, 18 * k, if (id < 9) cinnabar else if (id < 18) cobalt else pine, if (id < 9) "m" else if (id < 18) "p" else "s");
    if (id < 9) {
        text(x, y - 11 * k, 31 * k, ink, ranks[val - 1]);
        text(x, y + 23 * k, 34 * k, cinnabar, "萬");
    } else pips(x, y + 9 * k, k, val, id >= 18);
}

fn available(m: *const game.State, kind: u8, id: u8) ?game.Action {
    for (m.choices) |a| if (a.kind == kind and a.tile == id) return a;
    return null;
}

fn discard(m: *const game.State, i: usize) ?game.Action {
    // Once riichi is locked only the new draw may leave, even if the hand
    // contains an earlier copy of the same tile.
    if (m.ready[m.actor] and i + 1 != m.counts[m.actor]) return null;
    return available(m, if (m.declaring) 'r' else 'd', m.tiles[i]);
}

pub fn pick(g: *const r.Game, in: d.Input) ?usize {
    const m = &g.mahjong;
    const id = g.localPlayer();
    const point = if (in.pressed != 0) d.Point{ .x = in.pressX, .y = in.pressY } else d.Point{ .x = in.x, .y = in.y };
    const ray = d.ray(point);
    var picked: ?usize = null;
    var closest = std.math.inf(f32);
    for (0..m.counts[id]) |i| {
        if (faces.arriving(m, id, i)) continue;
        if (faces.hit(faces.handPose(m, id, i, true), ray)) |distance| {
            if (distance < closest) {
                closest = distance;
                picked = i;
            }
        }
    }
    if (picked != null) return picked;
    // A second press may land at the tile's old footprint. Finger taps
    // also get a narrow margin above the cap or along the wood.
    if (m.selected) |i| {
        if (faces.hit(faces.handPose(m, id, i, false), ray) != null) return i;
    }
    if (in.touch != 0) {
        for (0..m.counts[id]) |i| {
            if (faces.arriving(m, id, i)) continue;
            const f = faces.face(m, id, i);
            const y = if (f.top + 2 <= f.bottom - 2) std.math.clamp(point.y, f.top + 2, f.bottom - 2) else (f.top + f.bottom) * 0.5;
            if (@abs(point.y - y) <= 13 and faces.hit(f.pose, d.ray(.{ .x = point.x, .y = y })) != null) return i;
        }
    }
    return null;
}

// D and R are local controls only. All returned actions are exact choices.
pub const Menu = struct {
    rows: [48]game.Action = undefined,
    count: usize = 0,

    pub fn make(m: *const game.State) Menu {
        var menu = Menu{};
        if (m.acted or m.recap > 0) return menu;
        const kinds: label = switch (m.phase) {
            'r' => "wkpcx",
            'd' => if (m.declaring) "rd" else "takrd",
            else => return menu,
        };
        for (kinds) |kind| {
            for (m.choices) |a| {
                if (a.kind != kind) continue;
                const local = kind == 'd' or kind == 'r';
                if (menu.count == menu.rows.len) return menu;
                menu.rows[menu.count] = if (local) .{ .kind = std.ascii.toUpper(kind), .tile = 255 } else a;
                menu.count += 1;
                if (local) break;
            }
        }
        return menu;
    }

    pub fn area(menu: *const Menu, i: usize) ui.Rect {
        const step = @min(84, 412 / fl(@max(1, menu.count)));
        return ui.area(1160, 547 - (fl(menu.count - i) - 0.5) * step, 202, @max(1, step - 10)).padded(8, 4);
    }
};

pub fn input(g: *r.Game, in: d.Input) ?game.Action {
    const m = &g.mahjong;
    if (g.net.paused or g.phase == .finish or m.recap > 0 or m.acted) return null;
    if (in.cancel != 0 or in.keys & 1 != 0) {
        m.selected = null;
        m.declaring = false;
        return null;
    }
    if (in.pressed == 0) return null;
    const menu = Menu.make(m);
    for (menu.rows[0..menu.count], 0..) |a, i| {
        if (!menu.area(i).hot(in)) continue;
        switch (a.kind) {
            'R' => {
                m.declaring = !m.declaring;
                m.selected = null;
                return null;
            },
            'D' => return discard(m, m.selected orelse return null),
            else => return a,
        }
    }
    if (m.phase != 'd' or m.actor != g.localPlayer()) return null;
    if (pick(g, in)) |i| {
        const a = discard(m, i) orelse return null;
        if (m.selected == i) return a;
        m.selected = i;
        return null;
    }
    m.selected = null;
    return null;
}

fn command(g: *const r.Game, a: game.Action) label {
    return switch (a.kind) {
        'D' => if (g.mahjong.declaring) say(g, "Declare riichi", "立直出牌") else say(g, "Discard", "出牌"),
        'R' => if (g.mahjong.declaring) g.words().cancel else say(g, "Riichi", "立直"),
        'w' => say(g, "Ron", "荣和"),
        't' => say(g, "Tsumo", "自摸"),
        'c' => say(g, "Chi", "吃"),
        'p' => say(g, "Pon", "碰"),
        'a' => say(g, "Closed kan", "暗杠"),
        'k' => if (g.mahjong.phase == 'd') say(g, "Added kan", "加杠") else say(g, "Kan", "杠"),
        'x' => say(g, "Pass", "过"),
        else => unreachable,
    };
}

fn actions(g: *const r.Game, in: d.Input) void {
    const m = &g.mahjong;
    const menu = Menu.make(m);
    if (m.phase == 'r' and menu.count != 0) {
        // Keep the remaining time next to the choices, even with three chi lines.
        const top = menu.area(0);
        const y = top.y - top.h / 2 - 12;
        const accent: u32 = if (m.seconds < 4) red else jade;
        fill(top.x - top.w / 2, y, top.w, 6, ink, 242);
        fill(top.x - top.w / 2, y, top.w * d.clamp(m.seconds / m.call_seconds), 6, accent, 255);
        if (y > 88) {
            var buf: [32]u8 = undefined;
            cut(top.x, y - 19, top.w, 34, ink, 230);
            text(top.x, y - 19, 21, accent, fmt(&buf, "{s}   {d}", .{ say(g, "Call", "鸣牌"), @as(u32, @intFromFloat(@ceil(m.seconds))) }) catch unreachable);
        }
    }
    for (menu.rows[0..menu.count], 0..) |a, i| {
        const target = menu.area(i);
        const x = target.x;
        const y = target.y;
        const primary = a.kind == 'w' or a.kind == 't' or (a.kind == 'D' and m.selected != null);
        const disabled = a.kind == 'D' and m.selected == null;
        const hot = target.hot(in) and !disabled;
        const color: u32 = if (disabled) 0x968979 else if (primary) ink else if (hot) gold else paper;
        hud.plaque(x, y, target.w, target.h, if (primary or hot) gold else if (disabled) 0x584a45 else brass);
        if (primary) cut(x, y, target.w - 8, target.h - 8, if (hot) 0xffe7a1 else gold, 255);
        const count: usize = if (a.kind == 'c') 3 else if (a.tile < 34) 1 else 0;
        const size = fl(count);
        fitted(x - size * 19, y, 26, target.w - 25 - size * 39, color, if (disabled) say(g, "Pick a tile", "选一张牌") else command(g, a));
        for (0..count) |j| {
            const id = a.tile + @as(u8, @intCast(j));
            const mark = a.kind == 'c' and id == m.last;
            tile(g, x + target.w / 2 - 30 - (size - 1 - fl(j)) * 38, y - (if (mark) @as(f32, 5) else 1), 32, id);
        }
    }
}

// Only hints are screen-space. The tiles are in the world pass.
fn hand(g: *const r.Game, in: d.Input) void {
    const m = &g.mahjong;
    const id = g.localPlayer();
    const mine = m.phase == 'd' and m.actor == id and !m.acted;
    const hover = if (mine and in.touch == 0) pick(g, in) else null;
    for (m.tiles[0..m.counts[id]], 0..) |tile_id, i| {
        if (faces.arriving(m, id, i)) continue;
        const face = faces.face(m, id, i);
        const ok = mine and discard(m, i) != null;
        const x = face.centre.x;
        if (ok and (m.selected == i or hover == i)) {
            hud.diamond(x, face.top - 10, 2.2, if (m.selected == i) gold else jade);
        }
        if (mine and !ok) {
            fill(x - 18, face.bottom + 6, 36, 4, red, 230);
        } else if (g.locale() == .en and (hover == i or m.selected == i)) {
            var buf: [8]u8 = undefined;
            const code = if (tile_id >= 27) letters[tile_id - 27] else fmt(&buf, "{d}{c}", .{ tile_id % 9 + 1, "mps"[tile_id / 9] }) catch unreachable;
            cut(x, face.bottom + 18, 40, 24, ink, 224);
            text(x, face.bottom + 18, 17, paper, code);
        }
    }
}

fn header(g: *const r.Game, in: d.Input) void {
    const m = &g.mahjong;
    var buf: [60]u8 = undefined;
    if (!g.rankedActive()) hud.back(in, g.words().tavern);
    hud.mute(g, in);
    hud.plaque(205, 49, 122, 64, brass);
    fitted(205, 36, 23, 107, gold, fmt(&buf, "{s} {d}", .{ say(g, "East", "东"), m.hand + 1 }) catch unreachable);
    fitted(205, 63, 17, 108, paper, fmt(&buf, "{d} {s}", .{ m.honba, say(g, "honba", "本场") }) catch unreachable);
    for (m.scores, 0..) |score, i| {
        const x = 369 + fl(i) * 189;
        const active = m.actor == i and m.phase == 'd';
        const wind = (i + 4 - m.dealer) % 4;
        const edge = r.colors[i];
        cut(x, 49, 181, 64, ink, if (active) 252 else 214);
        fill(x - 79, 17, 158, if (active) 5 else 2, edge, 255);
        if (active) hud.diamond(x, 19, 2.3, edge);
        text(x - 64, 49, 25, if (wind == 0) gold else edge, if (g.locale() == .zh) honors[wind] else letters[wind]);
        fitted(x + 5, 36, 18, 95, edge, if (g.localPlayer() == i) g.words().you else g.words().names[i]);
        fitted(x + 5, 62, 25, 122, if (active) gold else paper, fmt(&buf, "{d}", .{score}) catch unreachable);
        if (m.ready[i]) {
            fill(x + 65, 31, 9, 36, paper, 255);
            dot(x + 69.5, 49, 3.5, cinnabar);
        }
    }
    hud.plaque(1105, 49, 130, 64, brass);
    fitted(1105, 36, 20, 110, paper, fmt(&buf, "{s} {d}", .{ say(g, "Wall", "余牌"), m.remaining }) catch unreachable);
    fill(1068, 59, 35, 8, paper, 255);
    dot(1085, 63, 3, cinnabar);
    text(1124, 63, 18, gold, fmt(&buf, "{d}", .{m.sticks}) catch unreachable);
}

fn sidebarTitle(g: *const r.Game) label {
    const m = &g.mahjong;
    if (m.acted or (m.phase == 'r' and m.choices[0].kind == 0)) return say(g, "Waiting", "等待中");
    if (m.phase == 'r') return say(g, "Call window", "鸣牌时间");
    if (m.actor == g.localPlayer()) return if (m.declaring) say(g, "Riichi", "立直选牌") else say(g, "Your turn", "轮到你了");
    return g.words().names[m.actor];
}

fn sidebar(g: *const r.Game) void {
    const m = &g.mahjong;
    const reacting = m.phase == 'r';
    const title = sidebarTitle(g);
    const remaining = @max(0, m.seconds);
    const accent: u32 = if (remaining < 4) red else gold;
    var buf: [60]u8 = undefined;
    hud.plaque(117, 144, 196, 78, brass);
    fitted(91, 140, 22, 124, paper, title);
    text(180, 139, 30, accent, fmt(&buf, "{d}", .{@as(u32, @intFromFloat(@ceil(remaining)))}) catch unreachable);
    fill(33, 168, 168, 4, 0x58443f, 255);
    fill(33, 168, 168 * d.clamp(remaining / (if (reacting) m.call_seconds else 20)), 4, accent, 255);

    const n = std.mem.findScalar(u8, &m.dora, 255) orelse m.dora.len;
    if (n != 0) {
        cut(117, 250, 196, 107, ink, 219);
        fitted(117, 218, 18, 178, gold, say(g, "Dora indicators", "宝牌指示牌"));
        for (m.dora[0..n], 0..) |id, i| tile(g, 117 + (2 * fl(i) + 1 - fl(n)) * 18, 264, 34, id);
    }
    if (reacting and m.last < 34) {
        cut(117, 397, 196, 162, ink, 219);
        const offer = switch (m.offer) {
            'a' => say(g, "Closed kan", "暗杠"),
            'k' => say(g, "Added kan", "加杠"),
            'r' => say(g, "Riichi", "立直"),
            else => say(g, "Discard", "打出"),
        };
        fitted(117, 339, 20, 180, paper, fmt(&buf, "{s} · {s}", .{ if (m.actor == g.localPlayer()) g.words().you else g.words().names[m.actor], offer }) catch unreachable);
        tile(g, 117, 411, 76, m.last);
    }
    const ready = m.ready[g.localPlayer()];
    if (m.furiten or ready) {
        cut(117, 516, 196, 45, ink, 224);
        const state = if (!ready) say(g, "Furiten", "振听") else if (m.furiten) say(g, "Riichi · Furiten", "立直 · 振听") else say(g, "Riichi", "立直");
        fitted(117, 516, 20, 192, if (m.furiten) red else gold, state);
    }
}

fn callNotice(g: *const r.Game) void {
    const b = g.mahjong.motion.call orelse return;
    const side = (b.who + 4 - g.localPlayer()) % 4;
    const word = switch (b.kind) {
        'a' => say(g, "Closed kan", "暗杠"),
        '+' => say(g, "Added kan", "加杠"),
        'k' => say(g, "Open kan", "明杠"),
        'p' => say(g, "Pon", "碰"),
        'c' => say(g, "Chi", "吃"),
        else => return,
    };
    // Keep the river and the decision column clear. The owner's crest
    // remains visible for a beat after the exposed tiles land.
    const accent = r.colors[b.who];
    const fade = d.ease((b.age - 0.94) / 0.18);
    const pop = d.ease(b.age / 0.13);
    const x = ([4]f32{ 640, 947, 640, 333 })[side];
    const y = ([4]f32{ 502, 250, 130, 250 })[side] + 10 * (1 - pop) - 14 * fade;
    const w: f32 = if (g.locale() == .en) 187 else 132;
    cut(x, y, w + 4, 50, accent, 240);
    cut(x, y, w, 46, ink, 245);
    hud.icon(x - w / 2 + 23, y, b.who, 2.3 + 0.6 * pop, accent);
    fitted(x + 17, y, 26 + 3 * pop, w - 51, gold, word);
    fill(x - w / 2 + 7, y + 20, (w - 14) * (1 - b.age / 1.12), 2, accent, 255);
}

fn better(g: *const r.Game, a: usize, b: usize) bool {
    if (g.forfeited(a) != g.forfeited(b)) return g.forfeited(b);
    return !g.forfeited(a) and g.mahjong.scores[a] > g.mahjong.scores[b];
}

fn winLabel(g: *const r.Game, id: usize, buf: []u8) label {
    const m = &g.mahjong;
    const yakuman = if (m.yakuman[id] > 0) m.yakuman[id] else if (m.han[id] == 0 and m.fu[id] == 0) @as(u8, 1) else 0;
    if (yakuman > 0) {
        if (yakuman == 1) return say(g, "Yakuman", "役满");
        return fmt(buf, "{d}{s}", .{ yakuman, say(g, "x Yakuman", "倍役满") }) catch unreachable;
    }
    return fmt(buf, "{d} {s}  {d} {s}", .{ m.han[id], say(g, "han", "番"), m.fu[id], say(g, "fu", "符") }) catch unreachable;
}

fn results(g: *const r.Game, in: d.Input, final: bool) void {
    const m = &g.mahjong;
    const w = g.words();
    const ranked = g.net.matchID != 0;
    fill(d.viewport.left, d.viewport.top, d.viewport.fullWidth, d.viewport.fullHeight, ink, 128);
    hud.plaque(640, 360, 738, 592, brass);
    hud.filigree(640, 99, 380);
    text(640, 138, 31, gold, if (final) say(g, "Final standings", "最终排名") else say(g, "Hand scores", "本局结算"));
    if (final and ranked and !g.net.receivedReceipt) {
        fitted(640, 350, 24, 670, paper, if (g.net.receiptClosed) w.resultsUnavailable else w.resultsPending);
        hud.button(in, ui.leave, w.leave);
        return;
    }
    var buf: [128]u8 = undefined;
    const result = switch (m.result) {
        't' => say(g, "Tsumo", "自摸"),
        'w' => say(g, "Ron", "荣和"),
        'e' => say(g, "Exhaustive draw", "流局"),
        else => say(g, "Table closed", "牌局结束"),
    };
    // The referee has already dealt the next hand when showing the recap.
    text(640, 180, 23, paper, if (final) fmt(&buf, "{s} {d}  ·  {s}", .{ say(g, "East", "东"), m.hand + 1, result }) catch unreachable else result);
    var order = [_]usize{ 0, 1, 2, 3 };
    std.mem.sort(usize, &order, g, better);
    var place: usize = 1;
    for (order, 0..) |id, i| {
        if (i > 0 and better(g, order[i - 1], id)) place = i + 1;
        const y = 236 + 61 * fl(i);
        const won = m.winners & (@as(u8, 1) << @intCast(id)) != 0;
        const mine = g.localPlayer() == id;
        cut(640, y, 670, 53, if (mine) 0x513830 else ink, 232);
        hud.num(343, y, 24, if (place == 1) gold else paper, place);
        hud.icon(394, y, id, 3, r.colors[id]);
        fitted(490, y, 22, 144, paper, if (mine) w.self[id] else w.names[id]);
        fitted(626, y, 24, 120, gold, fmt(&buf, "{d}", .{m.scores[id]}) catch unreachable);
        const change = m.delta[id];
        fitted(748, y, 21, 110, if (change < 0) red else jade, fmt(&buf, "{s}{d}", .{ if (change > 0) "+" else "", change }) catch unreachable);
        if (g.forfeited(id)) {
            text(889, y, 20, red, w.forfeit);
        } else if (won) {
            fitted(889, y, 20, 151, gold, winLabel(g, id, &buf));
        }
    }
    fill(325, 465, 630, 2, brass, 230);
    if (!final) {
        fitted(640, 538, 24, 620, gold, fmt(&buf, "{s} {d}  ·  {s}  {d}", .{ say(g, "East", "东"), m.hand + 1, w.automatic, @as(u32, @intFromFloat(@ceil(m.recap))) }) catch unreachable);
        return;
    }
    if (ranked) {
        const rank = g.inn.profile.rank;
        const title = rank.label(w, &buf);
        const tied = g.net.receipt[3] == 0 and place == 1;
        var detail: [164]u8 = undefined;
        fitted(640, 495, 24, 628, gold, if (tied) w.unscored else if (rank.played <= @import("rank.zig").placements) title else hud.rankChange(&detail, title, @as(i64, rank.lp) - g.net.receipt[0]));
        if (g.net.receipt[5] != 0) fitted(640, 532, 22, 628, paper, fmt(&buf, "{s}  +{d}", .{ w.prize, g.net.receipt[4] }) catch unreachable);
    }
    hud.button(in, ui.leave, w.leave);
}

pub fn draw(g: *const r.Game, in: d.Input) void {
    d.ui();
    const m = &g.mahjong;
    if (m.phase == 'e' or g.phase == .finish) return results(g, in, true);
    if (m.recap > 0) return results(g, in, false);
    if (m.phase == 0) {
        if (!g.rankedActive()) hud.back(in, g.words().tavern);
        hud.mute(g, in);
        hud.plaque(640, 360, 522, 68, brass);
        fitted(640, 360, 23, 490, paper, if (g.net.rejoin != .none) g.words().resuming else if (g.net.paused) g.words().paused else g.words().wait_seats);
        return;
    }
    header(g, in);
    if (g.net.paused) {
        hud.plaque(640, 360, 522, 68, brass);
        fitted(640, 360, 23, 490, paper, if (g.net.rejoin != .none) g.words().resuming else g.words().paused);
        return;
    }
    hand(g, in);
    actions(g, in);
    sidebar(g);
    callNotice(g);
}

fn press(area: ui.Rect, touch: bool) d.Input {
    return .{ .pressed = 1, .down = 1, .released = 0, .dt = 0, .cancel = 0, .keys = 0, .touch = @intFromBool(touch), .x = 0, .y = 0, .pressX = area.x, .pressY = area.y };
}

fn tilePress(g: *const r.Game, i: usize, touch: bool) d.Input {
    const p = faces.face(&g.mahjong, g.localPlayer(), i).centre;
    return press(ui.area(p.x, p.y, 0, 0), touch);
}

test "riichi hand requires a legal choice, selects before discarding and respects draw spacing" {
    const expect = std.testing.expect;
    var g = r.Game{ .phase = .aim, .role = 3 };
    var frame: d.Frame = undefined;
    defer d.scene = .{};
    @import("riichi_world.zig").view(&g).show(&g, &frame);
    const m = &g.mahjong;
    m.phase = 'd';
    m.actor = 2;
    m.counts[2] = 14;
    m.draw = 13;
    for (0..14) |i| {
        m.tiles[i] = @intCast(i);
        m.choices[i] = .{ .kind = 'd', .tile = @intCast(i) };
    }
    m.choices[14] = .{ .kind = 'r', .tile = 8 };
    const menu = Menu.make(m);
    try expect(menu.count == 2);
    for (0..14) |i| {
        var action = tilePress(&g, i, true);
        action.pressY = faces.face(m, 2, i).bottom + 7;
        try expect(input(&g, action) == null and m.selected == i);
        const choice = input(&g, action).?;
        try expect(choice.kind == 'd' and choice.tile == i);
        if (i < 13) try expect(pick(&g, tilePress(&g, i + 1, true)) == i + 1);
    }
    try expect(input(&g, press(menu.area(0), false)) == null and m.declaring and m.selected == null);
    try expect(input(&g, tilePress(&g, 7, true)) == null and m.selected == null);
    try expect(input(&g, tilePress(&g, 8, false)) == null and m.selected == 8);
    const declared = input(&g, press(menu.area(1), false)).?;
    try expect(declared.kind == 'r' and declared.tile == 8);

    m.ready[2] = true;
    m.declaring = false;
    m.selected = null;
    m.tiles[12] = m.draw;
    try expect(input(&g, tilePress(&g, 12, true)) == null and m.selected == null);
    try expect(input(&g, tilePress(&g, 13, true)) == null and m.selected == 13);
}

test "riichi reactions distinguish all sequences and pass, blocking stale and duplicate actions" {
    const expect = std.testing.expect;
    var g = r.Game{ .phase = .aim, .role = 2 };
    const m = &g.mahjong;
    m.phase = 'r';
    m.last = 4;
    for ("wkpcccx", [_]u8{ 4, 4, 4, 2, 3, 4, 255 }, 0..) |kind, id, i| m.choices[i] = .{ .kind = kind, .tile = id };
    const menu = Menu.make(m);
    try expect(menu.count == 7);
    for (0..menu.count) |i| {
        const area = menu.area(i);
        if (i > 0) try expect(menu.area(i - 1).bounds(true)[3] < area.bounds(true)[1]);
        try std.testing.expectEqual(m.choices[i], input(&g, press(area, true)).?);
    }
    const action = press(menu.area(0), false);
    g.net.paused = true;
    try expect(input(&g, action) == null);
    g.net.paused = false;
    m.acted = true;
    try expect(input(&g, action) == null);
    m.acted = false;
    m.recap = 2;
    try expect(input(&g, action) == null);
}

test "riichi win and kan choices stay distinct and riichi can be cancelled before discard" {
    var g = r.Game{ .phase = .aim, .role = 1 };
    const m = &g.mahjong;
    m.phase = 'd';
    for ("taakrd", [_]u8{ 6, 1, 4, 8, 6, 6 }, 0..) |kind, id, i| m.choices[i] = .{ .kind = kind, .tile = id };
    const menu = Menu.make(m);
    for (0..4) |i| try std.testing.expectEqual(m.choices[i], input(&g, press(menu.area(i), false)).?);
    try std.testing.expect(input(&g, press(menu.area(4), true)) == null and m.declaring);
    const declaring = Menu.make(m);
    try std.testing.expect(declaring.count == 2);
    try std.testing.expect(input(&g, press(declaring.area(1), true)) == null);
    try std.testing.expect(input(&g, press(declaring.area(0), true)) == null and !m.declaring);
}

test "riichi scores preserve ties and order forfeits after every finisher" {
    var g = r.Game{};
    g.mahjong.scores = .{ -200, 18000, 18000, 64200 };
    g.net.receipt[3] = 8;
    try std.testing.expect(!better(&g, 1, 2) and !better(&g, 2, 1));
    try std.testing.expect(better(&g, 2, 0) and better(&g, 0, 3));
}

test "riichi yakuman labels, reaction waiting sidebar and positive menu button heights" {
    const expect = std.testing.expect;
    const expectEqualStrings = std.testing.expectEqualStrings;
    var g = r.Game{};
    var buf: [64]u8 = undefined;
    g.mahjong.yakuman = .{ 1, 2, 0, 0 };
    g.mahjong.han = .{ 0, 0, 3, 0 };
    g.mahjong.fu = .{ 0, 0, 40, 0 };
    try expectEqualStrings("Yakuman", winLabel(&g, 0, &buf));
    try expectEqualStrings("2x Yakuman", winLabel(&g, 1, &buf));
    try expectEqualStrings("3 han  40 fu", winLabel(&g, 2, &buf));
    try expectEqualStrings("Yakuman", winLabel(&g, 3, &buf));
    g.language = .zh;
    try expectEqualStrings("役满", winLabel(&g, 0, &buf));
    try expectEqualStrings("2倍役满", winLabel(&g, 1, &buf));
    try expectEqualStrings("3 番  40 符", winLabel(&g, 2, &buf));
    try expectEqualStrings("役满", winLabel(&g, 3, &buf));

    g.language = .en;
    g.mahjong.phase = 'r';
    try expectEqualStrings("Waiting", sidebarTitle(&g));
    g.mahjong.choices[0] = .{ .kind = 'p', .tile = 4 };
    try expectEqualStrings("Call window", sidebarTitle(&g));
    g.mahjong.acted = true;
    try expectEqualStrings("Waiting", sidebarTitle(&g));
    g.language = .zh;
    try expectEqualStrings("等待中", sidebarTitle(&g));
    g.mahjong.acted = false;
    g.mahjong.choices[0] = .{};
    try expectEqualStrings("等待中", sidebarTitle(&g));

    const dense = Menu{ .count = 48 };
    for (0..dense.count) |i| try expect(dense.area(i).h >= 1);
}

test "riichi table pick covers the face and selection from every seat, with a draw and up to four melds" {
    var frame: d.Frame = undefined;
    defer d.scene = .{};
    for (0..4) |seat| {
        var g = r.Game{ .phase = .aim, .role = @intCast(seat + 1), .variant = 2 + seat % 2 };
        @import("riichi_world.zig").view(&g).show(&g, &frame);
        for (0..5) |meld_count| {
            const m = &g.mahjong;
            const n = 14 - 3 * meld_count;
            m.* = .{ .phase = 'd', .actor = @intCast(seat), .draw = @intCast(n - 1) };
            for (0..meld_count) |j| m.melds[seat][j] = .{ .kind = 'k', .tile = @intCast(30 + j), .from = @intCast((seat + 1) % 4) };
            m.counts[seat] = @intCast(n);
            for (0..n) |j| {
                m.tiles[j] = @intCast(j);
                m.choices[j] = .{ .kind = 'd', .tile = @intCast(j) };
            }
            const row = faces.row(m, seat);
            try std.testing.expect(row.left > -7 and row.right < 7);
            for (0..n) |j| {
                const face = faces.face(m, seat, j);
                try std.testing.expect(face.top > 549 and face.bottom < 688);
                for ([_]bool{ false, true }) |touch| {
                    // A shallow table view exposes the cap as well as the face.
                    const cap = d.project(face.pose.move(0, faces.depth / 2, -faces.length / 2).p);
                    const cap_tap = press(ui.area(cap.x, cap.y, 0, 0), touch);
                    try std.testing.expect(input(&g, cap_tap) == null and m.selected == j);
                    const moved = faces.face(m, seat, j);
                    try std.testing.expect(moved.centre.y > face.centre.y and moved.bottom < 688);
                    const repeat = input(&g, cap_tap) orelse return error.MissedCap;
                    try std.testing.expect(repeat.kind == 'd' and repeat.tile == j);
                    m.selected = null;
                    for ([_]f32{ -faces.width * 0.40, faces.width * 0.40 }) |x| for ([_]f32{ -faces.length * 0.40, faces.length * 0.40 }) |z| {
                        const p = d.project(face.pose.move(x, faces.depth, z).p);
                        const tap = press(ui.area(p.x, p.y, 0, 0), touch);
                        try std.testing.expect(pick(&g, tap) == j);
                        try std.testing.expect(input(&g, tap) == null and m.selected == j);
                        try std.testing.expect(pick(&g, tilePress(&g, j, touch)) == j);
                        const action = input(&g, tap) orelse return error.MissedSecondTap;
                        try std.testing.expect(action.kind == 'd' and action.tile == j);
                        m.selected = null;
                    };
                }
            }
            try std.testing.expect(pick(&g, press(ui.area(640, 350, 0, 0), true)) == null);
        }
    }
}

test "riichi picking follows sliding tiles and excludes the draw in flight" {
    var frame: d.Frame = undefined;
    defer d.scene = .{};
    var g = r.Game{ .phase = .aim, .role = 1, .variant = 2 };
    @import("riichi_world.zig").view(&g).show(&g, &frame);
    const m = &g.mahjong;
    m.counts[0] = 14;
    m.draw = 9;
    const before = faces.row(m, 0);
    const click = tilePress(&g, 7, false);
    m.counts[0] = 13;
    m.draw = 255;
    m.motion.thrown = .{ .who = 0, .slot = 3, .index = 0, .kind = 'd', .start = faces.seat(0), .left = before.left, .age = 0.10 };
    try std.testing.expect(pick(&g, click) == 6);
    m.motion.thrown = null;
    const last = tilePress(&g, 12, true);
    m.motion.drawn = .{ .who = 0, .index = 12, .kind = 'd', .start = faces.wallPose(0, 0) };
    try std.testing.expect(pick(&g, last) == null);
    m.motion.drawn.?.age = @import("riichi_motion.zig").draw_contact;
    try std.testing.expect(pick(&g, last) == 12);
}
