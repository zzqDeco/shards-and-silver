// The doors stay closed until the account service accepts the player.
// Only geometry, focus and request state cross the boundary to the editors.
const d = @import("draw.zig");
const h = @import("hud.zig");
const r = @import("rules.zig");
const ui = @import("ui.zig");
const Page = @import("account_types.zig").Page;
pub const Status = @import("account_types.zig").Status;
const configured = @import("online.zig").configured;
extern fn account_signed_in() c_int;
extern fn account_page(page: Page) void;
extern fn account_status() Status;
extern fn account_select(id: c_int) void;
extern fn account_focus() c_int;
extern fn account_keyboard_covers(y: f32) c_int;
extern fn account_field(id: c_int, x: f32, y: f32, w: f32, height: f32, visible: c_int, chinese: c_int) void;
extern fn account_submit() void;
extern fn account_restore() void;
extern fn account_logout() void;
extern fn account_acknowledge() void;

fn loginNotice(status: Status) bool {
    return status == .session_only or status == .save_failed;
}

const gold = 0xffce76;
const cream = 0xffeed2;
const dim = 0xd1ab8a;
const accent = 0x80e2c1;
const cx = 975;
const width = 420;
const Text = []const u8;
const rect = ui.area;
const language = rect(114, 66, 170, 76).padded(8, 6);
const quit = rect(114, 656, 170, 76).padded(8, 6);
const tabs = [_]ui.Rect{ rect(cx - 107, 231, 206, 70), rect(cx + 107, 231, 206, 70) };
const submit = rect(cx, 562, width, 86).padded(10, 3);
const recover = rect(cx, 650, 352, 74).padded(10, 3);
const finish = rect(cx, 605, width, 96).padded(10, 6);
const next = rect(1122, 110, 184, 86).padded(6, 3);
const done = rect(1122, 206, 184, 76).padded(6, 3);
const compactField = rect(770, 112, 450, 74);

fn field(page: Page, i: usize) ui.Rect {
    return rect(cx, if (page == .recover) 258 + 85 * d.fl(i) else 330 + 106 * d.fl(i), width, 68);
}

