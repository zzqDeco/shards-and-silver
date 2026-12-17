// The room is local. Online matchmaking starts after the walk to the first table.
const d = @import("draw.zig");
const r = @import("rules.zig");
const ui = @import("ui.zig");
const math = @import("std").math;
const v = d.v;

pub const Mode = enum { floor, sitting, stool, gift, rising, online, lan, entry, menu };
pub const entrance = v(7.68, 2.75, 13.60);
const layout = @import("layout.zig");
pub const tableScale = 0.345;
pub const tableRadius = layout.halfW * tableScale;
pub const stoolGap = 1.0;
pub const stoolOffset = tableRadius + stoolGap;
pub const stoolScale = 0.86;
pub const seatedEye = 3.96;
pub const Seat = struct {
    mode: Mode,
    pos: d.V,
    yaw: f32,
    reach: f32 = 2.22,

    pub fn prompt(self: Seat, w: *const @import("i18n.zig").Copy) []const u8 {
        return switch (self.mode) {
            .online => w.tableOne,
            .lan => w.tableTwo,
            .gift => w.daily,
            .stool => w.sit,
            else => unreachable,
        };
    }
};
const Desk = struct {
    mode: Mode,
    stage: d.T,

    fn init(mode: Mode, x: f32, z: f32) Desk {
        // Only the playing surface and the pieces use board units. The
        // trestles, stools and guests stand on the inn floor below it.
        return .{ .mode = mode, .stage = d.tr(x, 0, z).scale(tableScale) };
    }
    pub fn chairs(self: Desk) [4]Seat {
        const center = v(self.stage.p[0], layout.floor, self.stage.p[2]);
        return .{
            .{ .mode = self.mode, .pos = center + d.Z * d.s(stoolOffset), .yaw = 0 },
            .{ .mode = self.mode, .pos = center - d.Z * d.s(stoolOffset), .yaw = d.pi },
            .{ .mode = self.mode, .pos = center + d.X * d.s(stoolOffset), .yaw = -d.pi / 2 },
            .{ .mode = self.mode, .pos = center - d.X * d.s(stoolOffset), .yaw = d.pi / 2 },
        };
    }
};
const row = 4.10;
pub const desks = [_]Desk{ .init(.online, 2.22, row), .init(.lan, -9.05, row) };

// Occupied seats keep their solid footprints but cannot be selected.
pub const freeSeats = blk: {
    var list: [17]Seat = undefined;
    var n = 0;
    for (desks) |desk| for (desk.chairs()) |seat| {
        list[n] = seat;
        n += 1;
    };
    list[n] = .{ .mode = .gift, .pos = layout.barSeat.p, .yaw = 1.33, .reach = 2.64 };
    n += 1;
    for (0..layout.stools.len) |i| {
        if (layout.atCounter(i)) continue;
        list[n] = .{ .mode = .stool, .pos = layout.highStool(i).p, .yaw = d.pi / 2, .reach = 2.64 };
        n += 1;
    }
    for (layout.suppers, 0..) |top, i| for (r.sides) |side| {
        if (i == 0 and side < 0) continue;
        const p = layout.supperSeat(top, side).p;
        list[n] = .{ .mode = .stool, .pos = p, .yaw = math.atan2(top.p[0] - p[0], p[2] - top.p[2]) };
        n += 1;
    };
    if (n != list.len) @compileError("unassigned tavern seats");
    break :blk list;
};

fn distance2(p: d.V, q: d.V) f32 {
    const delta = (p - q) * v(1, 0, 1);
    return d.dot(delta, delta);
}

