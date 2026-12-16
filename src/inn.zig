// The room is local. Online matchmaking starts after the walk to the first table.
const d = @import("draw.zig");
const r = @import("rules.zig");
const ui = @import("ui.zig");
const math = @import("std").math;
const v = d.v;

pub const Mode = enum { floor, sitting, stool, talking, gift, rising, online, lan, entry, menu };
pub const entrance = v(7.68, 2.75, 13.60);
// Match staging stays in its existing coordinate system, independent of
// where the player sat down to choose a game in the lobby.
pub const onlineYaw = d.pi / 2;
const onlineScale = 0.435;
pub const onlineTable = d.tr(1.52, @import("layout.zig").floor * (1 - onlineScale), 11.70).yaw(onlineYaw).scale(onlineScale);
const layout = @import("layout.zig");
const barStop = v(8.53, 2.75, 9.15);
const tableScale = 0.36;
const tableRadius = layout.halfW * tableScale;
const stoolOffset = tableRadius + 0.9;
pub const Seat = struct {
    mode: Mode,
    pos: d.V,
    yaw: f32,
};
const Desk = struct {
    mode: Mode,
    stage: d.T,

    fn init(mode: Mode, x: f32, z: f32) Desk {
        // The tabletop is a scale model of the arena. The legs and stools
        // stay at human height so the two surfaces meet the seated eye.
        const height = 0.84;
        var t = d.tr(x, layout.floor * (1 - height), z).scale(tableScale);
        t.y = d.Y * d.s(height);
        return .{ .mode = mode, .stage = t };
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
pub const desks = [_]Desk{ .init(.online, 1.52, 10.58), .init(.lan, 0.05, -0.40) };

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
    stick: d.V = d.zero,
    gesture: enum { idle, move, tap, look } = .idle,
    x: f32 = 0,
    y: f32 = 0,
    ranked: bool = false,
    profile: @import("rank.zig").Profile = .{},

    pub fn atBar() State {
        return .{ .mode = .stool, .sit = 1, .pos = barStop, .yaw = 1.33 };
    }
    pub fn nearby(self: *const State) ?Seat {
        if (distance2(self.pos, barStop) < 3.21) return .{ .mode = .stool, .pos = layout.barSeat.p, .yaw = 1.33 };
        var best: f32 = 1.85 * 1.85;
        var nearest: ?Seat = null;
        for (desks) |desk| for (desk.chairs()) |seat| {
            const gap = distance2(self.pos, seat.pos);
            if (gap < best) {
                nearest = seat;
                best = gap;
            }
        };
        return nearest;
    }
    pub fn back(self: *State) void {
        self.mode = switch (self.mode) {
            .floor => .menu,
            .menu => .floor,
            .stool, .sitting, .rising, .online, .lan => .rising,
            .talking => .stool,
            .gift => .talking,
            .entry => .online,
        };
    }
    fn interact(self: *State, seat: Seat) void {
        self.gesture = .idle;
        self.stick = d.zero;
        self.stride = 0;
        self.seat = if (seat.mode == .stool) null else seat;
        self.mode = .sitting;
        r.sound(0, 0.43);
    }
};

// The walker has a shoulder radius. Each stool has its own circular
// footprint, leaving both corners of every table accessible.
pub fn clear(p: d.V) bool {
    const x = p[0];
    const z = p[2];
    if (x < -9.14 or x > 9.11 or z < -9.23 or z > 15.93) return false;
    if (x < -4.02 and z > 10.70) return false; // gallery and casks
    if (distance2(p, layout.barSeat.p) < 1.14 * 1.14) return false;
    for (desks) |desk| {
        const delta = @abs(p - desk.stage.p);
        if (delta[0] < tableRadius + 0.43 and delta[2] < tableRadius + 0.43) return false;
        for (desk.chairs()) |seat| if (distance2(p, seat.pos) < 1.05 * 1.05) return false;
    }
    for (layout.suppers) |t| {
        if (distance2(p, t.p) < 2.12 * 2.12) return false;
        for (r.sides) |side| if (distance2(p, t.move(0.18 * side, 0, 2.317 * side).p) < 1.24 * 1.24) return false;
    }
    return true;
}

fn walk(self: *State, in: d.Input) void {
    const dt = in.dt;
    if (in.touch != 0 and in.pressed != 0) {
        self.gesture = if (in.pressX < 278 and in.pressY > 404) .move else .tap;
        self.x = in.pressX;
        self.y = in.pressY;
    }
    if (self.gesture == .tap) {
        if (@abs(in.x - self.x) > 7 or @abs(in.y - self.y) > 7) {
            self.gesture = .look;
        } else if (in.released != 0 and in.cancel == 0) {
            if (self.nearby()) |seat| return self.interact(seat);
        }
    }
    if (in.cancel != 0 or in.down == 0) {
        self.gesture = .idle;
        self.stick = d.zero;
    }
    switch (self.gesture) {
        .idle, .tap => {},
        .move => {
            const delta = v(in.x - self.x, 0, in.y - self.y);
            const length = @sqrt(d.dot(delta, delta));
            self.stick = if (length < 7) d.zero else delta * d.s(1 / @max(length, 64));
        },
        .look => {
            self.yaw += (self.x - in.x) * 0.005;
            self.pitch = math.clamp(self.pitch + (self.y - in.y) * 0.004, -0.69, 0.92);
            self.x = in.x;
            self.y = in.y;
        },
    }
    // Relative motion is a distance since the last frame, not a velocity.
    self.yaw += in.turn * dt * 2.26 + in.lookX * 0.0032;
    self.pitch = math.clamp(self.pitch - in.lift * dt * 1.45 + in.lookY * 0.0032, -0.69, 0.92);
    const dx = d.fl((in.keys >> 9) & 1) - d.fl((in.keys >> 7) & 1) + self.stick[0];
    const dz = d.fl((in.keys >> 8) & 1) - d.fl((in.keys >> 6) & 1) + self.stick[2];
    const vel = v(dx * @cos(self.yaw) - dz * @sin(self.yaw), 0, dx * @sin(self.yaw) + dz * @cos(self.yaw));
    const speed = @sqrt(d.dot(vel, vel));
    const step = vel * d.s(dt * 6.35 / @max(1, speed));
    inline for (.{ 0, 2 }) |i| {
        var next = self.pos;
        next[i] += step[i];
        if (clear(next)) self.pos = next;
    }
    self.stride += (@min(speed, 1) - self.stride) * d.clamp(dt * 10);
    const phase = self.gait;
    self.gait += dt * self.stride * 10.8;
    if (@floor(phase / d.pi) != @floor(self.gait / d.pi)) r.sound(16, 0.24);
}

pub fn tick(g: *r.Game, in: d.Input) void {
    const self = &g.inn;
    const press = in.pressed != 0;
    self.reply = @max(0, self.reply - in.dt);
    const use = in.keys & 18 != 0;
    const atTable = self.mode == .online or self.mode == .lan or self.mode == .entry;
    if (press and self.mode != .floor and self.mode != .menu and (ui.back.hot(in) or (atTable and ui.closeTable.hot(in)))) {
        self.back();
        return;
    }
    switch (self.mode) {
        .menu => {
            if (use or (press and ui.resumeWalk.hot(in))) self.mode = .floor;
            if (press and ui.quit.hot(in)) d.scene.out.quit = 1;
        },
        .floor => {
            if (use) {
                if (self.nearby()) |seat| return self.interact(seat);
            }
            walk(self, in);
        },
        .sitting, .rising => {
            const down = self.mode == .sitting;
            self.sit = d.clamp(self.sit + (if (down) in.dt else -in.dt) / 0.63);
            if (self.sit == 1 or self.sit == 0) {
                self.mode = if (!down) .floor else if (self.seat) |seat| seat.mode else .stool;
                if (!down) self.seat = null;
                r.sound(15, 0.34);
            }
        },
        .stool, .talking, .gift => {
            if (press and ui.stand.hot(in)) {
                self.mode = .rising;
                return;
            }
            if (use or (press and ui.chat.hot(in))) {
                if (self.mode == .gift) {
                    if (self.profile.loading()) return;
                    if (self.profile.canClaim()) {
                        self.profile.status = .claim;
                        return;
                    }
                }
                self.reply = 1;
                self.mode = switch (self.mode) {
                    .stool => .talking,
                    .talking => blk: {
                        self.profile = .{ .status = .query };
                        break :blk .gift;
                    },
                    else => .talking,
                };
                r.sound(0, 0.39);
            }
        },
        .entry => {
            if (self.profile.status == .signin) {
                if (!press or !ui.join.hot(in)) return;
            } else {
                if (press and ui.join.hot(in)) self.mode = .online;
                if (!press or !ui.host.hot(in) or self.profile.loading()) return;
            }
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
