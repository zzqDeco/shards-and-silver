const d = @import("draw.zig");
const r = @import("rules.zig");
pub var warmup = @import("warmup.zig").Range{};
const effects = @import("effects.zig");
pub var game = r.Game{};
var door = @import("login.zig").Door{};
export fn game_at_door() c_int {
    return @intFromBool(door.locked);
}
extern fn language_chinese() c_int;
extern fn save_language(chinese: c_int) void;

// A resting thumb must not lock the next button. Keep exclusive ownership
// of actual drags (look, aiming and the precision dial).
export fn game_menu_press(x: f32, y: f32) c_int {
    const ui = @import("ui.zig");
    if (door.locked or game.help or game.phase == .choose or game.phase == .finish or game.phase == .settle) return 1;
    if (game.phase != .welcome) return 0;
    if (game.inn.mode != .floor) return 1;
    return @intFromBool(ui.pause.contains(x, y, true) or (game.inn.nearby() != null and ui.interact.contains(x, y, true)));
}

export fn game_update(input: *const d.Input, frame: *d.Frame) void {
    // Pick against the image on screen before advancing the camera.
    d.scene.out = frame;
    if (game.language == null) game.language = if (language_chinese() != 0) .zh else .en;
    const previous = game.language;
    const at_door = door.locked;
    const outside = door.waiting(&game, input.*);
    if (at_door and !outside) @import("online.zig").resumeSignedIn(&game);
    const visible = if (outside) &game else warmup.update(&game, input.*);
    frame.failure = game.failure orelse visible.failure;
    if (frame.failure != null) return;
    if (previous != game.language) save_language(@intFromBool(game.locale() == .zh));
    const walking = visible.phase == .welcome and visible.inn.mode == .floor and !visible.help and frame.quit == 0;
    frame.mouseLook = @intFromBool(input.touch == 0 and walking);
    frame.walkTouch = @intFromBool(input.touch != 0 and walking);
    const authoritative = visible.net.motion.present(visible, input.dt);
    defer if (authoritative) |latest| latest.restore(visible);
    effects.step(visible, input.dt);
    @import("camera.zig").update(visible, frame, input.dt);
    @import("world.zig").draw(visible, input.dt);
    const focus: f32 = switch (visible.phase) {
        .aim => if (visible.drag or visible.controls.precision) 1 else 0.88,
        .rolling => 1,
        .wait, .arrive, .setting, .settle, .finish => 0.62,
        .welcome => if (visible.inn.mode == .gift) 0.52 else 0,
        else => 0,
    };
    const open = if (game.phase == .opening) d.ease((game.time - 1.22) / 1.16) else 1;
    @import("listener.zig").sound_listener(&frame.camera, open, focus);
    if (outside) return door.draw(&game, input.*);
    @import("hud.zig").draw(visible, input.*);
    effects.overlay(visible, input.*);
}
