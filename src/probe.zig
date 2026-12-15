// Entry point linked instead of game.zig only into the capture client.
const d = @import("draw.zig");
const net = @import("online.zig");
const core = @import("game.zig");
pub var replay = false;
const r = @import("rules.zig");
const Probe = @import("observation.zig").Probe;
export fn enable_replay() void {
    replay = true;
}
export fn observe(frame: *Probe, camera: *const d.Camera) void {
    const game = &core.game;
    frame.capture = @backingInt(net.mode);
    frame.state = @backingInt(game.phase);
    frame.round = @intCast(game.round);
    frame.player = @intCast(game.player);
    frame.shots = @intCast(game.totalShots);
    frame.power = game.power;
    frame.topView = @intFromBool(game.controls.top);
    frame.contact = @intCast(game.contactCount);
    frame.eyeX = camera.eye[0];
    frame.eyeY = camera.eye[1];
    frame.eyeZ = camera.eye[2];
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
