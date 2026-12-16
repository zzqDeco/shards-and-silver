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

pub export fn sound_listener(cam: *const d.Camera, open: f32, focus: f32) void {
    sound_door(open);
    for (source, 0..) |p, i| {
        const offset = p - vector(cam.eye);
        const direction = d.norm(offset);
        const distance2 = d.dot(offset, offset);
        const pan = d.dot(direction, vector(cam.right));
        const front = d.dot(direction, vector(cam.front));
        const fire = i == 0;
        const radius: f32 = if (fire) 7.9 else 6.4;
        const near = 1 / @sqrt(1 + distance2 / (radius * radius));
        const clarity = (0.08 + 0.92 * open) * (0.43 + near * 0.57) * (0.63 + 0.37 * front);
        const dry: f32 = if (fire) 0.142 else 0.102;
        const gain = dry * near * (0.053 + open * 0.947) * (1 - focus * (if (fire) @as(f32, 0.51) else 0.76));
        const clip: []const u8 = if (fire) hearth else patrons[2 * cuts[i - 1] .. 2 * cuts[i]];
        sound_source(@intCast(i), clip.ptr, @intCast(clip.len / 2), gain, pan, clarity);
    }
}
