const r = @import("rules.zig");
const d = @import("draw.zig");
var g = r.Game{};
export fn game_test() c_int {
    return @import("checks.zig").testMatch();
}
export fn game_update(input: *const d.Input, f: *d.Frame) void {
    d.out = f;
    @import("online.zig").update(&g, input.*);
    @import("world.zig").draw(&g, f);
    @import("hud.zig").draw(&g, input.*);
    f.capture = @backingInt(@import("online.zig").mode);
    f.state = @backingInt(g.phase);
    f.round = @intCast(g.round);
    f.player = @intCast(g.player);
    f.shots = @intCast(g.totalShots);
}
