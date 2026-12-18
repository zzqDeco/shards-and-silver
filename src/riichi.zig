// Only one seat's private information ever crosses the socket.
// Offsets are shared with server/tiles.go. Never cast a network buffer to State.
const std = @import("std");

pub const bytes = 512;
pub const Action = struct { kind: u8 = 0, tile: u8 = 255 };
pub const Meld = struct { kind: u8 = 0, tile: u8 = 255, from: u8 = 0 };
pub const State = struct {
    serial: u32 = 0,
    phase: u8 = 0,
    actor: u8 = 0,
    dealer: u8 = 0,
    hand: u8 = 0,
    honba: u8 = 0,
    sticks: u8 = 0,
    remaining: u8 = 0,
    last: u8 = 255,
    draw: u8 = 255,
    furiten: bool = false,
    seconds: f32 = 0,
    call_seconds: f32 = 6, // MJ1 dealers before the extension leave byte 26 zero.
    scores: [4]i32 = @splat(25000),
    ready: [4]bool = @splat(false),
    ready_at: [4]u8 = @splat(255),
    counts: [4]u8 = @splat(0),
    tiles: [14]u8 = @splat(255),
    rivers: [4][32]u8 = @splat(@splat(255)),
    called: [4][32]bool = @splat(@splat(false)),
    melds: [4][4]Meld = @splat(@splat(.{})),
    dora: [5]u8 = @splat(255),
    choices: [32]Action = @splat(.{}),
    selected: ?usize = null,
    declaring: bool = false,
    result: u8 = 0,
    winners: u8 = 0,
    offer: u8 = 0,
    delta: [4]i32 = @splat(0),
    han: [4]u8 = @splat(0),
    fu: [4]u8 = @splat(0),
    yakuman: [4]u8 = @splat(0),
    recap: f32 = 0,
    acted: bool = false,
    motion: @import("riichi_motion.zig").Motion = .{},

    pub fn tick(self: *State, dt: f32) void {
        self.seconds = @max(0, self.seconds - dt);
        self.recap = @max(0, self.recap - dt);
    }

    pub fn accept(self: *State, b: *const [bytes]u8, key: usize, role: u8) bool {
        if (!std.mem.eql(u8, b[0..3], "MJ\x01") or b[3] != key or role == 0 or role > 4 or b[20] != role) return false;
        var s: State = .{
            .serial = std.mem.readInt(u32, b[4..8], .little),
            .phase = b[8],
            .actor = b[9],
            .dealer = b[10],
            .hand = b[11],
            .honba = b[12],
            .sticks = b[13],
            .remaining = @min(b[14], 70),
            .last = b[15],
            .draw = b[16],
            .furiten = b[17] == 1,
            .seconds = tenths(b[18..20]),
            .call_seconds = if (b[26] == 0) 6 else @floatFromInt(b[26]),
            .result = b[21],
            .winners = b[22],
            .offer = b[23],
            .recap = tenths(b[24..26]),
        };
        if (s.serial == 0 or s.serial < self.serial or s.actor > 3 or s.dealer > 3 or s.hand > 3 or
            (s.phase != 'd' and s.phase != 'r' and s.phase != 'e') or !tile(s.last) or !tile(s.draw)) return false;
        for (0..4) |i| {
            s.scores[i] = std.mem.readInt(i32, b[32 + 4 * i ..][0..4], .little);
            s.delta[i] = std.mem.readInt(i32, b[48 + 4 * i ..][0..4], .little);
            s.ready[i] = b[64 + i] == 1;
            s.ready_at[i] = b[68 + i];
            s.counts[i] = b[72 + i];
            if (s.counts[i] > 14 or (s.ready_at[i] >= 32 and s.ready_at[i] != 255)) return false;
            s.han[i] = b[76 + i];
            s.fu[i] = b[80 + i];
            const won = (s.winners & (@as(u8, 1) << @intCast(i))) != 0;
            s.yakuman[i] = if (b[28 + i] != 0) b[28 + i] else if (won and s.han[i] == 0 and s.fu[i] == 0) 1 else 0;
            for (0..32) |j| {
                const v = b[112 + 32 * i + j];
                if (v == 255) continue;
                if ((v & 127) >= 34) return false;
                s.rivers[i][j] = v & 127;
                s.called[i][j] = v & 128 != 0;
            }
            for (0..4) |j| {
                const k = 240 + 12 * i + 3 * j;
                if (b[k] == 0) continue;
                if (std.mem.indexOfScalar(u8, "cpka", b[k]) == null or b[k + 1] >= 34 or b[k + 2] > 3) return false;
                if (b[k] == 'c' and (b[k + 1] >= 27 or b[k + 1] % 9 >= 7)) return false;
                s.melds[i][j] = .{ .kind = b[k], .tile = b[k + 1], .from = b[k + 2] };
            }
        }
        @memcpy(&s.tiles, b[84..98]);
        @memcpy(&s.dora, b[98..103]);
        for (s.tiles, 0..) |v, i| if (!tile(v) or (v == 255) != (i >= s.counts[role - 1])) return false;
        for (s.dora) |v| if (!tile(v)) return false;
        var n: usize = 0;
        for (0..48) |i| {
            const k = 288 + i * 2;
            if (b[k] == 0) break;
            if (std.mem.indexOfScalar(u8, "drtwxcpka", b[k]) == null or !tile(b[k + 1])) return false;
            const id = b[k + 1];
            if ((b[k] == 'x') != (id == 255) or (b[k] == 'c' and (id >= 27 or id % 9 >= 7))) return false;
            const act = Action{ .kind = b[k], .tile = id };
            const seen = for (s.choices[0..n]) |prior| {
                if (prior.kind == act.kind and prior.tile == act.tile) break true;
            } else false;
            if (seen) continue;
            if (n < s.choices.len) {
                s.choices[n] = act;
                n += 1;
            }
        }
        const same_decision = self.serial == s.serial and self.phase == s.phase and s.phase != 'e';
        if (same_decision) {
            if (s.choices[0].kind != 0) {
                s.selected = self.selected;
                s.declaring = self.declaring;
            }
            s.acted = self.acted;
        }
        s.motion = @import("riichi_motion.zig").Motion.between(self, &s, role - 1);
        self.* = s;
        return true;
    }

    pub fn command(self: State, key: usize, role: u8, a: Action) [@import("wire.zig").moveBytes]u8 {
        var move: [@import("wire.zig").moveBytes]u8 = @splat(0);
        move[0] = role;
        move[4] = @intCast(key);
        move[8] = 'J';
        std.mem.writeInt(u32, move[12..16], self.serial, .little);
        move[16] = a.kind;
        move[17] = a.tile;
        return move;
    }
};

