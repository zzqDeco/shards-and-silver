// Subtitles stay clear of the virtual stick, crest and power dial. No
// full-screen text layer interrupts walking, aiming or following a shot.
const d = @import("draw.zig");
const h = @import("hud.zig");
const ui = @import("ui.zig");
const r = @import("rules.zig");
const inn = @import("inn.zig");
const view = d.viewport;
const amber = 0xffce77;
const cream = 0xffedd1;
const sea = 0x87e3d0;
const wine = 0x19141d;
const Speaker = enum { keeper, lad, tip, won };
const Text = []const u8;
const Local = struct {
    zh: bool,
    touch: bool,
    fn say(self: Local, en: Text, zh: Text) Text {
        return if (self.zh) zh else en;
    }

    fn line(self: Local, y: f32, who: Speaker, words: Text) void {
        const speaker = switch (who) {
            .keeper => self.say("Keeper", "老板"),
            .lad => self.say("Pip", "小二"),
            .tip => self.say("Hint", "提示"),
            .won => self.say("Won", "得手"),
        };
        const color: u32 = if (who == .keeper or who == .won) amber else sea;
        const size: f32 = if (self.zh) 25 else 24;
        const space = @min(664, h.textWidth(size, words) + 3);
        const prefix = h.textWidth(20, speaker) + 34;
        const width = prefix + space + 46;
        const left = view.cx - width / 2;
        h.cut(view.cx, y + 3, width + 4, 57, wine, 114);
        h.cut(view.cx, y, width, 56, wine, 224);
        d.fill(left + 13, y - 15, 3, 30, color, 221);
        h.text(left + 13 + prefix / 2, y - 1, 20, color, speaker);
        h.diamond(left + 13 + prefix, y, 1, color);
        h.fitted(left + 27 + prefix + space / 2, y - 1, size, space, cream, words);
    }
    fn quietButton(_: Local, in: d.Input, area: ui.Rect, title: Text) void {
        h.plaque(area.x, area.y, area.w - 4, area.h - 7, if (area.hot(in)) amber else 0x956638);
        h.fitted(area.x, area.y, 22, area.w - 22, cream, title);
    }
    fn bar(self: Local, time: f32) void {
        if (time < 2.3) self.line(629, .keeper, self.say("Warm your hands. First one’s on me.", "烤烤手吧，骑士。第一杯我请。")) else if (time < 4.7) self.line(629, .keeper, self.say("See that table? I nearly lost this inn there.", "看见那张桌子了吗？我差点把酒馆输在那儿。")) else if (time < 6.2) self.line(629, .lad, self.say("This story again?", "您又要讲这段啦？")) else self.line(629, .keeper, self.say("Hush, lad. Set the table.", "去，给骑士摆一桌。"));
    }
    fn ending(self: Local, time: f32) void {
        if (time < 2.8) self.line(629, .keeper, self.say("And that’s how I kept the inn.", "瞧，这就是我保住酒馆的那一手。")) else if (time < 5.15) self.line(629, .lad, self.say("Between us? He only bet a keg of ale.", "偷偷告诉你，他赌的其实就一桶啤酒。"));
    }
    fn walking(self: Local, g: *const r.Game, in: d.Input) void {
        const first = g.lesson.step == .entrance;
        const t = g.lesson.time;
        const near = g.inn.target(g.lesson.step) != null;
        if (self.touch) self.quietButton(in, ui.skipStory, self.say("Skip tutorial", "跳过教学"));
        if (!near) landmark(g, first);
        if (near) return;
        if (first and t < 2.75) {
            self.line(583, .keeper, self.say("Come in, knight! Leave the snow outside.", "进来吧，骑士！快把门外的雪抖一抖。"));
        } else if (first and t < 8.0) {
            self.line(583, .tip, if (self.touch) self.say("Left thumb to walk, right to look. Find the bar.", "左手移动，右手转向，走到吧台前。") else self.say("Walk with WASD, look with the mouse. Find the bar.", "用 WASD 走到吧台前，移动鼠标转向。"));
        } else {
            self.line(583, .tip, if (first) self.say("Take the stool by the keeper.", "坐到老板面前的高凳上。") else self.say("Pick any seat at Table I for a lesson.", "到一号桌，挑个座位试试手。"));
        }
    }
    fn play(self: Local, g: *const r.Game) void {
        const story = g.lesson;
        if (g.phase == .rolling or g.controls.cancelled) return;
        if (g.phase == .settle) {
            if (story.beat == .win) {
                self.line(78, .won, if (!g.bodies[1].alive) self.say("Last crest takes all!", "只剩你了，银币全归你！") else self.say("The silver is yours.", "银币归你！"));
            } else if (!g.bodies[0].alive) {
                self.line(78, .keeper, self.say("Strong arm. Short table.", "好力气，可惜桌子就这么大。"));
            } else if (!g.anyCoin()) self.line(78, .keeper, self.say("Off the table, out of play.", "银币落地，谁也拿不到。")) else self.line(78, .keeper, self.say("Try that one again.", "再试一手。"));
            return;
        }
        if (g.phase == .setting) {
            if (story.resumeAt == .ending) return;
            self.line(82, .keeper, switch (story.step) {
                .silver => self.say("Closest crest takes the silver when it all stops.", "都停稳了，银币归离它最近的家徽。"),
                .duel => self.say("My last flick never touched the silver.", "当年最后一弹，我压根没碰银币。"),
                else => self.say("One big coin is worth three small ones.", "一枚大银币，抵三枚小的。"),
            });
            return;
        }
        if (g.controls.precision) {
            self.line(644, .tip, if (self.touch) self.say("Pick a rim point, aim, set power, then tap Flick.", "拖圆环选击点，调方向和力度，再点弹出。") else self.say("Pick a rim point. Use arrows to aim and set power. Space fires.", "拖圆环选击点，方向键调方向和力度，空格弹出。"));
        } else if (g.drag) {
            self.line(57, .tip, if (self.touch) self.say("Pull farther for power. Slide back to cancel.", "拉得越远越用力，拖回起点可取消。") else self.say("Pull farther for power. Right-click to cancel.", "拉得越远越用力，右键可以取消。"));
        } else switch (story.step) {
            .silver => {
                if (story.attempts == 0 and g.time < 6) self.line(57, .tip, self.say("Pull the teal crest back gently and release.", "按住青色家徽，轻轻往回拉，松手。")) else self.line(57, .tip, self.say("Stop beside the coin. Try a short pull.", "试着轻一点，让家徽停在银币旁。"));
                pullPreview(g, 0.35);
            },
            .duel => {
                if (story.attempts == 0 and g.time < 4.0) self.line(57, .keeper, self.say("Beat my red crest to that big coin.", "想办法把我这枚红家徽的三分抢走。")) else {
                    self.line(57, .keeper, self.say("Who said you can’t knock mine away?", "谁说不能把我的家徽撞开了？"));
                    pullPreview(g, 0.65);
                }
            },
            .shards => {
                if (story.attempts != 0 or g.time > 9) {
                    self.line(57, .tip, self.say("Try the arch. Get closer to the big coin.", "试试穿过桥洞，靠近那枚大银币。"));
                    pullPreview(g, 0.55);
                } else if (g.time > 4) self.line(57, .tip, self.say("Tap your crest for fine aim. A rim shot adds spin.", "轻点家徽可以精调，偏心出手会带旋转。")) else self.line(57, .keeper, self.say("Bank off steel or break the bridge. Win more silver.", "借断剑反弹，或撞开木桥。看谁拿的分多。"));
            },
            else => unreachable,
        }
    }
};

