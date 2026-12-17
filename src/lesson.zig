// Local story progress only. Never sent in a match snapshot.
pub const Step = enum { off, entrance, bar, table, silver, duel, shards, ending, choice };
pub const Beat = enum { play, miss, win };
pub const State = struct {
    step: Step = .off,
    time: f32 = 0,
    beat: Beat = .play,
    beatTime: f32 = 0,
    attempts: usize = 0,
    departure: ?enum { drill, casual, rise } = null,

    // A saved table checkpoint still starts with a walk to the table.
    resumeAt: Step = .silver,

    // Lower the gaze to the oak before changing who is standing at the table.
    pub fn lookingDown(self: State) f32 {
        return if (self.departure == null) 0 else @min(1, self.beatTime / 0.38);
    }

    pub fn onBoard(self: *const State) bool {
        return switch (self.step) {
            .silver, .duel, .shards, .ending, .choice => true,
            else => false,
        };
    }
    pub fn restore(saved: c_int) State {
        return switch (saved) {
            1 => .{ .step = .entrance },
            2, 3 => .{ .step = .table },
            4 => .{ .step = .table, .resumeAt = .duel },
            5 => .{ .step = .table, .resumeAt = .shards },
            6 => .{ .step = .table, .resumeAt = .ending },
            else => .{},
        };
    }
};

pub const barSeconds = 7.8;
pub const endingSeconds = 5.8;

// Persist only stable landmarks, never transient camera, gestures or physics.
pub fn checkpoint(step: Step) c_int {
    return switch (step) {
        .entrance, .bar => 1,
        .table => 2,
        .silver => 3,
        .duel => 4,
        .shards => 5,
        .ending => 6,
        .choice, .off => 7,
    };
}

test "resume at an aisle before a saved puzzle, and leave veterans alone" {
    const expect = @import("std").testing.expect;
    for ([_]Step{ .silver, .duel, .shards, .ending }) |step| {
        const saved = State.restore(checkpoint(step));
        try expect(saved.step == .table and saved.resumeAt == step);
    }
    try expect(State.restore(0).step == .off and State.restore(7).step == .off);
    try expect(State.restore(1).step == .entrance);
}
