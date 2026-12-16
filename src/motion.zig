// One presentation clock for online guests. The network owns shot acceptance,
// scores and the current contact batch, even during drawing.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");
const maxContacts = 8;

const Frame = struct {
    time: f32,
    poses: [r.bodyCount]d.Pose,
    alive: [r.bodyCount]bool,
    velocity: d.V,
    focus: d.V,
    hit: f32,
    drop: f32,
    lost: usize,
    contacts: [maxContacts]d.Hit,
    contactCount: usize,
    dropped: bool,

    fn capture(self: *Frame, g: *const r.Game, poses: *const [r.bodyCount]d.Pose) void {
        self.time = g.time;
        self.poses = poses.*;
        for (&self.alive, g.bodies) |*alive, body| alive.* = body.alive;
        self.velocity = g.velocity;
        self.focus = g.focus;
        self.hit = g.hit;
        self.drop = g.drop;
        self.lost = g.lost;
    }
};

// Contacts belong to the interval since the last drawing. Use this slice in
// the mixer instead of g.contacts, which can span several packets or be empty.
pub const Presentation = struct {
    latest: *const Frame,
    elapsed: f32,
    contacts: []const d.Hit,
    dropped: bool,
    restart: bool,

    pub fn restore(self: Presentation, g: *r.Game) void {
        const live = self.latest;
        g.time = live.time;
        g.velocity = live.velocity;
        g.focus = live.focus;
        g.hit = live.hit;
        g.drop = live.drop;
        g.lost = live.lost;
        for (&g.bodies, live.poses, live.alive) |*body, pose, alive| {
            body.pose = pose;
            body.alive = alive;
        }
    }
};

fn rotation(p: d.Pose) @Vector(4, f32) {
    return .{ p.qx, p.qy, p.qz, p.qw };
}

fn between(a: d.Pose, b: d.Pose, t: f32) d.Pose {
    var out = a;
    inline for (.{ "x", "y", "z", "vx", "vy", "vz", "speed" }) |field| {
        @field(out, field) += (@field(b, field) - @field(a, field)) * t;
    }
    const start = rotation(a);
    const end = rotation(b);
    // q and -q describe the same rotation. Take the short arc.
    const aligned = if (@reduce(.Add, start * end) < 0) -end else end;
    const q = start + (aligned - start) * @as(@Vector(4, f32), @splat(t));
    const length = @sqrt(@reduce(.Add, q * q));
    if (length > 0) {
        out.qx = q[0] / length;
        out.qy = q[1] / length;
        out.qz = q[2] / length;
        out.qw = q[3] / length;
    }
    return out;
}

pub const Playback = struct {
    // About two packets at 18–20 Hz. Compute the rate on packet arrival so
    // the sawtooth between consecutive network ticks cannot modulate it.
    const target = 0.10;
    const capacity = 8;
    frames: [capacity]Frame = undefined,
    due: [capacity * maxContacts]d.Hit = undefined,
    first: usize = 0,
    count: usize = 0,
    cursor: f32 = 0,
    rate: f32 = 1,
    restart: bool = false,

    fn at(self: *Playback, index: usize) *Frame {
        return &self.frames[(self.first + index) % capacity];
    }

    fn discard(self: *Playback) void {
        self.first = (self.first + 1) % capacity;
        self.count -= 1;
    }

    // A final fall can still be queued when the host advances the turn.
    // The new phase shows the final board immediately, including that loss.
    pub fn pendingDrop(self: *Playback) bool {
        for (0..self.count) |i| {
            if (self.at(i).dropped) return true;
        }
        return false;
    }

    pub fn record(self: *Playback, g: *const r.Game, poses: *const [r.bodyCount]d.Pose, contacts: []const d.Hit, dropped: bool) void {
        if (self.count > 0) {
            const last = self.at(self.count - 1);
            const gap = g.time - last.time;
            // Refresh poses but never re-arm effects from the same tick.
            if (gap == 0) return last.capture(g, poses);
            // Tolerate several missing ticks. Don't slowly replay a stall.
            if (gap < 0 or gap > 0.25) self.count = 0;
        }
        if (self.count == capacity) {
            self.discard();
            self.restart = true;
        }
        if (self.count == 0) {
            self.cursor = g.time;
            self.restart = true;
        }
        self.rate = 1 + std.math.clamp((g.time - self.cursor - target) * 2.5, -0.10, 0.08);
        const next = self.at(self.count);
        next.capture(g, poses);
        next.contactCount = @min(contacts.len, next.contacts.len);
        @memcpy(next.contacts[0..next.contactCount], contacts[0..next.contactCount]);
        next.dropped = dropped;
        self.count += 1;
    }

    pub fn present(self: *Playback, g: *r.Game, dt: f32) ?Presentation {
        if (g.phase != .rolling or g.net.paused) self.count = 0;
        if (self.count == 0) return null;
        const latest = self.at(self.count - 1);
        const previous = self.cursor;
        self.cursor = std.math.clamp(previous + dt * self.rate, self.at(0).time, latest.time);

        // Deliver each crossed sample once, including a lone sample on
        // reconnect and every impact when a slow display crosses two ticks.
        var n: usize = 0;
        var dropped = false;
        while (true) {
            const frame = self.at(0);
            @memcpy(self.due[n..][0..frame.contactCount], frame.contacts[0..frame.contactCount]);
            n += frame.contactCount;
            dropped = dropped or frame.dropped;
            frame.contactCount = 0;
            frame.dropped = false;
            if (self.count == 1 or self.at(1).time > self.cursor) break;
            self.discard();
        }

        if (self.count > 1) {
            const a = self.at(0);
            const b = self.at(1);
            const elapsed = self.cursor - a.time;
            const t = elapsed / (b.time - a.time);
            g.time = self.cursor;
            g.velocity = d.mix(a.velocity, b.velocity, t);
            // An impulse or a loss starts on its packet boundary. Until
            // then only decay the previous cue, as the authority does.
            g.hit = @max(0, a.hit - 3 * elapsed);
            g.focus = a.focus;
            g.drop = @max(0, a.drop - elapsed);
            g.lost = a.lost;
            for (&g.bodies, a.alive, a.poses, b.poses) |*body, alive, from, to| {
                body.alive = alive;
                body.pose = if (alive) between(from, to, t) else from;
            }
        }
        defer self.restart = false;
        return .{
            .latest = latest,
            .elapsed = self.cursor - previous,
            .contacts = self.due[0..n],
            .dropped = dropped,
            .restart = self.restart,
        };
    }
};