fn landmark(g: *const r.Game, first: bool) void {
    const target = if (first) r.barSeat.p + d.Y * d.s(2.65) else inn.desks[0].stage.p + d.Y * d.s(0.63);
    const p = d.project(target);
    const on = d.visible(target) and p.x > 65 and p.x < 1215 and p.y > 125 and p.y < 513;
    const right = d.dot(target - d.scene.eye, d.scene.right) >= 0;
    const x: f32 = if (on) p.x else if (right) 1196 else 84;
    const y: f32 = (if (on) p.y else @as(f32, 344)) + 4 * @sin(g.clock * 3);
    h.diamond(x, y, 4, wine);
    h.diamond(x, y, 3, amber);
    h.diamond(x, y, 1.65, wine);
    if (on) {
        d.line(x, y + 11, x, y + 30, 2, amber, 212);
        h.diamond(x, y + 31, 1.25, cream);
    } else {
        const dx: f32 = if (right) 1 else -1;
        for (r.sides) |s| d.line(x + dx * 13, y + s * 7, x + dx * 21, y, 3, amber, 236);
    }
}

// The demonstration starts at the projected face, in the same logical
// pixels as pointer-down. It never modifies the actual player gesture.
fn pullPreview(g: *const r.Game, power: f32) void {
    const crest = g.bodies[g.player].pos() + d.Y * d.s(r.crestHalf);
    if (!d.visible(crest) or g.controls.orbit) return;
    const p = d.project(crest);
    const t = @mod(g.time, 2.45);
    const u = d.ease((t - 0.35) / 1.08);
    const fade = d.clamp(t * 5) * d.clamp((2.20 - t) * 3);
    const end = p.y + u * @min(695 - p.y, 18 + power * 177);
    if (fade <= 0 or end < p.y) return;
    for (0..7) |i| {
        const y = p.y + (end - p.y) * d.fl(i) / 7;
        d.fill(p.x - 2, y, 4, 4, cream, @intFromFloat(140 * fade));
    }
    for (0..12) |j| {
        const a = d.circle(d.tau * d.fl(j) / 12);
        const b = d.circle(d.tau * d.fl(j + 1) / 12);
        d.line(p.x + a[0] * 12, end + a[2] * 12, p.x + b[0] * 12, end + b[2] * 12, 4, cream, @intFromFloat(202 * fade));
    }
}

