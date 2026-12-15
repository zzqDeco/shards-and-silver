const d = @import("draw.zig");
const r = @import("rules.zig");
pub var warmup = @import("warmup.zig").Range{};
const effects = @import("effects.zig");
pub var game = r.Game{};
extern fn sound_room(openness: f32, seated: c_int) void;
extern fn language_chinese() c_int;
extern fn save_language(chinese: c_int) void;

export fn game_update(input: *const d.Input, frame: *d.Frame) void {
    // Pick against the image on screen before advancing the camera.
    d.scene.out = frame;
    if (game.language == null) game.language = if (language_chinese() != 0) .zh else .en;
    const previous = game.language;
    const visible = warmup.update(&game, input.*);
    if (previous != game.language) save_language(@intFromBool(game.locale() == .zh));
    effects.step(visible, input.dt);
    @import("camera.zig").update(visible, frame, input.dt);
    @import("world.zig").draw(visible, input.dt);
    const seated = switch (visible.phase) {
        .wait, .arrive, .setting, .aim, .rolling, .settle, .finish => true,
        else => false,
    };
    sound_room(if (game.phase == .opening) d.ease((game.time - 1.22) / 1.16) else 1, @intFromBool(seated));
    @import("hud.zig").draw(visible, input.*);
    effects.overlay(visible, input.*);
}