pub const State = struct {
    mode: Mode = .floor,
    pos: d.V = entrance,
    yaw: f32 = -0.88,
    pitch: f32 = 0.38,
    sit: f32 = 0,
    gait: f32 = 0,
    stride: f32 = 0,
    reply: f32 = 0,
    seat: ?Seat = null,
    gesture: enum { idle, pressed, look } = .idle,
    x: f32 = 0,
    y: f32 = 0,
    ranked: bool = false,
    profile: @import("rank.zig").Profile = .{},

    // End the doorway move on the person greeting the new arrival. Use
    // the same heading when movement becomes live, without a camera cut.
    pub fn arrival(step: @import("lesson.zig").Step) State {
        if (step != .entrance) return .{};
        const delta = layout.barSeat.p - entrance;
        return .{ .yaw = math.atan2(delta[0], -delta[2]), .pitch = 0.27 };
    }

    pub fn standing(self: *const State) State {
        return .{ .pos = self.pos, .yaw = self.yaw, .pitch = self.pitch };
    }
    pub fn nearby(self: *const State) ?Seat {
        return self.target(.off);
    }
    // Offer the exact same seat for a prompt, a touch and the E key.
    pub fn target(self: *const State, step: @import("lesson.zig").Step) ?Seat {
        var best: f32 = math.inf(f32);
        var nearest: ?Seat = null;
        for (freeSeats) |seat| {
            if (step == .entrance and seat.mode != .gift) continue;
            if (step == .table and seat.mode != .online) continue;
            const gap = distance2(self.pos, seat.pos);
            if (gap < seat.reach * seat.reach and gap < best) {
                nearest = seat;
                best = gap;
            }
        }
        return nearest;
    }
    pub fn back(self: *State) void {
        self.mode = switch (self.mode) {
            .floor => .menu,
            .menu => .floor,
            .stool, .sitting, .rising, .online, .lan, .gift => .rising,
            .entry => .online,
        };
    }
    fn interact(self: *State, seat: Seat) void {
        self.gesture = .idle;
        self.stride = 0;
        self.seat = if (seat.mode == .gift) null else seat;
        self.mode = .sitting;
        r.sound(0, 0.43);
    }
};

// The walker has a shoulder radius. Each stool has its own circular
// footprint, leaving both corners of every table accessible.
pub fn clear(p: d.V) bool {
    const x = p[0];
    const z = p[2];
    if (x < -14.85 or x > 9.11 or z < -9.23 or z > 15.93) return false;
    if (x < -4.02 and z > 10.70) return false; // gallery and casks
    for (0..layout.stools.len) |i| if (distance2(p, layout.highStool(i).p) < 1.14 * 1.14) return false;
    if (distance2(p, layout.barSeat.p) < 1.14 * 1.14) return false;
    for (desks) |desk| {
        const delta = @abs(p - desk.stage.p);
        if (delta[0] < tableRadius + 0.43 and delta[2] < tableRadius + 0.43) return false;
        for (desk.chairs()) |seat| if (distance2(p, seat.pos) < 1.05 * 1.05) return false;
    }
    for (layout.suppers) |t| {
        if (distance2(p, t.p) < 2.12 * 2.12) return false;
        for (r.sides) |side| if (distance2(p, layout.supperSeat(t, side).p) < 1.24 * 1.24) return false;
    }
    return true;
}

pub fn movement(in: d.Input) d.V {
    if (in.stickHeld == 0 or in.cancel != 0) return d.zero;
    const delta = v(in.stickX - in.stickStartX, 0, in.stickY - in.stickStartY);
    const length = @sqrt(d.dot(delta, delta));
    return if (length < 7) d.zero else delta * d.s(1 / @max(length, 64));
}

fn walk(self: *State, in: d.Input) void {
    const dt = in.dt;
    if (in.touch != 0 and in.pressed != 0) {
        self.gesture = .pressed;
        self.x = in.pressX;
        self.y = in.pressY;
    }
    if (self.gesture == .pressed and (@abs(in.x - self.x) > 7 or @abs(in.y - self.y) > 7)) self.gesture = .look;
    if (self.gesture == .look and in.cancel == 0) {
        self.yaw += (in.x - self.x) * 0.005;
        self.pitch = math.clamp(self.pitch + (in.y - self.y) * 0.004, -0.69, 0.92);
        self.x = in.x;
        self.y = in.y;
    }
    if (in.cancel != 0 or in.down == 0) self.gesture = .idle;
    const stick = movement(in);
    // Relative motion is a distance since the last frame, not a velocity.
    self.yaw += in.turn * dt * 2.26 + in.lookX * 0.0032;
    self.pitch = math.clamp(self.pitch - in.lift * dt * 1.45 + in.lookY * 0.0032, -0.69, 0.92);
    const dx = d.fl((in.keys >> 9) & 1) - d.fl((in.keys >> 7) & 1) + stick[0];
    const dz = d.fl((in.keys >> 8) & 1) - d.fl((in.keys >> 6) & 1) + stick[2];
    const vel = v(dx * @cos(self.yaw) - dz * @sin(self.yaw), 0, dx * @sin(self.yaw) + dz * @cos(self.yaw));
    const speed = @sqrt(d.dot(vel, vel));
    if (dt <= 0) return;
    const start = self.pos;
    const fullStep = dt * 6.35;
    const step = vel * d.s(fullStep / @max(1, speed));
    inline for (.{ 0, 2 }) |i| {
        var next = self.pos;
        next[i] += step[i];
        if (clear(next)) self.pos = next;
    }
    // Sound follows actual distance. Sliding along a wall retains only the
    // unobstructed component, while a blocked step just eases out the sway.
    const distance = @sqrt(distance2(start, self.pos));
    self.stride += (@min(distance / fullStep, 1) - self.stride) * (1 - @exp(-dt * 10));
    const phase = self.gait;
    self.gait += distance * (10.8 / 6.35);
    if (@floor(phase / d.pi) != @floor(self.gait / d.pi)) r.sound(16, 0.24);
}

