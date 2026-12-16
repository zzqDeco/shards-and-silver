// Entry point linked instead of game.zig only into the capture client.
const d = @import("draw.zig");
const core = @import("game.zig");
pub var replay = false;
const r = @import("rules.zig");
const Probe = @import("observation.zig").Probe;
export fn enable_replay() void {
    replay = true;
}
export fn observe(frame: *Probe, camera: *const d.Camera) void {
    const game = &core.game;
    frame.inn = @backingInt(game.inn.mode);
    frame.rooms = @intCast(game.net.foundCount);
    frame.retry = @intFromBool(game.net.errorHint != null);
    frame.range = if (core.warmup.active) @backingInt(core.warmup.board.phase) else -1;
    frame.capture = @backingInt(game.net.mode);
    frame.state = @backingInt(game.phase);
    frame.round = @intCast(game.round);
    frame.player = @intCast(game.player);
    frame.shots = @intCast(game.totalShots);
    frame.power = game.power;
    frame.precision = @intFromBool(game.controls.precision);
    frame.contact = @intCast(game.contactCount);
    frame.eyeX = camera.eye[0];
    frame.eyeY = camera.eye[1];
    frame.eyeZ = camera.eye[2];
    frame.local = @intCast(game.localPlayer());
    frame.shortRoom = if (game.net.canStartShort) @intCast(game.net.ready) else 0;
    frame.live = @intFromBool(game.net.live);
    frame.placed = @intCast(game.placed);
    frame.canShoot = @intFromBool(game.net.live and game.phase == .aim and game.player == game.localPlayer() and !game.help);
    const view = if (core.warmup.active) &core.warmup.board else game;
    if (view.phase == .aim or view.phase == .rolling) {
        const body = d.rigid(view.bodies[view.player].pose);
        const target = body.at(d.v(0, 0.1, 0));
        const point = d.project(target);
        frame.pawnX = point.x;
        frame.pawnY = point.y;
        frame.pawnR = d.project(target + d.scene.right * d.s(r.radius)).x - point.x;
    }
}
