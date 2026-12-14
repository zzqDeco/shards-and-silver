const checks = @import("checks.zig");
export fn game_test() c_int {
    const result = checks.testMatch();
    if (result != 0) return result;
    return checks.stress();
}
