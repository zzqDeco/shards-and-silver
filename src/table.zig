// The Silver Hart tables. The tabletop is in board units. Everything
// below the playing surface is measured in the same room units as the inn.
const inn = @import("inn.zig");
const art = @import("art.zig");
const floor = @import("layout.zig").floor;
const d = @import("draw.zig");
const r = @import("rules.zig");
const T = d.T;
const fl = d.fl;

// A guest stands on the floor, facing the centre of the selected table.
pub fn seat(g: *const r.Game, id: usize) T {
    const stage = r.stage(g);
    const position = g.physicalSeat(id);
    const forward = d.norm(stage.dir(@import("journey.zig").inward(position)));
    return .{ .p = stage.at(r.seats[position]), .x = d.cross(d.Y, forward), .z = forward };
}

// Turn beside the fixed stool, step in front of its cushion and sit back.
pub fn approach(home: T, age: f32) T {
    const cross = d.ease((age - 0.56) / 0.68);
    const turn = d.ease((age - 0.24) / 0.37);
    const step = d.ease((age - 0.59) / 0.28) - d.ease((age - 0.89) / 0.55);
    return home.move(-1.84 * (1 - cross), 0, 0.23 * step - 0.38 * (1 - turn)).yaw((1 - turn) * 1.08);
}

pub fn lobby(index: usize, numbered: bool) void {
    const desk = inn.desks[index];
    const room = T{ .p = desk.stage.p };
    art.draw(room, .hart_trestle);
    for (r.sides) |x| for (r.sides) |z| {
        d.shadow(room.move(x * (inn.tableRadius - 1.01), floor + 0.009, z * 1.135), 0.391, 0.353, 153);
    };
    art.draw(desk.stage, .hart_board);
    // Contact stains on the worn oak follow the original drink placements.
    for (r.maps[0].mugs) |pos| d.shadow(desk.stage.move(pos[0], 0.002, pos[2]), 0.404, 0.397, 47);
    const leather: u32 = if (index == 0) 0x175657 else 0x822831;
    for (desk.chairs()) |seatMark| {
        const p = seatMark.pos;
        @import("hall.zig").stool(d.tr(p[0], p[1], p[2]).yaw(seatMark.yaw).scale(inn.stoolScale), leather);
    }
    if (!numbered) return;
    const tag = desk.stage.move(r.halfW - 1.14, 0.02, 0).yaw(d.pi / 2);
    art.tinted(tag, .table_cartouche, leather);
    for (0..index + 1) |i| {
        const x = (fl(i) - fl(index) * 0.5) * 0.55;
        art.draw(tag.move(x, 0.038, 0), .table_numeral);
    }
}
