const ui = @import("ui.zig");
// Input is in logical pixels of the last presented frame. The view may move
// through the entire shot; only the projected contact at pointer-down is used.
const d = @import("draw.zig");
const r = @import("rules.zig");
const V = d.V;
const s = d.s;

const clickSlop = 6;
pub const returnRadius = 18;
pub const cancelWidth = ui.cancelLeft.w;
pub const cancelHeight = ui.cancelLeft.h;

// The pad stays opposite the original press, beyond the longest normal pull.
fn pad(start_x: f32) d.Point {
    const target = ui.pad(start_x);
    return .{ .x = target.x, .y = target.y };
}

pub fn cancelZone(g: *const r.Game) d.Point {
    return pad(g.start.x);
}

fn inPad(start_x: f32, x: f32, y: f32) bool {
    const p = pad(start_x);
    return @abs(x - p.x) <= cancelWidth / 2 and @abs(y - p.y) <= cancelHeight / 2;
}

// A swift swipe can cross the entire pad between two SDL motion samples.
// Test the segment and pad on X, Y and the normal to the segment.
pub fn crossesPad(start_x: f32, x0: f32, y0: f32, x1: f32, y1: f32) bool {
    const p = pad(start_x);
    const dx = x1 - x0;
    const dy = y1 - y0;
    const mx = p.x - x0;
    const my = p.y - y0;
    return @abs(2 * mx - dx) <= cancelWidth + @abs(dx) and
        @abs(2 * my - dy) <= cancelHeight + @abs(dy) and
        2 * @abs(mx * dy - my * dx) <= cancelWidth * @abs(dy) + cancelHeight * @abs(dx);
}

const Part = enum { none, rim, strength, less, more, flick };

fn controlAt(in: d.Input) Part {
    if (ui.rim.hot(in)) return .rim;
    if (ui.powerBar.hot(in)) return .strength;
    if (ui.less.hot(in)) return .less;
    if (ui.more.hot(in)) return .more;
    if (ui.flick.hot(in)) return .flick;
    return .none;
}

pub const State = struct {
    adjusting: Part = .none,
    yaw: f32 = 0,
    pitch: f32 = 0,
    precision: bool = false,
    selectedPower: f32 = 0.45,
    cancelled: bool = false,
    orbit: bool = false,
    last: d.Point = .{ .x = 0, .y = 0 },
    contact: V = d.zero,
    right: V = d.X,
    forward: V = -d.Z,
    held: f32 = 0,
    pulled: bool = false,

    pub fn reset(self: *State) void {
        self.* = .{};
    }
};

pub fn cancel(g: *r.Game) void {
    g.drag = false;
    g.controls = .{ .yaw = g.controls.yaw, .pitch = g.controls.pitch };
    g.power = 0;
    g.aim = d.zero;
    g.strike = d.zero;
}

pub fn cancellable(g: *const r.Game, in: d.Input) bool {
    const gesture = in.pressed != 0 or g.drag or g.controls.precision or g.controls.orbit;
    return g.phase == .aim and g.player == g.localPlayer() and gesture;
}

pub fn cancelRequested(g: *r.Game, in: d.Input) bool {
    if (!g.help and (in.cancel != 0 or in.keys & 1 != 0) and cancellable(g, in)) {
        cancel(g);
        return true;
    }
    return false;
}

// Keep the raw surface pick for camera pinning, separate from the impulse.
fn contact(g: *const r.Game, ray: V) ?V {
    const pawn = g.bodies[g.player];
    const axis = d.rigid(pawn.pose).y;
    const eye = d.scene.eye - pawn.pos();
    const height = d.dot(eye, axis);
    const slope = d.dot(ray, axis);
    const half = pawn.dim[1] * 0.5;
    const r2 = r.radius * r.radius;
    if (@abs(height) > half and height * slope < 0) {
        const t = (if (height > 0) half - height else -half - height) / slope;
        const hit = eye + ray * s(t);
        if (d.dot(hit, hit) <= r2 + half * half) return hit;
    }

    const base = eye - axis * s(height);
    const dir = ray - axis * s(slope);
    const a = d.dot(dir, dir);
    const b = d.dot(dir, base);
    const disc = b * b - a * (d.dot(base, base) - r2);
    if (disc < 0 or b >= 0) return null;
    const t = (-b - @sqrt(disc)) / a;
    if (t < 0 or @abs(height + t * slope) > half) return null;
    return eye + ray * s(t);
}

