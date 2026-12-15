const d = @import("draw.zig");
const r = @import("rules.zig");
const net = @import("online.zig");
const effects = @import("effects.zig");
pub var game = r.Game{};
extern fn language_chinese() c_int;
extern fn save_language(chinese: c_int) void;
extern fn sound_room(openness: f32, seated: c_int) void;

export fn game_update(input: *const d.Input, frame: *d.Frame) void {
    // Pick against the image on screen before advancing the camera.
    d.scene.out = frame;
    if (game.language == null) game.language = if (language_chinese() != 0) .zh else .en;
    const previous = game.language;
    net.update(&game, input.*);
    if (previous != game.language) save_language(@intFromBool(game.locale() == .zh));
    const seated = switch (game.phase) {
        .wait, .arrive, .setting, .aim, .rolling, .settle, .finish => true,
        else => false,
    };
    sound_room(if (game.phase == .opening) d.ease((game.time - 1.22) / 1.16) else 1, @intFromBool(seated));
    effects.step(&game, input.dt);
    @import("camera.zig").update(&game, frame, input.dt);
    @import("world.zig").draw(&game, input.dt);
    @import("hud.zig").draw(&game, input.*);
    effects.overlay(&game, input.*);
}
