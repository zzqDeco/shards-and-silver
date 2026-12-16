// Only public progress and confirmed display amounts cross the wire.
// Placement counts and LP always come from the server.
const std = @import("std");
const Copy = @import("i18n.zig").Copy;
pub const placements = 5;
pub const lastCalendarDay = 2_932_896; // 9999-12-31, the last four-digit calendar year
pub const Status = enum { unavailable, query, claim, pending, ready };

pub const Rank = struct {
    lp: u32 = 0,
    played: u32 = 0,

    pub fn label(self: Rank, w: *const Copy, buf: []u8) []const u8 {
        if (self.played < placements) return std.fmt.bufPrint(buf, "{s}  {d} / 5", .{ w.placement, self.played }) catch unreachable;
        const tier = @min(self.lp / 300, 5);
        if (tier == 5) return std.fmt.bufPrint(buf, "{s}   {d} LP", .{ w.tiers[tier], self.lp - 1500 }) catch unreachable;
        const levels = [_][]const u8{ "III", "II", "I" };
        return std.fmt.bufPrint(buf, "{s} {s}   {d} LP", .{ w.tiers[tier], levels[self.lp / 100 % 3], self.lp % 100 }) catch unreachable;
    }
};

pub const Profile = struct {
    status: Status = .unavailable,
    rank: Rank = .{},
    claimed: bool = false,
    eligible: bool = false,
    period: u64 = 0,
    offer: u64 = 0,
    amounts: [3][24]u8 = @splat(@splat(0)),

    pub fn amount(self: *const Profile, i: usize) []const u8 {
        return std.mem.sliceTo(&self.amounts[i], 0);
    }
    pub fn canClaim(self: Profile) bool {
        return self.status == .ready and !self.claimed and self.period != 0;
    }
    pub fn canQueue(self: Profile) bool {
        return self.status == .ready and self.eligible and self.offer != 0;
    }
    pub fn loading(self: Profile) bool {
        return self.status == .query or self.status == .claim or self.status == .pending;
    }
    pub fn receive(self: *Profile, b: *const [@import("wire.zig").accountBytes]u8) void {
        self.* = .{
            .claimed = b[1] & 1 != 0,
            .eligible = b[1] & 2 != 0,
            .period = std.mem.readInt(u64, b[2..10], .little),
            .offer = std.mem.readInt(u64, b[10..18], .little),
            .rank = .{
                .lp = std.mem.readInt(u32, b[18..22], .little),
                .played = std.mem.readInt(u32, b[22..26], .little),
            },
        };
        if (self.period > lastCalendarDay) return;
        for (&self.amounts, 0..) |*field, i| {
            @memcpy(field, b[26 + i * 24 ..][0..24]);
            if (field[0] == 0 or field[23] != 0) return;
            for (std.mem.sliceTo(field, 0)) |c| if (c != '.' and !std.ascii.isDigit(c)) return;
        }
        self.status = .ready;
    }
};