pub const Door = struct {
    locked: bool = true,
    page: Page = .login,
    retry_in: f32 = 2,
    attempts: u8 = 0,
    outside_time: f32 = 0,

    fn change(self: *Door, page: Page) void {
        self.page = page;
        account_page(page);
    }
    fn acknowledge(self: *Door) bool {
        // Only show the door again if confirming a recovery code produced
        // another notice. Redrawing the form on entry recreates native fields.
        account_acknowledge();
        self.locked = account_signed_in() == 0;
        return self.locked;
    }
    pub fn waiting(self: *Door, game: *r.Game, in: d.Input) bool {
        if (r.tracing() or account_signed_in() != 0) {
            self.* = .{ .locked = false };
            return false;
        }
        if (!self.locked) {
            // Let the transport finish closing a table before resetting the hall.
            if (game.phase != .welcome) return false;
            game.* = game.resetPreserving();
            game.clock = 0;
            self.* = .{};
        }
        self.outside_time += in.dt;
        const state = account_status();
        if (in.pressed == 0) {
            // A short service restart should not need even a tap. Bound retries
            // so a longer outage leaves the player in control.
            if (state == .retry_restore and self.attempts < 3) {
                self.retry_in -= in.dt;
                if (self.retry_in <= 0) {
                    self.attempts += 1;
                    self.retry_in = if (self.attempts == 1) 4 else 8;
                    account_restore();
                }
            }
            return true;
        }
        if (state == .sending) {
            if (in.touch == 0 and quit.hot(in)) d.scene.out.quit = 1 else if (language.hot(in)) game.language = game.locale().other();
            return true;
        }
        if (state == .clear_failed and submit.hot(in)) {
            account_logout();
            return true;
        }
        if (state == .restoring or state == .retry_restore or state == .clear_failed or loginNotice(state)) {
            if (in.touch == 0 and quit.hot(in)) {
                d.scene.out.quit = 1;
            } else if (language.hot(in)) {
                game.language = game.locale().other();
            } else if (state == .retry_restore) {
                if (submit.hot(in)) {
                    self.retry_in = 2;
                    self.attempts = 0;
                    account_restore();
                } else if (recover.hot(in)) {
                    self.retry_in = 2;
                    self.attempts = 0;
                    account_logout();
                }
            } else if (loginNotice(state) and submit.hot(in)) {
                return self.acknowledge();
            }
            return true;
        }
        if (state == .receipt) {
            if (!finish.hot(in)) return true;
            return self.acknowledge();
        }
        const focus = account_focus();
        if (self.compact(in, focus)) {
            if (next.hot(in)) {
                if (focus == self.last()) {
                    if (configured()) account_submit();
                } else account_select(focus + 1);
            } else if (!compactField.hot(in)) account_select(-1);
        } else if (in.touch == 0 and quit.hot(in)) {
            d.scene.out.quit = 1;
        } else if (language.hot(in)) {
            game.language = game.locale().other();
        } else if (recover.hot(in)) {
            self.change(if (self.page == .recover) .login else .recover);
        } else if (submit.hot(in)) {
            if (configured()) account_submit();
        } else if (self.page != .recover and tabs[0].hot(in)) {
            if (self.page != .login) self.change(.login);
        } else if (self.page != .recover and tabs[1].hot(in)) {
            if (self.page != .register) self.change(.register);
        } else {
            for (0..self.last() + 1) |i| {
                if (!field(self.page, i).hot(in)) continue;
                if (focus != i) account_select(@intCast(i));
                return true;
            }
            account_select(-1);
        }
        return true;
    }
    fn last(self: Door) usize {
        return if (self.page == .recover) 2 else 1;
    }
    fn compact(self: Door, in: d.Input, focus: c_int) bool {
        if (in.touch == 0 or focus < 0 or focus > self.last()) return false;
        const bottom = field(self.page, self.last());
        return account_keyboard_covers(bottom.y + bottom.h / 2) != 0;
    }

    pub fn draw(self: Door, game: *const r.Game, in: d.Input) void {
        d.ui();
        const zh = game.locale() == .zh;
        const focus = account_focus();
        const status = account_status();
        const count = self.last() + 1;
        const copy = &game.words().door;
        const labels = [3]Text{ copy.user, if (self.page == .recover) copy.new_password else copy.password, copy.code };
        const go: Text = switch (self.page) {
            .login => copy.enter,
            .register => copy.create,
            .recover => copy.reset,
        };
        rail(self.outside_time);
        const modal = status == .receipt or status == .restoring or status == .retry_restore or status == .clear_failed or loginNotice(status);
        if (!modal and status != .sending and self.compact(in, focus)) {
            // Leave the lower part of a landscape phone to the keyboard.
            // Return or Next advances through the same fields in place.
            h.fitted(848, 38, 22, 544, gold, go);
            const progress = (width - 32) / @as(f32, d.fl(count));
            for (0..count) |i| {
                d.fill(560 + (progress + 8) * d.fl(i), 174, progress, 4, if (i <= focus) accent else dim, 225);
            }
            inline for (0..3) |i| {
                if (i == focus) {
                    editor(compactField, i, labels[i], true, zh);
                } else hide(i);
            }
            if (focus == count - 1 and !configured()) h.text(next.x, next.y, 22, dim, go) else h.button(in, next, if (focus == count - 1) copy.submit else copy.next);
            h.plaque(done.x, done.y, done.w, done.h - 10, dim);
            h.text(done.x, done.y, 22, cream, copy.done);
            return;
        }
        h.sign(cx, 35, "SHARDS", 8, true);
        h.sign(cx, 120, "& SILVER", 5, false);
        h.filigree(cx, 185, 386);

        if (status == .receipt) {
            h.icon(cx, 260, 0, 6, accent);
            h.text(cx, 328, 27, gold, copy.save_code);
            h.plaque(cx, 414, width, 112, dim);
            inline for (0..2) |i| account_field(i, cx, 391 + 46 * d.fl(i), width - 26, 44, 1, @intFromBool(zh));
            hide(2);
            h.fitted(cx, 506, 21, width + 30, cream, copy.both_lines);
            h.fitted(cx, 536, 20, width + 30, dim, copy.shown_once);
            h.button(in, finish, copy.saved);
            return;
        }
        h.plaque(language.x, language.y, 146, 55, if (language.hot(in)) gold else dim);
        h.text(language.x, language.y, 23, cream, game.locale().other().copy().language);
        if (in.touch == 0) {
            h.plaque(quit.x, quit.y, 146, 55, if (quit.hot(in)) gold else dim);
            h.fitted(quit.x, quit.y, 22, 123, cream, game.words().quit);
        }
        if (status == .restoring or status == .retry_restore or status == .clear_failed or loginNotice(status)) {
            inline for (0..3) |i| hide(i);
            h.icon(cx, 297, 0, 6, accent);
            if (status == .restoring) {
                h.text(cx, 396, 27, cream, copy.restoring);
            } else if (status == .clear_failed) {
                h.fitted(cx, 396, 24, width, cream, copy.clear_failed);
                h.button(in, submit, copy.retry_logout);
            } else if (status == .retry_restore) {
                h.fitted(cx, 396, 26, width, cream, copy.restore_failed);
                h.button(in, submit, copy.retry);
                h.text(cx, recover.y, 23, if (recover.hot(in)) gold else cream, copy.switch_account);
            } else {
                const reason: Text = if (status == .session_only)
                    copy.session_only
                else
                    copy.save_failed;
                h.fitted(cx, 396, 26, width, cream, reason);
                h.fitted(cx, 437, 20, width, dim, copy.sign_in_again);
                h.button(in, submit, copy.proceed);
            }
            return;
        }
        if (self.page == .recover) {
            h.fitted(cx, 212, 20, 392, dim, copy.recovery);
        } else {
            for (tabs, 0..) |tab, i| {
                const selected = @backingInt(self.page) == i;
                const title: Text = if (i == 0) copy.sign_in else copy.register;
                if (selected or tab.hot(in)) h.cut(tab.x, tab.y, tab.w, 57, 0x8c4930, if (selected) 132 else 60);
                h.text(tab.x, tab.y, 27, if (selected) gold else dim, title);
                d.fill(tab.x - tab.w / 2, tab.y + 28, tab.w, if (selected) 3 else 1, if (selected) gold else dim, if (selected) 255 else 140);
            }
        }
        inline for (0..3) |i| {
            if (i < count) editor(field(self.page, i), i, labels[i], focus == i, zh) else hide(i);
        }
        const hint: Text = if (!configured())
            copy.unconfigured
        else switch (status) {
            .name => copy.bad_name,
            .password => copy.bad_password,
            .code => copy.bad_code,
            .denied => if (self.page == .register) copy.name_taken else copy.denied,
            .busy => copy.slow,
            .offline => copy.offline,
            .logout_failed => copy.logout_failed,
            else => if (self.page == .login) "" else copy.password_hint,
        };
        if (hint.len > 0) h.fitted(cx, 497, 21, width + 36, if (status == .ready and configured()) dim else 0xffb187, hint);
        if (status == .sending) {
            h.text(cx, submit.y, 25, accent, copy.connecting);
        } else if (configured()) h.button(in, submit, go) else h.text(cx, submit.y, 25, dim, go);
        const link: Text = if (self.page == .recover) copy.back else copy.recover;
        h.text(cx, recover.y, 23, if (recover.hot(in)) gold else cream, link);
        for (r.sides) |dir| h.diamond(cx + dir * 149, recover.y, 1.3, dim);
    }
};

