// Use the final room-space camera, including seat rotation and shot tracking.
// Clips are immutable embedded mono PCM. No asset I/O on the render/audio thread.
const l = @import("layout.zig");
const d = @import("draw.zig");
const hearth = @embedFile("sound/hearth.pcm");
const patrons = @embedFile("sound/patrons.pcm");
const source = [_]d.V{
    l.firePoint,
    l.snug.move(0, 1.56, 0).p,
    l.bar.move(l.stools[3], l.floor + 3.74, 2.1).p,
    l.rearGuests.move(1.296, 3.74, 0).p,
    l.bar.move(l.stools[0], l.floor + 3.74, 2.1).p,
};
// Use different stretches of the field recording for the occupied groups.
// Non-matching durations keep the peaks and gaps from lining up each lap.
const cuts = [_]usize{ 0, 235733, 487331, 735367, patrons.len / 2 };
extern fn sound_source(id: c_int, samples: [*]const u8, frames: c_int, gain: f32, pan: f32, clarity: f32) void;
extern fn sound_door(open: f32) void;

fn vector(a: [4]f32) d.V {
    return d.v(a[0], a[1], a[2]);
}

const Position = struct { near: f32, pan: f32, clarity: f32 };
fn locate(cam: *const d.Camera, p: d.V, radius: f32, open: f32) Position {
    const offset = p - vector(cam.eye);
    const direction = d.norm(offset);
    const near = 1 / @sqrt(1 + d.dot(offset, offset) / (radius * radius));
    const front = d.dot(direction, vector(cam.front));
    return .{
        .near = near,
        .pan = d.dot(direction, vector(cam.right)),
        .clarity = (0.08 + 0.92 * open) * (0.43 + near * 0.57) * (0.63 + 0.37 * front),
    };
}

// On the game thread, the lesson follows the final listener update.
var current: ?d.Camera = null;
pub export fn sound_listener(cam: *const d.Camera, open: f32, focus: f32) void {
    current = cam.*;
    sound_door(open);
    for (source, 0..) |p, i| {
        const fire = i == 0;
        const pos = locate(cam, p, if (fire) 7.9 else 6.4, open);
        const dry: f32 = if (fire) 0.142 else 0.102;
        const gain = dry * pos.near * (0.053 + open * 0.947) * (1 - focus * (if (fire) @as(f32, 0.51) else 0.76));
        const clip: []const u8 = if (fire) hearth else patrons[2 * cuts[i - 1] .. 2 * cuts[i]];
        sound_source(@intCast(i), clip.ptr, @intCast(clip.len / 2), gain, pos.pan, pos.clarity);
    }
}

pub const Cue = enum(c_int) { stop, pour, slide, laugh, reply };
extern fn sound_story_position(id: Cue, gain: f32, pan: f32, clarity: f32) void;
extern fn sound_story_start(id: Cue, seconds: f32, samples: ?[*]const u8, frames: c_int) void;

pub fn track(id: Cue, p: d.V, gain: f32) void {
    const cam = current orelse return;
    const pos = locate(&cam, p, if (id == .pour or id == .slide) 4.1 else 7.8, 1);
    sound_story_position(id, gain * pos.near, pos.pan, pos.clarity);
}

pub export fn sound_story(id: Cue, x: f32, y: f32, z: f32, gain: f32, seconds: f32) void {
    if (id != .stop) track(id, d.v(x, y, z), gain);
    // Two discrete laughs in the patrons recording. Preserve the original
    // pitch and cadence and stop before the next conversation.
    const clip: []const u8 = switch (id) {
        .laugh => patrons[2 * 656000 .. 2 * 684000],
        .reply => patrons[2 * 705600 .. 2 * 719200],
        else => &.{},
    };
    const duration: f32 = switch (id) {
        .stop => 0,
        .pour => if (seconds > 0) seconds else 1.4,
        .slide => if (seconds > 0) seconds else 0.52,
        .laugh, .reply => if (seconds > 0) @min(seconds, d.fl(clip.len) / 32000) else d.fl(clip.len) / 32000,
    };
    sound_story_start(id, duration, if (clip.len == 0) null else clip.ptr, @intCast(clip.len / 2));
}
