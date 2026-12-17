const r = @import("rules.zig");
const lesson = @import("lesson.zig");
const sound = @import("story_sound.zig");
const listener = @import("listener.zig");
const d = @import("draw.zig");
const std = @import("std");
var starts: [5]u32 = @splat(0);
var pans: [5]f32 = @splat(0);
export fn sound_story_start(id: c_int, seconds: f32, samples: ?[*]const u8, frames: c_int) void {
    starts[@intCast(id)] += 1;
    if (id > 0) std.debug.assert(seconds > 0);
    if (id >= 3) std.debug.assert(samples != null and @as(f32, @floatFromInt(frames)) >= seconds * 16000);
}
export fn sound_story_position(id: c_int, gain: f32, pan: f32, clarity: f32) void {
    std.debug.assert(gain > 0 and clarity > 0 and @abs(pan) <= 1.0001);
    pans[@intCast(id)] = pan;
}
export fn sound_door(_: f32) void {}
export fn sound_source(_: c_int, _: [*]const u8, _: c_int, _: f32, _: f32, _: f32) void {}
fn go(g: *r.Game, step: lesson.Step, t: f32) void {
    const prev = g.lesson;
    g.lesson = .{ .step = step, .time = t };
    sound.cues(g, prev);
}
test "story cues follow the cup, finish the laugh over choices and never catch up skipped lines" {
    const cam = d.Camera{ .eye = .{ 10, 1.95, 9.12, 0 }, .right = .{ 0, 0, 1, 0 }, .front = .{ 1, 0, 0, 0 }, .key = @splat(0), .fill = @splat(0), .up = .{ 0, 1, 0, 0 } };
    listener.sound_listener(&cam, 1, 0);
    var g = r.Game{};
    go(&g, .off, 0);
    go(&g, .bar, 0);
    for (1..100) |i| go(&g, .bar, d.fl(i) / 60);
    const initial = pans[2];
    for (100..450) |i| go(&g, .bar, d.fl(i) / 60);
    try std.testing.expect(pans[2] > initial + 0.15);
    go(&g, .silver, 0);
    go(&g, .duel, 1);
    go(&g, .shards, 5);
    for (0..348) |i| go(&g, .ending, d.fl(i) / 60);
    for (0..180) |i| go(&g, .choice, d.fl(i) / 60);
    go(&g, .off, 0);
    go(&g, .bar, 3);
    go(&g, .off, 0);
    try std.testing.expectEqual([_]u32{ 3, 1, 1, 1, 1 }, starts);
}