fn hide(i: c_int) void {
    account_field(i, 0, 0, 0, 0, 0, 0);
}
fn editor(box: ui.Rect, i: c_int, label: Text, active: bool, zh: bool) void {
    const x = box.x;
    const y = box.y;
    const color: u32 = if (active) accent else gold;
    h.cut(x, y, box.w, box.h, if (active) accent else 0x976944, 255);
    h.cut(x, y, box.w - 4, box.h - 4, 0x100f1b, 255);
    const start = x - box.w / 2;
    const slot: f32 = if (zh) 126 else 159;
    h.fitted(start + slot / 2, y, 21, slot - 22, color, label);
    d.fill(start + slot, y - 13, 2, 26, color, 123);
    account_field(i, x + slot / 2, y, box.w - slot - 20, box.h - 6, 1, @intFromBool(zh));
}

// Full-height woven side panel. The visible brass seam joins it to the street.
fn rail(clock: f32) void {
    for (0..14) |i| d.fill(680 - 7 * d.fl(i), d.viewport.top, 7, d.viewport.fullHeight, 0x100b17, @intCast(126 - i * 9));
    d.fill(684, d.viewport.top, 780, d.viewport.fullHeight, 0x160f1b, 243);
    for (0..18) |i| d.fill(689, d.viewport.top + d.fl(i) * 48, 760, 48, 0x71352b, @intCast(if (i < 8) 96 - 10 * i else (i - 8) * 6));
    for (0..42) |i| {
        const x = 715 + d.fl(i) * 18;
        d.fill(x, d.viewport.top, 4, d.viewport.fullHeight, 0x0e0715, 29);
    }
    d.fill(682, d.viewport.top, 33, d.viewport.fullHeight, 0x2b1b26, 255);
    for ([_]f32{ 683, 688, 708, 713 }) |x| d.fill(x, d.viewport.top, 2, d.viewport.fullHeight, 0xbc824b, 255);
    for (0..19) |i| {
        const y = -25 + d.fl(i) * 44;
        h.diamond(699, y, 2.7, 0xb57745);
        h.diamond(699, y, 1.3, 0xffcc73);
    }
    const glint = @round(4 * @max(0, @sin(clock * 1.7)));
    d.fill(cx - 164 - glint, 33, 7 + glint * 2, 2, 0xfff4bd, 228);
    d.fill(cx - 162, 30 - glint, 2, 8 + glint * 2, 0xfff4bd, 228);
}
