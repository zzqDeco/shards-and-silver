const d = @import("draw.zig");
const r = @import("rules.zig");
const net = @import("online.zig");
const effects = @import("effects.zig");
var game = r.Game{};

export fn game_update(input: *const d.Input, frame: *d.Frame) void {
    // Pick against the image on screen before advancing the camera.
    d.out = frame;
    r.tracing = input.tour != 0;
    net.update(&game, input.*);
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
    frame.eyeX = d.eye[0];
    frame.eyeY = d.eye[1];
    frame.eyeZ = d.eye[2];
    frame.dropped = @intFromBool(game.drop > 0 and game.lost == 0);
    frame.canShoot = @intFromBool(game.phase == .aim and game.player == game.localPlayer() and !game.help);
    if (game.phase == .aim or game.phase == .rolling) {
        const body = d.rigid(game.bodies[game.player].pose);
        const target = r.origin(&game) + body.at(d.v(0, 0.1, 0));
        const point = d.project(target);
        frame.pawnX = point.x;
        frame.pawnY = point.y;
        frame.pawnR = d.project(target + d.right * d.s(r.radius)).x - point.x;
    }
}
