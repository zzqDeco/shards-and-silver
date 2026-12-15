// The room is local. Online matchmaking starts after the walk to the first table.
const d = @import("draw.zig");
const r = @import("rules.zig");
const ui = @import("ui.zig");
const math = @import("std").math;
const v = d.v;

pub const Place = enum { counter, online, lan };
pub const Mode = enum { floor, sitting, stool, talking, gift, rising, online, lan, entry };
pub const entrance = v(7.68, 2.75, 13.60);
// The small table faces the aisle. A south-facing chair would back the
// aim camera into the mullions of the front window.
pub const onlineYaw = d.pi / 2;
const onlineScale = 0.435;
pub const onlineTable = d.tr(1.37, @import("layout.zig").floor * (1 - onlineScale), 13.21).yaw(onlineYaw).scale(onlineScale);
const Mark = struct { pos: d.V, yaw: f32 };
const stops = [_]Mark{
    .{ .pos = v(8.53, 2.75, 9.15), .yaw = 1.33 },
    .{ .pos = v(5.26, 2.75, 14.21), .yaw = -1.39 },
    .{ .pos = v(5.85, 2.75, 6.79), .yaw = -1.22 },
};
pub const State = struct {
    mode: Mode = .floor,
    pos: d.V = entrance,
    yaw: f32 = -0.22,
    pitch: f32 = 0.29,
    sit: f32 = 0,
    gait: f32 = 0,
    stride: f32 = 0,
    reply: f32 = 0,
    heading: ?Place = null,
    stick: d.V = d.zero,
    gesture: enum { idle, move, look } = .idle,
    x: f32 = 0,
    y: f32 = 0,
    ranked: bool = false,
    profile: @import("rank.zig").Profile = .{},

    pub fn atBar() State {
        return .{ .mode = .stool, .sit = 1, .pos = stops[0].pos, .yaw = stops[0].yaw };
    }
    pub fn nearby(self: State) ?Place {
        for (stops, 0..) |m, i| {
            const delta = self.pos - m.pos;
            if (d.dot(delta, delta) < 3.21) return @fromBackingInt(@intCast(i));
        }
        return null;
    }
    pub fn back(self: *State) bool {
        if (self.heading != null) {
            self.heading = null;
            return true;
        }
        self.mode = switch (self.mode) {
            .floor => return false,
            .stool, .sitting, .rising => .rising,
            .talking => .stool,
            .gift => .talking,
            .entry => .online,
            .online, .lan => .floor,
        };
        return true;
    }
    fn interact(self: *State, place: Place) void {
        self.heading = null;
        self.gesture = .idle;
        self.stick = d.zero;
        self.stride = 0;
        self.mode = switch (place) {
            .counter => .sitting,
            .online => .online,
            .lan => .lan,
        };
        r.sound(0, 0.43);
    }
};

// The central aisle is clear from the door to the rear booths. Slide along
// chair backs, table edges and the counter rather than crossing their meshes.
fn clear(p: d.V) bool {
    const x = p[0];
    const z = p[2];
    if (x < -9.14 or x > 9.11 or z < -10 or z > 16.75) return false;
    if (x < 4.96 and z > 10.44) return false;
    if (x < 5.48 and z > -0.60 and z < 9.71) return false;
    if (x < -1.64 and z < -0.59) return false;
    if (x > 0 and x < 6.89 and z < -2.27 and z > -9.68) return false;
    return true;
}
fn approach(a: f32, b: f32, t: f32) f32 {
    return a + (@mod(b - a + d.pi, d.tau) - d.pi) * d.clamp(t);
}
fn walk(self: *State, in: d.Input) void {
    const dt = in.dt;
    if (in.pressed != 0) {
        self.heading = null;
        self.gesture = if (in.pressX < 278 and in.pressY > 404) .move else .look;
        self.x = in.pressX;
        self.y = in.pressY;
    }
    if (in.cancel != 0 or in.down == 0) {
        self.gesture = .idle;
        self.stick = d.zero;
    }
    switch (self.gesture) {
        .idle => {},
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
    if (in.keys & 0x3c0 != 0 or in.turn != 0 or in.lift != 0) self.heading = null;
    self.yaw += in.turn * dt * 2.26;
    self.pitch = math.clamp(self.pitch - in.lift * dt * 1.45, -0.69, 0.92);
    const dx = d.fl((in.keys >> 9) & 1) - d.fl((in.keys >> 7) & 1) + self.stick[0];
    const dz = d.fl((in.keys >> 8) & 1) - d.fl((in.keys >> 6) & 1) + self.stick[2];
    var vel = v(dx * @cos(self.yaw) - dz * @sin(self.yaw), 0, dx * @sin(self.yaw) + dz * @cos(self.yaw));
    if (self.heading) |goal| {
        const m = stops[@backingInt(goal)];
        var next = m.pos;
        if (self.pos[2] < -2.27 and self.pos[0] < 0.10)
            next = v(-0.91, 2.75, -1.54)
        else if (self.pos[2] < -2.27 and self.pos[0] < 7.02)
            next = v(7.36, 2.75, self.pos[2])
        else if (@abs(next[2] - self.pos[2]) > 0.48 and self.pos[0] < 5.8) next = v(6.18, 2.75, self.pos[2]) else if (@abs(next[2] - self.pos[2]) > 0.48) next[0] = if (self.pos[2] < -2) 7.37 else 6.42;
        const diff = next - self.pos;
        const dist = @sqrt(d.dot(diff, diff));
        const turn = if (dist < 1.7 and next[0] == m.pos[0]) m.yaw else math.atan2(diff[0], -diff[2]);
        self.yaw = approach(self.yaw, turn, dt * 6.2);
        self.pitch += (0.27 - self.pitch) * d.clamp(dt * 6);
        if (dist <= 0.09 and next[0] == m.pos[0]) {
            if (@abs(approach(self.yaw, turn, 1) - self.yaw) < 0.1) self.interact(goal);
        } else vel = diff * d.s(1 / @max(dist, dt * 6.35));
    }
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
    if (press and self.mode != .floor and ui.back.hot(in)) {
        _ = self.back();
        return;
    }
    switch (self.mode) {
        .floor => {
            if (press) for (0..3) |i| {
                if (ui.go(i).hot(in)) {
                    self.heading = @fromBackingInt(@intCast(i));
                    self.gesture = .idle;
                    self.stick = d.zero;
                    return;
                }
            };
            if (use or (press and ui.use.hot(in))) {
                if (self.nearby()) |target| return self.interact(target);
            }
            walk(self, in);
        },
        .sitting, .rising => {
            const down = self.mode == .sitting;
            self.sit = d.clamp(self.sit + (if (down) in.dt else -in.dt) / 0.63);
            if (self.sit == 1 or self.sit == 0) {
                self.mode = if (down) .stool else .floor;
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
