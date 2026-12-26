export const artPixels = @import("collection").pixels;
const d = @import("draw.zig");
const r = @import("rules.zig");
const routing = @import("game_input.zig");
pub var warmup = @import("warmup.zig").Range{};
const effects = @import("effects.zig");
pub var game = r.Game{};
var door = @import("login.zig").Door{};
export fn game_at_door() c_int {
    return @intFromBool(door.locked);
}
extern fn language_chinese() c_int;
extern fn save_language(chinese: c_int) void;

export fn game_background(dt: f32) ?[*:0]const u8 {
    return routing.background(&game, &warmup, door.locked, dt);
}

export fn game_update(input: *const d.Input, frame: *d.Frame) void {
    // Pick against the image on screen before advancing the camera.
    d.scene.out = frame;
    if (game.language == null) game.language = if (language_chinese() != 0) .zh else .en;
    const previous = game.language;
    const at_door = door.locked;
    const outside = door.waiting(&game, input.*);
    if (at_door and !outside) @import("online.zig").resumeSignedIn(&game);
    if (input.touch != 0 and input.pressed != 0) {
        // A new menu owner may bypass the normal gesture handlers.
        if (game.phase == .welcome) game.inn.gesture = .idle;
        if (game.phase == .wait) warmup.board.controls.orbit = false;
    }
    const visible = if (outside) &game else warmup.update(&game, input.*);
    frame.failure = game.failure orelse visible.failure;
    if (frame.failure != null) return;
    if (previous != game.language) save_language(@intFromBool(game.locale() == .zh));
    const walking = routing.walking(visible, outside) and frame.quit == 0;
    frame.mouseLook = @intFromBool(input.touch == 0 and walking);
    frame.walkTouch = @intFromBool(input.touch != 0 and walking);
    frame.menuMask = routing.menuMask(&game, &warmup.board, door.locked);
    const shown = visible.net.motion.present(visible, input.dt);
    defer if (shown) |sample| sample.restore(visible);
    const dt = if (shown) |sample| sample.elapsed else input.dt;
    if (!visible.riichi()) effects.step(visible, dt, shown);
    @import("camera.zig").update(visible, frame, dt);
    if (outside) {
        // Keep street snow, lamps and sign moving while the greeting waits for entry.
        frame.camera.eye[3] = door.outside_time;
    }
    const art = @import("art.zig");
    art.begin();
    @import("world.zig").draw(visible, dt);
    art.finish(frame);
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
    if (!visible.riichi()) effects.overlay(visible, input.*);
}
