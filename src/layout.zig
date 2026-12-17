// World-space anchors. Room meshes, camera paths and the generated GPU
// light table all start here. The physical arena stays in table units.
const d = @import("draw.zig");
const tr = d.tr;
const v = d.v;
pub const floor = -2.46;
pub const west = -18.2;
pub const east = 18.5;
pub const north = -15;
pub const south = 18;
// Keep the table's footprint in the inn. A larger board in physics units
// scales props, crests and their collision shapes together.
pub const spread = 1.12;
pub const halfW = 7.125 * spread;
pub const halfL = halfW;
pub const tableScale = 0.345;
const tableRow = 4.10;
pub const tables = [_]d.T{
    tr(2.22, 0, tableRow).scale(tableScale),
    tr(-9.05, 0, tableRow).scale(tableScale),
};
pub const wheel = tr(0.05, 4.343, -0.40);
pub const wheelPoint = wheel.move(0, 0.537, 0).p;
pub const door = tr(10.1, 0, south);
pub const entrance = door.move(-2.42, 2.75, -4.40).p;
pub const facade = door.move(0, 0, 0.286);
pub const porch = [_]d.T{ facade.move(-2.80, 2.23, 0.874), facade.move(2.56, 1.42, 0.664) };
pub const bar = d.T{ .p = v(12.6, 0, 8.2), .x = d.Z, .z = -d.X };
pub const barBounce = bar.move(0, 0.48, 0).p;
pub const barSeat = bar.move(0.92, floor, 2.58);
pub const keeper = bar.move(0, floor, -1.45);
pub const corner = bar.move(3.44, 0, 0);
pub const rack = bar.move(-2.52, 0.281, -0.265).yaw(-0.14);
pub const tray = bar.move(1.95, 0.281, -0.338).yaw(0.116).scale(0.925);
pub const hearth = tr(5.32, floor, north + 0.68);
pub const firePoint = hearth.move(0, 1.62, 1.58).p;
pub const suppers = [_]d.T{
    tr(-6.75, -0.318, -6.85).yaw(0.43),
    tr(4.36, -0.318, -6.5).yaw(-0.34),
};
pub const snug = tr(-8.78, -0.318, 13.98).yaw(-0.845);
pub const rearGuests = tr(-8.27, floor, -10.901);
pub const stools = [_]f32{ -18.43, -15.76, -12.83, -10.14, -7.19, -4.58, -1.82 };
pub fn highStool(i: usize) d.T {
    return bar.move(stools[i], floor, 2.1);
}
pub fn atCounter(i: usize) bool {
    return i == 0 or i == 3;
}
pub fn supperSeat(top: d.T, side: f32) d.T {
    return top.move(0.18 * side, -2.142, side * 2.317).yaw(if (side > 0) d.pi - 0.21 else 0.125);
}
pub const barLights = [_]d.T{ bar.move(-17.7, 3.18, 0), bar.move(-11.3, 3.18, 0), bar.move(-5.3, 3.18, 0), bar.move(2.72, 3.18, 0) };
pub const backLights = [_]d.T{ tr(-8.25, 2.75, -11.15), tr(-2.25, 2.75, -11.15), tr(-4.06, 2.75, 12.42), tr(-4.27, 2.31, 16.60), tr(-8.78, 2.47, 14.29) };
// The mesh and the frost mask share the same local arch and sill. The
// moonlight sample sits inside the arch, above the lower edge of the pane.
pub const window = struct {
    pub const radius = 1.44;
    pub const spring = 2.39;
    pub const sill = -1.16;
    pub const light = 1.876;
};
pub const westWindows = windows(west + 0.837, 0, d.pi / 2, &.{ -6.2, 2.25, 9.6 });
pub const eastWindows = windows(east - 0.88, 0, -d.pi / 2, &.{ -13.1, 14.75 });
pub const northWindows = windows(0, north + 0.864, 0, &.{ -9.71, 9.7 });
pub const southWindows = windows(0, south - 0.927, d.pi, &.{ -8.25, 1.50 });
pub const panes = westWindows ++ eastWindows ++ northWindows ++ southWindows;
fn windows(comptime x: f32, comptime z: f32, comptime yaw: f32, comptime along: []const f32) [along.len]d.T {
    var result: [along.len]d.T = undefined;
    for (along, 0..) |offset, i| result[i] = tr(if (z == 0) x else offset, 0.124, if (z == 0) offset else z).yaw(yaw);
    return result;
}
pub const sun = v(-0.56, 1, 0.39);
pub const shadowCenter = v(2, 2.90, 2);
pub const shadowExtent = v(18, 6.3, 18);
pub const near = 0.06;
pub const key = bar.move(-0.94, 3.62, 1.28).p;
pub const fill = bar.move(2.32, 2.73, 0.6).p;
pub const tableKey = v(-3.84, 3.3, 1.20);
pub const tableFill = v(4.18, 2.85, -1.80);
