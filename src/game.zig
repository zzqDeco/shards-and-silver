const d = @import("draw.zig");
const r = @import("rules.zig");
const net = @import("online.zig");
const effects = @import("effects.zig");
var game = r.Game{};
extern fn sound_room(openness: f32) void;

export fn game_update(input: *const d.Input, frame: *d.Frame) void {
    // Pick against the image on screen before advancing the camera.
    d.out = frame;
    r.tracing = input.tour != 0;
    net.update(&game, input.*);
    sound_room(if (game.phase == .opening) d.ease((game.time - 1.22) / 1.16) else 1);
    effects.step(&game, input.dt);
    @import("camera.zig").update(&game, frame, input.dt);
    @import("world.zig").draw(&game);
    @import("hud.zig").draw(&game, input.*);
    effects.overlay(&game, input.*);

    if (!r.tracing) return;
    frame.capture = @backingInt(net.mode);
    frame.state = @backingInt(game.phase);
    frame.round = @intCast(game.round);
    frame.player = @intCast(game.player);
    frame.shots = @intCast(game.totalShots);
    frame.power = game.power;
    frame.topView = @intFromBool(game.controls.top);
    frame.contact = @intCast(game.contactCount);
    frame.eyeX = frame.camera.eye[0];
    frame.eyeY = frame.camera.eye[1];
    frame.eyeZ = frame.camera.eye[2];
    frame.local = @intCast(game.localPlayer());
    frame.duo = @intFromBool(net.canStartDuo);
    frame.live = @intFromBool(net.live);
    frame.placed = @intCast(game.placed);
    frame.canShoot = @intFromBool(net.live and game.phase == .aim and game.player == game.localPlayer() and !game.help);
    if (game.phase == .aim or game.phase == .rolling) {
        const body = d.rigid(game.bodies[game.player].pose);
        const target = body.at(d.v(0, 0.1, 0));
        const point = d.project(target);
        frame.pawnX = point.x;
        frame.pawnY = point.y;
        frame.pawnR = d.project(target + d.right * d.s(r.radius)).x - point.x;
    }
}