fn sample(g: *r.Game, time: f32, x: f32) void {
    const pose = d.Pose{ .x = x, .y = 0.1, .z = 0, .qx = 0, .qy = 0, .qz = 0, .qw = 1, .speed = x, .vx = x, .vy = -x, .vz = 2 * x };
    g.time = time;
    g.velocity = d.X * d.s(x);
    for (&g.bodies, 0..) |*b, i| b.* = .{ .id = 0, .kind = .crest, .dim = d.X, .pose = pose, .alive = g.drop <= 0 or i != g.lost };
    const poses: [r.bodyCount]d.Pose = @splat(pose);
    g.net.motion.record(g, &poses, g.contacts[0..g.contactCount], g.drop == 1.35);
}

test "ranked motion, velocity, trail speed and camera advance between 20 Hz samples without changing the server pose" {
    const expect = std.testing.expect;
    for ([_]usize{ 60, 120 }) |hz| {
        var g = r.Game{ .phase = .rolling, .totalShots = 1 };
        sample(&g, 0, 0);
        var prior: f32 = 0;
        const dt = 1 / d.fl(hz);
        for (1..11) |tick| {
            const x = d.fl(tick) * 0.4;
            sample(&g, d.fl(tick) * 0.05, x);
            for (0..hz / 20) |_| {
                const frame = g.net.motion.present(&g, dt).?;
                const p = g.bodies[0].pose;
                try expect(p.x > prior and p.x <= x and p.x - prior < 0.14);
                try expect(@abs(p.x - g.velocity[0]) < 0.0001);
                try expect(p.x == p.vx and -p.x == p.vy and 2 * p.x == p.vz and p.speed == p.x);
                prior = p.x;
                frame.restore(&g);
                try expect(g.bodies[0].pose.x == x and g.totalShots == 1);
            }
        }
        _ = g.net.motion.present(&g, 0.1);
        try expect(g.bodies[0].pose.x == 4);
    }
}

test "a batched bounce follows both segments, pauses and phase changes clear playback" {
    const expect = std.testing.expect;
    var g = r.Game{ .phase = .rolling };
    sample(&g, 0, 0);
    sample(&g, 0.05, 1);
    sample(&g, 0.10, 0);
    for ([_]f32{ 0.5, 1, 0.5, 0 }) |x| {
        const frame = g.net.motion.present(&g, 0.025).?;
        try expect(@abs(g.bodies[1].pose.x - x) < 0.0001);
        frame.restore(&g);
    }
    sample(&g, 0.4, 8);
    try expect(g.net.motion.present(&g, 0.01).?.elapsed == 0 and g.time == 0.4);
    sample(&g, 0.45, 9);
    g.net.paused = true;
    try expect(g.net.motion.present(&g, 0.01) == null);
    g.net.paused = false;
    sample(&g, 0.5, 10);
    try expect(g.net.motion.present(&g, 0.01).?.elapsed == 0 and g.time == 0.5);
    g.phase = .aim;
    try expect(g.net.motion.present(&g, 0.01) == null and g.net.motion.count == 0);
}

