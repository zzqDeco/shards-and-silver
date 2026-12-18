// The barkeeper's counterware. Keep recessed shadows underneath each stand.
const art = @import("art.zig");
const layout = @import("layout.zig");
const d = @import("draw.zig");

// One cup, one handle. The innkeeper releases the barrel side just as
// the visitor closes a hand on the opposite side.
pub fn handoff(sit: f32) d.T {
    const reach = d.ease((sit - 0.12) / 0.72);
    return layout.bar.move(-0.81 + 0.27 * reach, 0.766 + 0.048 * @sin(reach * d.pi), -0.258 + 0.676 * reach).yaw(-0.28 - 0.27 * reach);
}

pub fn service() void {
    const rack = layout.rack;
    d.shadow(rack.move(0, 0.003, 0), 1.18, 0.45, 160);
    art.draw(rack, .cup_stand);
    for ([_]u32{ 0x6d848d, 0xbc6944, 0x678089 }, 0..) |color, i| {
        const hook = rack.move((d.fl(i) - 1) * 0.458, 0.879, 0.252);
        art.tinted(hook.roll(0.76 + 0.21 * d.fl(i)).move(-0.18, -0.175, 0), .rack_cup, color);
    }
    art.tinted(rack.move(0.397, 0.14, 0.082).yaw(1.87).scale(0.83), .rack_cup, 0x51635d);
    art.tinted(rack.move(-0.117, 0.14, 0.052).yaw(-0.45).scale(0.81), .pewter_cup, 0xa3b8bb);
    d.shadow(layout.tray.move(0, 0.003, 0), 0.764, 0.508, 155);
    art.draw(layout.tray, .copper_service);
}
