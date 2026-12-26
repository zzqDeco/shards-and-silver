// Entry point linked instead of game.zig only into the capture client.
const d = @import("draw.zig");
const root = @import("root");
const core = if (@hasDecl(root, "capture")) root.capture else @import("game.zig");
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
    if (game.riichi()) {
        frame.shots = @intCast(game.mahjong.serial);
        frame.round = game.mahjong.hand;
        frame.canShoot = 0;
        return;
    }
    if (view.phase == .aim or view.phase == .rolling) {
        const body = d.rigid(view.bodies[view.player].pose);
        const target = body.at(d.v(0, 0.1, 0));
        const point = d.project(target);
        frame.pawnX = point.x;
        frame.pawnY = point.y;
        frame.pawnR = d.project(target + d.scene.right * d.s(r.radius)).x - point.x;
    }
}

// Public information only. Read each client's own result after the final packet.
export fn east_lan_status(key: *c_int, points: *[4]i32) c_int {
    const g = &core.game;
    if (g.inn.mode != .lan or !g.riichi() or g.net.matchID != 0) return -1;
    if (g.phase == .finish and g.mahjong.phase != 'e') return -1;
    key.* = @intCast(g.tableKey());
    points.* = g.mahjong.scores;
    return @intCast(g.net.connected);
}

// Only the capture binary gets the UI driver. Observe this seat's own
// rendered buttons and supply one SDL click, never a protocol action.
// Return 1 for a hand selection or the public button kind for a decision.
export fn east_click(x: *f32, y: *f32) c_int {
    const g = &core.game;
    if (!g.riichi()) return -1;
    const m = &g.mahjong;
    if (!g.net.live or m.acted or m.recap > 0 or m.choices[0].kind == 0) return 0;
    const gui = @import("riichi_ui.zig");
    const menu = gui.Menu.make(m);
    for (menu.rows[0..menu.count], 0..) |a, i| {
        if (a.kind == 'R') continue;
        // Exercise both passing and calling on LAN without reading other hands.
        if (g.inn.mode == .lan and m.phase == 'r' and m.serial % 2 == 0 and a.kind != 'w' and a.kind != 'x') continue;
        if (a.kind == 'D' and m.selected == null) {
            const n = m.counts[g.localPlayer()];
            for (0..n) |j| {
                const idx = n - 1 - j;
                for (m.choices) |legal| if (legal.kind == 'd' and legal.tile == m.tiles[idx]) {
                    const rect = @import("riichi_tiles.zig").face(m, g.localPlayer(), idx).centre;
                    x.* = rect.x;
                    y.* = rect.y;
                    return 1;
                };
            }
            return 0;
        }
        const rect = menu.area(i);
        x.* = rect.x;
        y.* = rect.y;
        return a.kind;
    }
    return 0;
}
