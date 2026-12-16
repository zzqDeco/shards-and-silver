// Exercise the actual door update against a synchronous native acknowledgement.
// A true result tells game_update to draw login controls over that very frame.
const std = @import("std");
const expect = std.testing.expect;
const login = @import("login.zig");
const d = @import("draw.zig");
const r = @import("rules.zig");

var status: login.Status = .ready;
var after_receipt: login.Status = .ready;

export fn account_status() login.Status {
    return status;
}
export fn account_signed_in() c_int {
    return @intFromBool(status == .ready);
}
export fn account_acknowledge() void {
    status = if (status == .receipt) after_receipt else .ready;
}
export fn account_focus() c_int {
    return -1;
}
export fn account_select(_: c_int) void {
    unreachable;
}
export fn account_submit() void {
    unreachable;
}
export fn account_page(_: c_int) void {
    unreachable;
}
export fn account_restore() void {
    unreachable;
}
export fn account_logout() void {
    unreachable;
}

fn tap(y: f32) d.Input {
    var input = std.mem.zeroes(d.Input);
    input.touch = 1;
    input.pressed = 1;
    input.pressX = 975;
    input.pressY = y;
    return input;
}

test "continue enters without recreating account fields for a frame" {
    var g = r.Game{};
    for ([_]login.Status{ .session_only, .save_failed }) |notice| {
        var door = login.Door{};
        status = notice;
        try expect(door.waiting(&g, tap(300)));
        try expect(!door.waiting(&g, tap(562)));
        try expect(!door.locked);
    }
}

test "confirming a recovery code keeps the door closed only for a pending notice" {
    var g = r.Game{};
    for ([_]login.Status{ .ready, .session_only, .save_failed }) |result| {
        var door = login.Door{};
        status = .receipt;
        after_receipt = result;
        try expect(door.waiting(&g, tap(605)) == (result != .ready));
        try expect(door.locked == (result != .ready));
        if (door.locked) try expect(!door.waiting(&g, tap(562)));
    }
}
