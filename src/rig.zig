// Rigid joints keep the sculpted edges crisp between keyed poses.
const std = @import("std");
const bank = @import("collection");
const d = @import("draw.zig");
const Id = bank.Id;

pub fn compose(parent: d.T, local: d.T) d.T {
    return .{ .p = parent.at(local.p), .x = parent.dir(local.x), .y = parent.dir(local.y), .z = parent.dir(local.z) };
}

pub fn blend(a: d.T, b: d.T, t: f32) d.T {
    const z = d.norm(d.mix(a.z, b.z, t));
    const y = d.norm(d.cross(z, d.mix(a.x, b.x, t)));
    return .{ .p = d.mix(a.p, b.p, t), .x = d.cross(y, z), .y = y, .z = z };
}

fn transform(cols: [4][3]f32) d.T {
    return .{ .x = cols[0], .y = cols[1], .z = cols[2], .p = cols[3] };
}

pub const HandPose = enum { rest, flat, point, grip, cocked, extended, ready };
pub fn pose(bone: Id, state: HandPose) d.T {
    return transform(bank.hand(bone, @backingInt(state)));
}

pub fn motion(track: bank.Track, seconds: f32) d.T {
    const frames = &bank.tracks[@backingInt(track)];
    const tick = @mod(seconds * 8, d.fl(frames.len - 1));
    const i: usize = @intFromFloat(tick);
    return blend(transform(frames[i]), transform(frames[i + 1]), tick - d.fl(i));
}

test "scene character motion stays orthogonal and loops without a seam" {
    for (&bank.tracks, 0..) |*keys, track| {
        const first = transform(keys[0]);
        var animated = false;
        for (0..96) |i| {
            const joint = motion(@fromBackingInt(@intCast(track)), d.fl(i) / 16);
            try std.testing.expectApproxEqAbs(@as(f32, 1), d.dot(d.cross(joint.x, joint.y), joint.z), 0.0001);
            if (d.dot(joint.z - first.z, joint.z - first.z) > 0.000001) animated = true;
        }
        try std.testing.expect(animated);
        for (keys[0], keys[keys.len - 1]) |start, end| {
            for (start, end) |a, b| try std.testing.expectApproxEqAbs(a, b, 0.00001);
        }
    }
}
