// A second game owns the local practice gestures. Only the lobby is serialized.
// Jolt has one world, which beginMatch reconstructs before the first snapshot.
const r = @import("rules.zig");
const d = @import("draw.zig");
const ui = @import("ui.zig");
const net = @import("online.zig");
const controls = @import("controls.zig");
extern fn physics_clear() void;
pub const Range = struct {
    active: bool = false,
    board: r.Game = .{},

    pub fn start(self: *Range, lobby: *const r.Game) void {
        self.active = true;
        self.board = .{ .training = true, .practiceSeat = lobby.localPlayer(), .table = lobby.table, .inn = lobby.inn, .clock = lobby.clock, .muted = lobby.muted, .language = lobby.language };
        self.board.layout();
        self.board.enter(.setting);
        self.syncRoom(lobby);
    }

    fn syncRoom(self: *Range, lobby: *const r.Game) void {
        const play = &self.board;
        play.net.digits = lobby.net.digits;
        play.net.queue = lobby.net.queue;
        play.net.canStartShort = lobby.role == 1 and lobby.net.canStartShort;
        play.net.connected = lobby.net.connected;
    }

    pub fn update(self: *Range, lobby: *r.Game, in: d.Input) *r.Game {
        if (lobby.phase != .wait) {
            net.update(lobby, in);
            if (lobby.phase != .wait) return lobby;
            // Draw the practice view on the very first waiting frame. A
            // local-only table has no numeric LAN invite to render.
            self.start(lobby);
            return &self.board;
        }
        if (!self.active or self.board.localPlayer() != lobby.localPlayer()) self.start(lobby);
        const play = &self.board;
        const press = in.pressed != 0 and !play.help;
        const exit = !play.help and ((press and ui.back.hot(in)) or (in.keys & 1 != 0 and !controls.cancellable(play, in)));
        const startShort = lobby.role == 1 and press and !play.drag and !play.controls.precision and lobby.net.canStartShort and ui.duo.hot(in);
        var neutral = d.Input{ .dt = in.dt, .x = 0, .y = 0, .keys = 0, .down = 0, .pressed = 0, .released = 0, .cancel = 0 };
        if (play.time > 0) lobby.camera.previousView = play.camera.previousView;
        net.update(lobby, if (exit or startShort) in else neutral);
        if (lobby.phase != .wait) {
            if (lobby.phase == .arrive and play.time > 0) {
                var view = play.camera.previousView;
                if (play.localPlayer() != lobby.localPlayer()) {
                    view.eye = r.boardPoint(lobby, r.stage(play).at(view.eye));
                    view.yaw += r.stageYaw(lobby) - r.stageYaw(play);
                }
                lobby.camera.fromRange = view;
            }
            // The host has already rebuilt the world. Guests use snapshots.
            if (lobby.net.mode == .guest or lobby.phase == .returning) physics_clear();
            self.active = false;
            return lobby;
        }
        if (press and play.phase != .setting and !play.drag and !play.controls.precision and ui.reset.hot(in)) {
            self.start(lobby);
        } else {
            if (startShort) neutral.cancel = 1;
            r.update(play, if (startShort) neutral else in);
        }
        lobby.muted = play.muted;
        self.syncRoom(lobby);
        return play;
    }
};
