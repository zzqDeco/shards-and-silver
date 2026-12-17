// A second game owns the local practice gestures. Only the lobby is serialized.
// Jolt has one world, which beginMatch reconstructs before the first snapshot.
const r = @import("rules.zig");
const d = @import("draw.zig");
const ui = @import("ui.zig");
const net = @import("online.zig");
const controls = @import("controls.zig");
const View = @import("journey.zig").View;
extern fn physics_clear() void;

// Keep the last presented view fixed in the inn if matchmaking rotates the board.
pub fn reframe(view: View, oldStage: d.T, oldYaw: f32, target: *const r.Game) View {
    var out = view;
    const newYaw = r.stageYaw(target);
    if (oldYaw != newYaw) {
        out.eye = r.boardPoint(target, oldStage.at(view.eye));
        out.yaw += newYaw - oldYaw;
    }
    return out;
}

fn viewAt(play: *const r.Game, lobby: *const r.Game) View {
    return reframe(play.camera.previousView, r.stage(play), r.stageYaw(play), lobby);
}

pub const Range = struct {
    active: bool = false,
    board: r.Game = .{},

    pub fn start(self: *Range, lobby: *const r.Game) void {
        const from = if (self.active) viewAt(&self.board, lobby) else lobby.camera.fromRange;
        self.active = true;
        self.board = lobby.resetPreserving();
        self.board.training = true;
        self.board.practiceSeat = lobby.localPlayer();
        self.board.table = lobby.table;
        self.board.inn = lobby.inn;
        self.board.layout();
        if (self.board.failure != null) return;
        self.board.enter(.setting);
        if (from) |view| self.board.camera.setupStart = view;
        // The first frame of any phase can already have been rendered at t=0.
        self.board.camera.previousView = self.board.camera.setupStart;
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
        if (lobby.phase != .wait or lobby.riichi()) {
            net.update(lobby, in);
            if (lobby.failure != null or lobby.phase != .wait or lobby.riichi()) return lobby;
            // Draw the practice view on the very first waiting frame. A
            // local-only table has no numeric LAN invite to render.
            self.start(lobby);
            return &self.board;
        }
        if (!self.active or self.board.localPlayer() != lobby.localPlayer()) self.start(lobby);
        const play = &self.board;
        if (play.failure != null) return play;
        const press = in.pressed != 0 and !play.help;
        const exit = !play.help and ((press and ui.back.hot(in)) or (in.keys & 1 != 0 and !controls.cancellable(play, in)));
        const startShort = lobby.role == 1 and press and !play.drag and !play.controls.precision and lobby.net.canStartShort and ui.duo.hot(in);
        var neutral = d.Input{ .dt = in.dt, .x = 0, .y = 0, .keys = 0, .down = 0, .pressed = 0, .released = 0, .cancel = 0 };
        net.update(lobby, if (exit or startShort) in else neutral);
        // A failed host setup has already cleared the shared Jolt world.
        // Do not step the practice board using its previous body handles.
        if (lobby.failure != null) return lobby;
        if (lobby.phase != .wait) {
            const view = viewAt(play, lobby);
            if (lobby.phase == .arrive or lobby.riichi()) lobby.camera.fromRange = view;
            if (lobby.phase == .returning) {
                lobby.camera.previousView = view;
                if (play.phase == .setting) {
                    lobby.leftFrom = .setting;
                    lobby.leftAt = play.time;
                    lobby.training = true;
                    lobby.practiceSeat = play.practiceSeat;
                    lobby.placed = play.placed;
                    lobby.n = play.n;
                    lobby.bodies = play.bodies;
                }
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
