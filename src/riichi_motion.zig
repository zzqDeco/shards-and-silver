// Only animate confirmed transitions of this seat's MJ1 stream. A discard
// and the next draw can arrive together. A reply alone is not a meld.
const d = @import("draw.zig");
const tiles = @import("riichi_tiles.zig");
const State = @import("riichi.zig").State;

pub const discard_contact = 0.34;
pub const draw_contact = 0.32;
pub const meld_contact = 0.30;

pub const Cue = enum(u8) {
    draw,
    discard,
    call,
    kan,
    prompt,

    // Audio bank 20..39. Clockwise in local table space, starting at home.
    pub fn id(self: Cue, who: usize, me: usize) c_int {
        return @intCast(20 + 4 * @as(usize, @backingInt(self)) + (who + 4 - me) % 4);
    }
};

pub const Beat = struct {
    who: usize,
    index: usize,
    age: f32 = 0,
    kind: u8,
    start: d.T,
    taken: u8 = 255,
    slot: usize = 0,
    left: f32 = 0,
};

fn advance(beat: *?Beat, dt: f32, end: f32) void {
    if (beat.*) |*b| {
        b.age += dt;
        if (b.age >= end) beat.* = null;
    }
}

pub const Motion = struct {
    thrown: ?Beat = null,
    drawn: ?Beat = null,
    call: ?Beat = null,
    prompt: bool = false,
    // A second valid move can arrive while the first tile is still in
    // flight. Preserve its impact even when the newer pose replaces it.
    impacts: [4][4]f32 = @splat(@splat(0)),

    fn impact(self: *Motion, cue: Cue, who: usize, delay: f32) void {
        self.impacts[@backingInt(cue)][who] = delay;
    }

    pub fn between(before: *const State, after: *const State, me: usize) Motion {
        if (before.serial == 0 or after.phase == 'e' or after.recap > 0 or before.hand != after.hand or before.honba != after.honba) return .{};
        if (before.serial == after.serial) return before.motion;
        // A gap can contain multiple calls. Snap to the new table instead
        // of inventing the intervening turns or playing stale sounds, while
        // still chiming if the landed snapshot offers an actionable call.
        if (after.serial != before.serial + 1) return .{
            .prompt = after.phase == 'r' and after.choices[0].kind != 0 and !after.acted,
        };
        var next = before.motion;
        next.prompt = after.phase == 'r' and after.choices[0].kind != 0 and !after.acted;
        next.drawn = null;
        const who = before.actor;
        const n = before.counts[who];
        const river = tiles.riverLength(before, who);
        const discarded = river < 32 and after.rivers[who][river] < 34 and !after.called[who][river];
        if (discarded and n > 0) {
            // Never infer a private slot for another player.
            var origin = tiles.standing(before, who, n - 1, false);
            var slot: usize = n - 1;
            if (who == me) {
                const tile = after.rivers[who][river];
                const picked = before.selected orelse (n - 1);
                const j = if (before.tiles[picked] == tile) picked else @import("std").mem.findScalar(u8, before.tiles[0..n], tile) orelse (n - 1);
                slot = j;
                origin = tiles.standing(before, who, j, before.selected == j);
            }
            next.impact(.discard, who, discard_contact);
            next.thrown = .{ .who = who, .index = river, .kind = 'd', .start = origin, .slot = slot, .left = tiles.row(before, who).left };
        }
        const owner = after.actor;
        var supplement = false;
        for (after.melds[owner], before.melds[owner], 0..) |meld, old, j| {
            if (meld.kind == 0 or meld.kind == old.kind) continue;
            const added = old.kind == 'p' and meld.kind == 'k';
            supplement = meld.kind == 'k' or meld.kind == 'a';
            const called = tiles.riverLength(before, meld.from);
            const from_river = !added and meld.kind != 'a' and called != 0;
            const source = if (from_river) tiles.riverPose(before, meld.from, called - 1) else d.T{};
            // The sequence in MJ1 starts with its lowest tile, which need
            // not be the discard. Keep the actual face through the slide.
            next.impact(if (supplement) .kan else .call, owner, meld_contact);
            next.call = .{ .who = owner, .index = j, .kind = if (added) '+' else meld.kind, .start = source, .taken = if (from_river) before.last else 255 };
            // A quick call can arrive before the throw has landed. The
            // river no longer renders it, but still plays its contact.
            if (from_river) if (next.thrown) |b| {
                if (b.age < discard_contact) next.call.?.start = tiles.discardPose(before, b.who, b.index);
            };
            break;
        }
        if (after.phase == 'd' and after.remaining < before.remaining and after.counts[owner] > 0) {
            const wall_index = 14 + @as(usize, after.remaining);
            next.drawn = .{ .who = owner, .index = after.counts[owner] - 1, .kind = 'd', .start = tiles.wallPose(after.dealer, wall_index), .age = if (supplement) -0.24 else if (discarded) -0.22 else 0 };
            next.impact(.draw, owner, draw_contact - next.drawn.?.age);
        }
        return next;
    }

    pub fn step(self: *Motion, dt: f32, me: usize, comptime sound: anytype) void {
        if (self.prompt) {
            sound(Cue.prompt.id(me, me), 0.48);
            self.prompt = false;
        }
        advance(&self.thrown, dt, 0.84);
        advance(&self.drawn, dt, 0.51);
        advance(&self.call, dt, 1.12);
        for (&self.impacts, [_]f32{ 0.64, 0.91, 0.88, 0.88 }, 0..) |*bank, gain, k| {
            const cue: Cue = @fromBackingInt(@intCast(k));
            for (bank, 0..) |*remaining, who| {
                if (remaining.* <= 0) continue;
                remaining.* -= dt;
                if (remaining.* <= 0) sound(cue.id(who, me), gain);
            }
        }
    }
};

