const checks = @import("checks.zig");
extern fn printf([*:0]const u8, ...) c_int;

export fn game_test() c_int {
    checks.run() catch |reason| {
        _ = printf("FAIL %s\n", @errorName(reason).ptr);
        return 1;
    };
    return 0;
}
