// Each lesson is one shot against a stationary crest. Keep the native board
// indices so a silver's face, score, collision cue and label always agree.
const r = @import("rules.zig");
const d = @import("draw.zig");
const shapes = @import("shapes.zig");
const Step = @import("lesson.zig").Step;
const v = d.v;

const Placement = struct { p: d.V, yaw: f32 = 0 };
const Board = [r.bodyCount]?Placement;

pub fn layout(step: Step) ?Board {
    var board: Board = @splat(null);
    board[0] = .{ .p = r.spawn(0, 0) };
    switch (step) {
        .silver => {
            // Leave a little room beside the silver for a gentle approach.
            board[1] = .{ .p = v(-1.78, r.crestHalf, -0.62) };
            board[r.coinIndex(0)] = .{ .p = v(0.70, r.coinHalf, 1.30) };
        },
        .duel => {
            // Near the far edge, a hard hit can knock the keeper off, but
            // displacing the crest just enough to win the crown also counts.
            board[0] = .{ .p = v(0, r.crestHalf, -0.85) };
            board[1] = .{ .p = v(0, r.crestHalf, -2.85) };
            board[r.coinIndex(2)] = .{ .p = v(0.87, r.coinHalf, -2.70) };
        },
        .shards, .ending, .choice => {
            board[1] = .{ .p = v(1.80, r.crestHalf, -5.98) };
            board[r.coinIndex(0)] = .{ .p = v(2.20, r.coinHalf, -3.80) };
            board[r.coinIndex(2)] = .{ .p = v(0, r.coinHalf, -1.90) };
            // Keep the arch open, with room to skirt it or bank off the shard.
            for (r.maps[0].timbers[0..3], 0..) |wood, i| {
                board[r.timberIndex(i)] = .{ .p = wood.p, .yaw = wood.yaw };
            }
            board[r.propIndex(0)] = .{ .p = v(2.90, shapes.height / 2, 2.90), .yaw = -d.pi / 4 };
            board[r.cupIndex(0)] = .{ .p = v(-3.45, shapes.cupBase, 1.42), .yaw = -0.24 };
        },
        else => return null,
    }
    return board;
}