const Recorder = struct {
    var events: [20]usize = @splat(0);
    fn sound(id: c_int, _: f32) void {
        events[@intCast(id - 20)] += 1;
    }
    fn count(cue: Cue, side: usize) usize {
        return events[@intCast(cue.id(side, 0) - 20)];
    }
};

test "the next seat draws after a discard, even when two moves share a render frame" {
    const expect = @import("std").testing.expect;
    Recorder.events = @splat(0);
    var first = State{ .serial = 41, .phase = 'd', .actor = 3, .counts = .{ 13, 13, 13, 14 }, .remaining = 49 };
    first.rivers[3][0..4].* = .{ 9, 17, 13, 5 };
    var next = first;
    next.serial += 1;
    next.actor = 0;
    next.counts = .{ 14, 13, 13, 13 };
    next.remaining -= 1;
    next.rivers[3][4] = 12;
    next.motion = Motion.between(&first, &next, 2);
    try expect(next.motion.thrown.?.index == 4 and next.motion.drawn.?.index == 13);
    try expect(next.motion.drawn.?.age < 0);
    var last = next;
    last.serial += 1;
    last.actor = 1;
    last.remaining -= 1;
    last.rivers[0][0] = 7;
    last.counts = .{ 13, 14, 13, 13 };
    last.motion = Motion.between(&next, &last, 2);
    last.motion.step(0.35, 2, Recorder.sound);
    try expect(Recorder.count(.discard, 1) == 1 and Recorder.count(.discard, 2) == 1);
    try expect(Recorder.count(.draw, 2) == 0);
    last.motion = Motion.between(&last, &last, 2);
    last.motion.step(1, 2, Recorder.sound);
    last.motion.step(1, 2, Recorder.sound);
    try expect(Recorder.count(.draw, 2) == 1 and Recorder.count(.draw, 3) == 1);
    try expect(Recorder.count(.discard, 1) == 1 and last.motion.thrown == null and last.motion.drawn == null);
}

test "only resolved calls gather tiles, and a robbed kan never turns over a meld" {
    const expect = @import("std").testing.expect;
    Recorder.events = @splat(0);
    const first = State{ .serial = 41, .phase = 'd', .actor = 0, .counts = .{ 14, 13, 13, 13 }, .remaining = 59 };
    var offer = first;
    offer.serial += 1;
    offer.phase = 'r';
    offer.last = 4;
    offer.rivers[0][0] = 4;
    offer.choices[0] = .{ .kind = 'c', .tile = 3 };
    offer.motion = Motion.between(&first, &offer, 1);
    offer.motion.step(0.18, 1, Recorder.sound);
    var replied = offer;
    replied.acted = true;
    replied.choices[0] = .{};
    replied.motion = Motion.between(&offer, &replied, 1);
    replied.motion.step(0.30, 1, Recorder.sound);
    try expect(replied.motion.call == null and Recorder.count(.prompt, 0) == 1);
    try expect(Recorder.count(.discard, 3) == 1);
    var next = replied;
    next.serial += 1;
    next.phase = 'd';
    next.actor = 1;
    next.called[0][0] = true;
    next.melds[1][0] = .{ .kind = 'c', .from = 0, .tile = 3 };
    next.motion = Motion.between(&replied, &next, 1);
    try expect(next.motion.call.?.taken == 4 and next.motion.drawn == null);
    next.motion.step(0.4, 1, Recorder.sound);
    try expect(Recorder.count(.call, 0) == 1);
    next.melds[1][0] = .{ .kind = 'p', .from = 0, .tile = 4 };
    var kan = next;
    kan.serial += 1;
    kan.remaining -= 1;
    kan.melds[1][0].kind = 'k';
    kan.motion = Motion.between(&next, &kan, 1);
    try expect(kan.motion.call.?.kind == '+' and kan.motion.drawn.?.age < 0);
    kan.motion.step(0.45, 1, Recorder.sound);
    try expect(Recorder.count(.kan, 0) == 1 and Recorder.count(.draw, 0) == 0);
    kan.motion.step(0.16, 1, Recorder.sound);
    try expect(Recorder.count(.draw, 0) == 1);
    var robbed = next;
    robbed.serial += 1;
    robbed.recap = 2;
    const recap = Motion.between(&next, &robbed, 1);
    try expect(recap.call == null and recap.drawn == null);
    kan.serial += 1;
    try expect(Motion.between(&next, &kan, 1).call == null);
    try expect(Motion.between(&.{}, &kan, 1).call == null);
    var jumped = offer;
    jumped.serial = first.serial + 3;
    const snapped = Motion.between(&first, &jumped, 1);
    try expect(snapped.prompt and snapped.thrown == null and snapped.call == null);
    jumped.acted = true;
    try expect(!Motion.between(&first, &jumped, 1).prompt);
}

test "the same hand pushes a selected tile from one rail to the river" {
    const expect = @import("std").testing.expect;
    for (0..4) |me| {
        var before = State{ .serial = 9, .phase = 'd', .actor = @intCast(me), .selected = 1 };
        before.counts[me] = 14;
        before.tiles[1] = 2;
        var next = before;
        next.serial += 1;
        next.counts[me] = 13;
        next.rivers[me][0] = 2;
        next.motion = Motion.between(&before, &next, me);
        for (0..10) |_| {
            try expect(tiles.reach(&next, me, me).?.left);
            next.motion.step(0.033, me, Recorder.sound);
        }
    }
}