pub fn menuCaption(g: *const r.Game) Text {
    if (g.lesson.step != .off) return if (g.locale() == .zh) "跳过教学" else "Skip tutorial";
    return if (g.locale() == .zh) "雪夜的第一局" else "First Snow · Tutorial";
}

pub fn draw(g: *const r.Game, in: d.Input) void {
    const l = Local{ .zh = g.locale() == .zh, .touch = in.touch != 0 };
    const time = g.lesson.time;
    switch (g.lesson.step) {
        .off => {},
        .entrance, .table => {
            if (g.phase == .opening and g.time > 0.6 and g.time < 3.15) {
                h.fitted(view.cx, 577, 20, 420, amber, l.say("C H A P T E R   I", "第 一 章"));
                h.fitted(view.cx, 618, 36, 580, cream, l.say("First Snow", "雪夜的第一局"));
            } else if (g.phase == .welcome and g.inn.mode == .floor) l.walking(g, in) else if (g.phase == .welcome and g.inn.mode == .gift) {
                h.cut(957, 484, 494, 61, wine, 221);
                h.fitted(957, 484, 22, 458, cream, l.say("Check in if you like, then take a seat at Table I.", "可以先签到。起身后，到一号桌落座。"));
            }
        },
        .bar, .ending => {
            if (g.lesson.step == .bar) l.bar(time) else l.ending(time);
            l.quietButton(in, ui.fast, l.say("Continue", "继续"));
        },
        .choice => {
            if (g.lesson.departure != null) return;
            h.cut(view.cx, 515, 846, 100, wine, 223);
            h.fitted(view.cx, 496, 23, 785, amber, l.say("Four players. Three rounds. Up to three shots each round.", "在线四人开局，共三轮。每人每轮最多三弹。"));
            h.fitted(view.cx, 535, 21, 798, cream, l.say("Highest total wins. Casual is free. Ranked costs tokens.", "三轮总分最高者胜。娱乐免费，排位消耗代币。"));
            h.button(in, ui.drill, l.say("Keep practising", "再练一会儿"));
            h.button(in, ui.casual, l.say("Play casual", "娱乐匹配"));
            h.button(in, ui.rise, g.words().stand);
        },
        else => l.play(g),
    }
}
