const checks = @import("checks.zig");
extern fn printf([*:0]const u8, ...) c_int;

fn verify() !void {
    try checks.run();
    try @import("story_test.zig").run();
}

export fn game_test() c_int {
    verify() catch |reason| {
        _ = printf("FAIL %s\n", @errorName(reason).ptr);
        return 1;
    };
    return 0;
}
