// Exercise the actual door update against a synchronous native acknowledgement.
// A true result tells game_update to draw login controls over that very frame.
const std = @import("std");
const expect = std.testing.expect;
const login = @import("login.zig");
const d = @import("draw.zig");
const r = @import("rules.zig");

var status: login.Status = .ready;
var after_receipt: login.Status = .ready;
var focused: c_int = -1;
var keyboard_top: f32 = 720;
const FieldState = struct { x: f32 = 0, y: f32 = 0, visible: c_int = 0 };
var fields: [3]FieldState = @splat(.{});

export fn account_field(id: c_int, x: f32, y: f32, _: f32, _: f32, visible: c_int, _: c_int) void {
    if (id >= 0 and id < 3) fields[@intCast(id)] = .{ .x = x, .y = y, .visible = visible };
}
export fn glyph(_: u32) c_int {
    return 1;
}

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
    return focused;
}
export fn account_keyboard_covers(y: f32) c_int {
    return @intFromBool(y > keyboard_top);
}
export fn account_select(i: c_int) void {
    focused = i;
}
export fn account_submit() void {
    unreachable;
}
export fn account_page(_: c_int) void {
    unreachable;
}
var restores: u32 = 0;
export fn relay_configured() c_int {
    return 0;
}
export fn account_restore() void {
    restores += 1;
}
export fn account_logout() void {
    status = .ready;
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

test "compact keyboard keeps its label active and hardware keyboard leaves every field accessible" {
    var g = r.Game{};
    var door = login.Door{};
    status = .name;
    focused = 0;
    keyboard_top = 300;
    defer {
        focused = -1;
        keyboard_top = 720;
    }
    var press = tap(112);
    press.pressX = 580; // the label to the left of the native editor
    try expect(door.waiting(&g, press) and focused == 0);
    press.pressX = 1122;
    try expect(door.waiting(&g, press) and focused == 1);
    press.pressY = 206;
    try expect(door.waiting(&g, press) and focused == -1);
    focused = 0;
    keyboard_top = 600; // shortcuts bar only
    try expect(door.waiting(&g, tap(436)) and focused == 1);
}

test "a manual retry resets the timer without consuming the tavern greeting" {
    var g = r.Game{};
    var door = login.Door{ .attempts = 2, .retry_in = 0.01 };
    status = .retry_restore;
    restores = 0;
    try expect(door.waiting(&g, tap(562)));
    var wait = tap(0);
    wait.pressed = 0;
    wait.dt = 1;
    try expect(door.waiting(&g, wait) and restores == 1);
    try expect(door.waiting(&g, wait) and restores == 2);
    try expect(g.clock == 0 and door.attempts == 1);
    status = .clear_failed;
    try expect(door.waiting(&g, tap(562)) and status == .ready);
}
test "language switch works while a request is pending and disabled form never submits" {
    var g = r.Game{};
    var door = login.Door{};
    const old = g.locale();
    status = .sending;
    var lang = tap(66);
    lang.pressX = 114;
    try expect(door.waiting(&g, lang) and g.locale() != old);
    status = .denied;
    try expect(door.waiting(&g, tap(562)));
}

test "switch account resets retry timer and modal or sending statuses take precedence over compact draw" {
    const vertices = try std.testing.allocator.alloc(d.Vertex, 40000);
    defer std.testing.allocator.free(vertices);
    defer d.scene = .{};
    var frame = d.Frame{ .vertices = vertices.ptr, .count = 0, .split = 0, .camera = undefined, .quit = 0 };
    d.scene.out = &frame;

    var g = r.Game{};
    var door = login.Door{ .attempts = 3, .retry_in = 0.25 };
    status = .retry_restore;
    try expect(door.waiting(&g, tap(650)));
    try expect(door.attempts == 0 and door.retry_in == 2 and status == .ready);

    focused = 0;
    keyboard_top = 300;
    defer {
        focused = -1;
        keyboard_top = 720;
    }
    var touch = std.mem.zeroes(d.Input);
    touch.touch = 1;

    // Editable state uses compact layout when touch keyboard covers bottom field.
    status = .name;
    fields = @splat(.{});
    frame.count = 0;
    door.draw(&g, touch);
    try expect(fields[0].visible == 1 and fields[0].y == 112 and fields[1].visible == 0 and fields[2].visible == 0);

    // Receipt shows both recovery code lines instead of compact field.
    status = .receipt;
    fields = @splat(.{});
    frame.count = 0;
    door.draw(&g, touch);
    try expect(fields[0].visible == 1 and fields[0].y == 391 and fields[1].visible == 1 and fields[1].y == 437 and fields[2].visible == 0);

    // Restore/logout/notice modals hide all native fields even while keyboard reports open.
    for ([_]login.Status{ .restoring, .retry_restore, .clear_failed, .session_only, .save_failed }) |modal| {
        status = modal;
        fields = @splat(.{});
        frame.count = 0;
        door.draw(&g, touch);
        try expect(fields[0].visible == 0 and fields[1].visible == 0 and fields[2].visible == 0);
    }

    // Sending bypasses compact editor so the connecting state matches waiting().
    status = .sending;
    fields = @splat(.{});
    frame.count = 0;
    door.draw(&g, touch);
    try expect(fields[0].visible == 1 and fields[0].y == 330 and fields[1].visible == 1 and fields[1].y == 436);
}
