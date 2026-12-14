export fn game_test() c_int {
    return @import("checks.zig").testMatch();
}
