// One set of logical 1280x720 hit targets for both input devices and HUD.
const d = @import("draw.zig");
pub const Rect = struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    pub fn contains(self: Rect, x: f32, y: f32) bool {
        return @abs(x - self.x) < self.w / 2 and @abs(y - self.y) < self.h / 2;
    }
    pub fn hot(self: Rect, in: d.Input) bool {
        return if (in.pressed != 0) self.contains(in.pressX, in.pressY) else self.contains(in.x, in.y);
    }
};
fn area(x: f32, y: f32, w: f32, h: f32) Rect {
    return .{ .x = x, .y = y, .w = w, .h = h };
}
pub const back = area(76, 54, 100, 56);
pub const account = area(824, 54, 190, 56);
pub const language = area(1020, 54, 156, 56);
pub const help = area(1146, 54, 60, 56);
pub const mute = area(1216, 54, 60, 56);
pub const rim = area(333, 92, 142, 144);
pub const dialRadius = 49;
pub const less = area(456, 106, 62, 60);
pub const powerBar = area(640, 106, 296, 62);
pub const more = area(824, 106, 62, 60);
pub const flick = area(954, 102, 156, 76);
pub const layout = area(640, 441, 238, 54);
pub const host = area(494, 523, 264, 64);
pub const join = area(786, 523, 264, 64);
pub const duo = area(1106, 640, 244, 62);
pub const next = area(640, 541, 310, 72);
pub const rematch = area(640, 520, 320, 70);
pub const leave = area(640, 595, 260, 60);

pub fn key(i: usize) Rect {
    return area(476 + 164 * d.fl(i % 3), 320 + 74 * d.fl(i / 3), 148, 66);
}
pub const cancelLeft = area(155, 542, 200, 88);
pub const cancelRight = area(1125, 542, 200, 88);
pub const padThreshold = 450;
pub fn pad(x: f32) Rect {
    return if (x < padThreshold) cancelRight else cancelLeft;
}

pub const closeTable = area(923, 198, 124, 56);
pub const resumeWalk = area(640, 352, 308, 66);
pub const quit = area(640, 436, 308, 66);
pub const interact = area(1044, 565, 294, 98);
pub const stand = area(1024, 608, 260, 85);
pub const checkIn = area(343, 595, 326, 80);
pub const reset = area(159, 640, 200, 58);
pub fn found(i: usize) Rect {
    return area(505 + 270 * d.fl(i % 2), 324 + 57 * d.fl(i / 2), 247, 50);
}

pub const page = area(919, 263, 91, 48);
pub fn codeSlot(i: usize) Rect {
    return area(446 + d.fl(i) * 44 + d.fl(i / 3) * 18, 208, 44, 64);
}
