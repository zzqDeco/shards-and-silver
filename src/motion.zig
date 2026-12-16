// Online guests render between adjacent authoritative samples. Three samples
// keep the previous segment available when two updates arrive in one frame.
const std = @import("std");
const d = @import("draw.zig");
const r = @import("rules.zig");

const Frame = struct {
    time: f32,
    poses: [r.bodyCount]d.Pose,
    velocity: d.V,
    focus: d.V,
    hit: f32,

    pub fn restore(self: *const Frame, g: *r.Game) void {
        g.time = self.time;
        g.velocity = self.velocity;
        g.focus = self.focus;
        g.hit = self.hit;
        for (&g.bodies, self.poses) |*b, pose| b.pose = pose;
    }
};

fn rotation(p: d.Pose) @Vector(4, f32) {
    return .{ p.qx, p.qy, p.qz, p.qw };
}

fn between(a: d.Pose, b: d.Pose, t: f32) d.Pose {
    var out = b;
    const pos = d.mix(a.pos(), b.pos(), t);
    out.x = pos[0];
    out.y = pos[1];
    out.z = pos[2];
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
    frames: [3]Frame = undefined,
    count: usize = 0,
    cursor: f32 = 0,

    pub fn record(self: *Playback, g: *const r.Game, poses: *const [r.bodyCount]d.Pose) void {
        if (self.count > 0) {
            const gap = g.time - self.frames[self.count - 1].time;
            // Don't replay a connection stall as a slow slide through props.
            if (gap <= 0 or gap > 0.16) self.count = 0;
        }
        if (self.count == self.frames.len) {
            self.frames[0] = self.frames[1];
            self.frames[1] = self.frames[2];
            self.count -= 1;
        }
        if (self.count == 0) self.cursor = g.time;
        self.frames[self.count] = .{ .time = g.time, .poses = poses.*, .velocity = g.velocity, .focus = g.focus, .hit = g.hit };
        self.count += 1;
    }

    // Keep visibility, hits, shot acceptance and scores on the live timeline.
    // The board and tracking camera share one clock only during drawing.
    pub fn present(self: *Playback, g: *r.Game, dt: f32) ?*const Frame {
        if (g.phase != .rolling or g.net.paused) self.count = 0;
        if (self.count < 2) return null;
        const latest = &self.frames[self.count - 1];
        self.cursor = std.math.clamp(self.cursor + dt, self.frames[0].time, latest.time);
        if (self.cursor >= latest.time) return null;
        const i: usize = if (self.cursor < self.frames[1].time) 0 else 1;
        const a = &self.frames[i];
        const b = &self.frames[i + 1];
        const t = (self.cursor - a.time) / (b.time - a.time);
        g.time = self.cursor;
        g.velocity = d.mix(a.velocity, b.velocity, t);
        g.hit = a.hit + (b.hit - a.hit) * t;
        g.focus = if (a.hit == 0) b.focus else if (b.hit == 0) a.focus else d.mix(a.focus, b.focus, t);
        for (&g.bodies, a.poses, b.poses) |*body, from, to| {
            if (body.alive) body.pose = between(from, to, t);
        }
        return latest;
    }
};

fn sample(g: *r.Game, time: f32, x: f32) void {
    const pose = d.Pose{ .x = x, .y = 0.1, .z = 0, .qx = 0, .qy = 0, .qz = 0, .qw = 1, .speed = 1 };
    g.time = time;
    g.velocity = d.X * d.s(x);
    for (&g.bodies) |*b| b.* = .{ .id = 0, .kind = .crest, .dim = d.X, .pose = pose };
    const poses: [r.bodyCount]d.Pose = @splat(pose);
    g.net.motion.record(g, &poses);
}

test "ranked motion and camera advance between 20 Hz samples, without changing the last server pose" {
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
                const latest = g.net.motion.present(&g, dt);
                const shown = g.bodies[0].pose.x;
                try expect(shown > prior and shown <= x and shown - prior < 0.14);
                try expect(@abs(shown - g.velocity[0]) < 0.0001);
                prior = shown;
                if (latest) |end| end.restore(&g);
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
        const latest = g.net.motion.present(&g, 0.025);
        try expect(@abs(g.bodies[1].pose.x - x) < 0.0001);
        if (latest) |end| end.restore(&g);
    }
    sample(&g, 0.4, 8);
    try expect(g.net.motion.present(&g, 0.01) == null);
    sample(&g, 0.45, 9);
    g.net.paused = true;
    try expect(g.net.motion.present(&g, 0.01) == null);
    g.net.paused = false;
    sample(&g, 0.5, 10);
    try expect(g.net.motion.present(&g, 0.01) == null);
    g.phase = .aim;
    try expect(g.net.motion.present(&g, 0.01) == null and g.net.motion.count == 0);
}

test "the same orientation with the opposite quaternion sign stays still" {
    const a = d.Pose{ .x = 0, .y = 0, .z = 0, .qx = 0, .qy = 1, .qz = 0, .qw = 0, .speed = 0 };
    var b = a;
    b.qy = -1;
    try std.testing.expect(@abs(between(a, b, 0.5).qy) == 1);
}