pub fn tick(g: *r.Game, in: d.Input) void {
    const self = &g.inn;
    const press = in.pressed != 0;
    self.reply = @max(0, self.reply - in.dt);
    const use = in.keys & 18 != 0;
    const atTable = self.mode == .online or self.mode == .lan or self.mode == .entry;
    if (press and atTable and ui.closeTable.hot(in)) {
        self.back();
        return;
    }
    switch (self.mode) {
        .menu => {
            if (use or (press and ui.resumeWalk.hot(in))) self.mode = .floor;
            if (press and in.touch == 0 and ui.quit.hot(in)) d.scene.out.quit = 1;
        },
        .floor => {
            if (press and in.touch != 0 and ui.pause.hot(in)) {
                self.gesture = .idle;
                self.mode = .menu;
                return;
            }
            if (use or (press and in.touch != 0 and ui.interact.hot(in))) {
                if (self.target(g.lesson.step)) |seat| return self.interact(seat);
            }
            walk(self, in);
        },
        .sitting, .rising => {
            const down = self.mode == .sitting;
            self.sit = d.clamp(self.sit + (if (down) in.dt else -in.dt) / 0.63);
            if ((down and self.sit == 1) or (!down and self.sit == 0)) {
                self.mode = if (!down) .floor else if (self.seat) |seat| seat.mode else .gift;
                if (self.mode == .gift) self.profile = .{ .status = .query };
                if (!down) self.seat = null;
                r.sound(15, 0.34);
            }
        },
        .stool, .gift => {
            if (press and ui.stand.hot(in)) {
                self.mode = .rising;
            } else if (self.mode == .gift and (use or (press and ui.checkIn.hot(in)))) {
                if (self.profile.canClaim()) {
                    self.profile.status = .claim;
                    self.reply = 1;
                    r.sound(0, 0.39);
                } else if (self.profile.status == .unavailable) self.profile.status = .query;
            }
        },
        .entry => {
            if (!press or !ui.confirmRanked.hot(in) or self.profile.loading()) return;
            self.mode = .online;
            self.ranked = true;
            g.net = .{ .offer = if (self.profile.canQueue()) self.profile.offer else 0 };
            g.role = 0;
            g.reset(g.nextTable);
        },
        .online, .lan => {
            if (press and ui.layout.hot(in)) {
                g.nextTable = 1 - g.nextTable;
                return;
            }
            if (self.mode == .online) {
                if (press and ui.join.hot(in)) {
                    self.mode = .entry;
                    self.profile = .{ .status = .query };
                } else if (press and ui.host.hot(in)) {
                    self.ranked = false;
                    g.net = .{};
                    g.role = 0;
                    g.reset(g.nextTable);
                }
                return;
            }
            if (press and g.net.foundCount > 4 and ui.page.hot(in)) {
                g.net.offset = if (g.net.offset + 4 < g.net.foundCount) g.net.offset + 4 else 0;
                return;
            }
            if (press) for (g.net.visibleTables(), 0..) |code, i| {
                if (ui.found(i).hot(in)) {
                    g.net.selected = code;
                    g.joining = true;
                    g.enter(.choose);
                    return;
                }
            };
            g.joining = press and ui.join.hot(in);
            if (g.joining or (press and ui.host.hot(in))) {
                g.enter(.choose);
                r.sound(0, 0.54);
            }
        },
    }
}