fn press(g: *r.Game, p: d.Point) void {
    const ray = d.ray(p);
    const c = &g.controls;
    c.pulled = false;
    const hit = contact(g, ray) orelse {
        c.orbit = true;
        c.last = p;
        return;
    };
    c.contact = hit;
    c.held = 0;
    g.drag = true;
    g.start = p;
    c.orbit = false;
    // Horizontal-plane differential of the perspective projection, omitting
    // its common scale. The aim projects exactly opposite to the pull.
    c.right = ray * s(d.scene.right[1]) - d.scene.right * s(ray[1]);
    c.forward = ray * s(d.scene.up[1]) - d.scene.up * s(ray[1]);
    if (c.precision) {
        // Picking another spot on the same crest keeps the dialled-in shot.
        c.selectedPower = g.power;
    } else g.aim = d.norm(c.forward);
    c.precision = false;
    snap(g);
}

// Intersect the pull line with the rear rim. Its transverse offset
// preserves the torque, including a straight flick from a central press.
fn snap(g: *r.Game) void {
    const right = d.cross(g.aim, d.Y);
    const lateral = @min(r.radius, @max(-r.radius, d.dot(g.controls.contact, right)));
    const depth = @sqrt(@max(0, r.radius * r.radius - lateral * lateral));
    g.strike = right * s(lateral) - g.aim * s(depth);
}

pub fn dialRight() V {
    return d.norm(d.scene.right * d.v(1, 0, 1));
}

fn adjust(g: *r.Game, in: d.Input) bool {
    const c = &g.controls;
    if (c.adjusting == .rim) {
        const dx = in.x - ui.rim.x;
        const dy = ui.rim.y - in.y;
        // The center has no angular coordinate. Leave the prior mark there.
        if (dx * dx + dy * dy >= 64) {
            const right = dialRight();
            g.strike = d.norm(right * s(dx) + d.cross(d.Y, right) * s(dy)) * s(r.radius);
        }
    } else if (c.adjusting == .strength) {
        const u = d.clamp(0.5 + (in.x - ui.powerBar.x) / ui.powerBar.w);
        g.power = (4 + @round(96 * u)) / 100;
    }
    if (in.released == 0) return false;
    const part = c.adjusting;
    c.adjusting = .none;
    switch (part) {
        .less => if (ui.less.contains(in.x, in.y, in.touch != 0)) {
            g.power = @max(4, @round(g.power * 100) - 1) / 100;
        },
        .more => if (ui.more.contains(in.x, in.y, in.touch != 0)) {
            g.power = @min(100, @round(g.power * 100) + 1) / 100;
        },
        .flick => return ui.flick.contains(in.x, in.y, in.touch != 0),
        else => {},
    }
    return false;
}

// A pull near the edge must still be able to reach full force. Intersect
// the drag direction with the safe rectangle; the input scale is smooth
// as the player steers along its boundary.
fn force(p: d.Point, dx: f32, dy: f32, len: f32, in: d.Input) f32 {
    if (@round(len) <= returnRadius) return 0;
    // The blit crops a centered area, including overscan on wider/taller screens.
    const x = p.x - d.viewport.cx;
    const y = p.y - d.viewport.cy;
    var travel: f32 = 170;
    if (dx != 0) travel = @min(travel, (in.viewWidth / 2 - 12 + (if (dx > 0) x else -x)) * len / @abs(dx));
    if (dy != 0) travel = @min(travel, (in.viewHeight / 2 - 12 + (if (dy > 0) -y else y)) * len / @abs(dy));
    // Ease into a short shot while leaving the full-strength endpoint fixed.
    const stretch = d.clamp((len - returnRadius) / @max(12, travel - returnRadius));
    return 0.04 + 0.96 * stretch * (0.72 + 0.28 * stretch);
}

test "force reaches full strength at the actual crop edge on both axes" {
    const expect = @import("std").testing.expect;
    var in = d.Input{ .dt = 0, .x = 0, .y = 0, .keys = 0, .down = 0, .pressed = 0, .released = 0, .cancel = 0 };
    for (r.sides) |side| {
        const p = d.Point{ .x = d.viewport.cx + side * (d.viewport.cx - 42), .y = d.viewport.cy + side * (d.viewport.cy - 42) };
        in.viewWidth = d.viewport.width;
        in.viewHeight = d.viewport.height;
        try expect(force(p, -side * 30, 0, 30, in) == 1);
        try expect(force(p, 0, side * 30, 30, in) == 1);
        in.viewWidth = 1560; // 19.5:9
        try expect(force(p, -side * 30, 0, 30, in) < 0.2);
        try expect(force(p, -side * 170, 0, 170, in) == 1);
        in.viewHeight = d.viewport.fullHeight;
        try expect(force(p, 0, side * 30, 30, in) < 0.2);
        try expect(force(p, 0, side * 102, 102, in) == 1);
    }
}