fn tile(v: u8) bool {
    return v < 34 or v == 255;
}
fn tenths(v: *const [2]u8) f32 {
    return @as(f32, @floatFromInt(std.mem.readInt(u16, v, .little))) / 10;
}

test "a private East snapshot is bound to seat and map, choices expire by serial" {
    var b: [bytes]u8 = @splat(0);
    @memcpy(b[0..3], "MJ\x01");
    b[3] = 2;
    b[4] = 1;
    b[8] = 'd';
    b[20] = 1;
    b[72] = 1;
    @memset(b[85..103], 255);
    @memset(b[112..240], 255);
    b[288] = 'd';
    var s: State = .{};
    try std.testing.expect(!s.accept(&b, 3, 1) and !s.accept(&b, 2, 2));
    try std.testing.expect(s.accept(&b, 2, 1));
    try std.testing.expectEqual(@as(f32, 6), s.call_seconds);
    s.selected = 0;
    const m = s.command(2, 1, s.choices[0]);
    try std.testing.expect(m[0] == 1 and m[4] == 2 and m[12] == 1 and m[16] == 'd');
    try std.testing.expect(s.accept(&b, 2, 1) and s.selected == 0);
    b[4] = 2;
    b[8] = 'r';
    b[26] = 10;
    b[18] = 75;
    try std.testing.expect(s.accept(&b, 2, 1) and s.selected == null);
    try std.testing.expect(s.seconds == 7.5 and s.call_seconds == 10);
    s.acted = true;
    b[288] = 0;
    b[289] = 0;
    try std.testing.expect(s.accept(&b, 2, 1) and s.acted);
    b[84] = 34;
    try std.testing.expect(!s.accept(&b, 2, 1));
}

test "yakuman decoding, partial reaction acted retention, wall clamp and choice dedup" {
    const expect = std.testing.expect;
    var b: [bytes]u8 = @splat(0);
    @memcpy(b[0..3], "MJ\x01");
    b[3] = 2;
    b[4] = 5;
    b[8] = 'r';
    b[14] = 250;
    b[20] = 1;
    b[22] = 0b0111; // seats 0, 1, 2 won
    b[28 + 0] = 2; // explicit double yakuman
    b[28 + 1] = 0; // fallback yakuman: winner with 0 han, 0 fu
    b[76 + 2] = 3; // normal 3 han 40 fu winner
    b[80 + 2] = 40;
    b[72] = 1;
    @memset(b[85..103], 255);
    @memset(b[112..240], 255);
    // Duplicate and >32 unique choices in wire slots.
    b[288] = 'p';
    b[289] = 5;
    b[290] = 'p';
    b[291] = 5;
    for (0..36) |i| {
        const k = 292 + i * 2;
        b[k] = if (i < 34) 'd' else 'r';
        b[k + 1] = @intCast(i % 34);
    }

    var s: State = .{};
    try expect(s.accept(&b, 2, 1));
    try expect(s.remaining == 70);
    try expect(s.yakuman[0] == 2 and s.yakuman[1] == 1 and s.yakuman[2] == 0 and s.yakuman[3] == 0);
    // Deduplicated and capped at 32 unique choices.
    try expect(s.choices[0].kind == 'p' and s.choices[0].tile == 5);
    try expect(s.choices[1].kind == 'd' and s.choices[1].tile == 0);
    try expect(s.choices[31].kind == 'd' and s.choices[31].tile == 30);

    // Partial 'r' update removes choices for this seat but keeps acted = true.
    s.acted = true;
    @memset(b[288..384], 0);
    try expect(s.accept(&b, 2, 1));
    try expect(s.choices[0].kind == 0 and s.acted);

    // Advancing serial clears acted.
    b[4] = 6;
    b[8] = 'd';
    try expect(s.accept(&b, 2, 1));
    try expect(!s.acted);
}