test "a batched impact and loss wait for the visible tick, fire once and leave authoritative data intact" {
    const expect = std.testing.expect;
    var g = r.Game{ .phase = .rolling, .lost = 2, .focus = d.Z };
    sample(&g, 0, 0);
    g.hit = 0.9;
    g.focus = d.X;
    g.drop = 1.35;
    g.lost = r.coinStart;
    g.contactCount = 1;
    g.contacts[0] = .{ .speed = 7 };
    sample(&g, 0.05, 1);
    g.hit = 0.75;
    g.drop = 1.30;
    g.contacts[0].speed = 3;
    sample(&g, 0.10, 2);

    const before = g.net.motion.present(&g, 0.025).?;
    try expect(g.bodies[r.coinStart].alive and g.bodies[r.coinStart].pose.x == 0.5);
    try expect(g.hit == 0 and g.focus[2] == 1 and g.drop == 0 and g.lost == 2);
    try expect(before.contacts.len == 0 and !before.dropped and g.net.motion.pendingDrop());
    before.restore(&g);
    try expect(!g.bodies[r.coinStart].alive and g.bodies[r.coinStart].pose.x == 2);
    try expect(g.hit == 0.75 and g.focus[0] == 1 and g.drop == 1.30 and g.lost == r.coinStart);
    try expect(g.time == 0.10 and g.contactCount == 1 and g.contacts[0].speed == 3);

    const impact = g.net.motion.present(&g, 0.025).?;
    try expect(!g.bodies[r.coinStart].alive and g.drop == 1.35 and g.lost == r.coinStart);
    try expect(g.hit == 0.9 and g.focus[0] == 1 and impact.dropped and !g.net.motion.pendingDrop());
    try expect(impact.contacts.len == 1 and impact.contacts[0].speed == 7);
    impact.restore(&g);
    const after = g.net.motion.present(&g, 0.025).?;
    try expect(after.contacts.len == 0 and !after.dropped and g.drop < 1.35);
    after.restore(&g);
    const last = g.net.motion.present(&g, 0.025).?;
    try expect(last.contacts.len == 1 and last.contacts[0].speed == 3 and !last.dropped);
    last.restore(&g);
    sample(&g, 0.10, 2);
    const held = g.net.motion.present(&g, 0.05).?;
    try expect(held.elapsed == 0 and held.contacts.len == 0 and !held.dropped);
}

test "target headroom absorbs a late tick and catches up gently after a 200 ms sample gap" {
    const expect = std.testing.expect;
    var g = r.Game{ .phase = .rolling };
    sample(&g, 0, 0);
    const dt: f32 = 1.0 / 120.0;
    for (1..61) |tick| {
        const time = d.fl(tick) * 0.05;
        sample(&g, time, time);
        // Delay a packet by four display frames, then resume the cadence.
        const draws: usize = switch (tick) {
            35 => 10,
            36 => 2,
            else => 6,
        };
        for (0..draws) |_| {
            const frame = g.net.motion.present(&g, dt).?;
            try expect(frame.elapsed >= dt * 0.899 and frame.elapsed <= dt * 1.081);
            try expect(g.time <= time and time - g.time <= Playback.target + 0.001);
            frame.restore(&g);
        }
    }
    sample(&g, 3.2, 3.2);
    const catchup = g.net.motion.present(&g, dt).?;
    try expect(catchup.elapsed > dt and catchup.elapsed <= dt * 1.081 and g.time < 3.0);
}

test "overflow keeps the newest samples and one draw can consume all their contacts exactly once" {
    const expect = std.testing.expect;
    var g = r.Game{ .phase = .rolling };
    g.contactCount = g.contacts.len;
    for (0..20) |i| {
        g.contacts = @splat(.{ .speed = d.fl(i) });
        sample(&g, d.fl(i) * 0.05, d.fl(i));
    }
    try expect(g.net.motion.count == Playback.capacity);
    const frame = g.net.motion.present(&g, 1).?;
    try expect(frame.contacts.len == Playback.capacity * g.contacts.len);
    try expect(frame.contacts[0].speed == 20 - Playback.capacity);
    try expect(frame.contacts[frame.contacts.len - 1].speed == 19);
    frame.restore(&g);
    try expect(g.net.motion.present(&g, 1).?.contacts.len == 0);
}

test "the same orientation with the opposite quaternion sign stays still" {
    const a = d.Pose{ .x = 0, .y = 0, .z = 0, .qx = 0, .qy = 1, .qz = 0, .qw = 0, .speed = 0 };
    var b = a;
    b.qy = -1;
    try std.testing.expect(@abs(between(a, b, 0.5).qy) == 1);
}