test "repeated fine aim rotations retain unit length" {
    var g = r.Game{ .phase = .aim, .controls = .{ .precision = true }, .aim = d.X };
    const in = d.Input{ .dt = 1.0 / 60.0, .x = 0, .y = 0, .keys = 0, .turn = 1, .down = 0, .pressed = 0, .released = 0, .cancel = 0 };
    for (0..10_000) |_| _ = update(&g, in);
    try @import("std").testing.expect(@abs(d.dot(g.aim, g.aim) - 1) < 1e-6);
}

// SDL can deliver an entire flick and return between two draws. The
// first sample is the previous pointer position of the same gesture.
fn sampleMotion(g: *r.Game, in: d.Input) void {
    if (in.sampleCount == 0) return;
    const points = in.samples.?[0..in.sampleCount];
    const c = &g.controls;
    var last = points[0];
    for (points[1..]) |p| {
        const dx = p.x - in.pressX;
        const dy = p.y - in.pressY;
        if (dx * dx + dy * dy > clickSlop * clickSlop) c.pulled = true;
        if (g.drag and crossesPad(g.start.x, last.x, last.y, p.x, p.y)) c.cancelled = true;
        last = p;
    }
}
fn pull(g: *r.Game, in: d.Input) bool {
    const c = &g.controls;
    if (c.cancelled or inPad(g.start.x, in.x, in.y)) {
        c.cancelled = true;
        g.power = 0;
        if (in.released != 0) cancel(g);
        return false;
    }

    const dx = g.start.x - in.x;
    const dy = in.y - g.start.y;
    const len2 = dx * dx + dy * dy;
    if (in.pressed == 0) c.held += in.dt;
    if (len2 > clickSlop * clickSlop) c.pulled = true;
    g.power = force(g.start, dx, dy, @sqrt(len2), in);
    if (g.power > 0) {
        g.aim = d.norm(c.right * s(dx) + c.forward * s(dy));
        snap(g);
    }
    if (in.released == 0) return false;
    g.drag = false;
    if (g.power > 0) return true;
    if (!c.pulled and c.held <= 0.32) {
        c.precision = true;
        g.power = c.selectedPower;
    } else cancel(g);
    return false;
}

// Caller either applies the shot locally or sends its three physical
// parameters (direction, power, contact) to the host.
pub fn update(g: *r.Game, in: d.Input) bool {
    const fired = readInput(g, in);
    // Keyboard holds accumulate fractional steps. Use exactly the displayed
    // percentage for precision shots, while keeping continuous drag power.
    if (fired and g.controls.precision) g.power = @round(g.power * 100) / 100;
    return fired;
}

fn readInput(g: *r.Game, in: d.Input) bool {
    const c = &g.controls;
    if (in.pressed != 0) {
        if (c.precision and inPad(g.start.x, in.pressX, in.pressY)) {
            cancel(g);
            return false;
        }
        if (c.precision) c.adjusting = controlAt(in);
        if (c.adjusting == .none) press(g, .{ .x = in.pressX, .y = in.pressY });
    }
    if (c.adjusting != .none) return adjust(g, in);
    if (g.drag or c.orbit) sampleMotion(g, in);
    if (g.drag) return pull(g, in);

    var dx: f32 = 0;
    var dy: f32 = 0;
    if (c.orbit) {
        dx = in.x - c.last.x;
        dy = in.y - c.last.y;
        if (in.released != 0) c.orbit = false;
        // A click away deselects; only an intentional drag steers the shot.
        if (!c.pulled and dx * dx + dy * dy <= clickSlop * clickSlop) {
            if (in.released != 0 and c.precision) cancel(g);
            return false;
        }
        c.pulled = true;
        c.last = .{ .x = in.x, .y = in.y };
    }
    if (c.precision) {
        const angle = in.turn * in.dt * 0.72 + dx * 0.004;
        const right = d.cross(g.aim, d.Y);
        g.aim = d.norm(g.aim * s(@cos(angle)) + right * s(@sin(angle)));
        g.power = @min(1, @max(0.04, g.power + in.wheel * 0.01 + in.lift * in.dt * 0.52));
        return in.keys & 2 != 0;
    }
    c.yaw += in.turn * in.dt * 1.6 + dx * 0.006;
    c.pitch = @min(2.2, @max(-0.6, c.pitch + in.lift * in.dt * 1.5 + in.wheel * 0.12 - dy * 0.007));
    return false;
}
