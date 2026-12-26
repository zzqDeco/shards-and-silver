// The barkeeper's counterware. Keep recessed shadows underneath each stand.
const art = @import("art.zig");
const layout = @import("layout.zig");
const d = @import("draw.zig");
const m = @import("models.zig");
const T = d.T;

pub const pourStart = 0.78;
pub const pourEnd = 1.39;
pub const slideStart = 1.59;
pub const slideEnd = 2.19;
pub const pitcher = layout.tray.move(0.12, 0.089, -0.081).yaw(-0.32).scale(1.22);
const spout = d.v(-0.516, 0.86, 0);

fn span(t: f32, begin: f32, end: f32) f32 {
    return d.ease((t - begin) / (end - begin));
}

pub fn drink(t: f32) T {
    const lift = span(t, 0.24, 0.68);
    const lower = span(t, pourEnd, slideStart);
    const slide = span(t, slideStart, slideEnd);
    return layout.bar.move(-0.87 + 0.93 * lift + 0.63 * slide, 0.765 + 0.095 * (lift - lower), 0.17 - 0.23 * lift + 0.49 * slide)
        .yaw(-0.28 + 0.15 * slide);
}

// Rotate about the lip of the spout. The right hand follows the same
// rigid handle on the way up, during the pour and back onto the tray.
pub fn jug(t: f32) T {
    const lift = span(t, 0.27, pourStart) - span(t, pourEnd, 1.99);
    if (lift == 0) return pitcher;
    const tilt = span(t, 0.54, pourStart) - span(t, pourEnd, 1.64);
    var result = layout.bar.yaw((0.116 - 0.32) * (1 - lift)).roll(0.82 * tilt).scale(pitcher.y[1]);
    const end = drink(pourStart).move(0.10, 0.74, -0.04).p;
    const arc = d.Y * d.s(0.27 * @sin(lift * d.pi));
    result.p = d.mix(pitcher.at(spout), end, lift) + arc - result.dir(spout);
    return result;
}

pub fn ewer(t: T) void {
    art.tinted(t.scale(0.95), .cellar_decanter, 0xdc7a41);
}

pub fn serve(t: f32) void {
    const pot = jug(t);
    const cup = drink(t);
    const fill = span(t, pourStart + 0.06, pourEnd + 0.06);
    if (t > 0.27 and t < 1.99) ewer(pot);
    m.tankard(cup, fill);
    const mark = layout.bar.move(0, 0.284, 0);
    d.shadow(.{ .p = d.v(cup.p[0], mark.p[1], cup.p[2]) }, 0.393, 0.393, 84);
    // The stream leaves the spout before reaching the surface. At the
    // end let the tail fall away while the brim straightens.
    const lead = d.clamp((t - pourStart) / 0.08);
    const tail = d.clamp((t - pourEnd) / 0.08);
    if (lead <= tail) return;
    const lip = pot.at(spout);
    const surface = cup.move(-0.06, 0.40 - 0.771 * (1 - fill), 0).p;
    const delta = surface - lip;
    const radius = 0.043 + 0.006 * @sin(45 * t);
    var last = lip + delta * d.v(tail, tail * tail, tail);
    for (1..9) |i| {
        const u = tail + (lead - tail) * d.fl(i) / 8;
        const p = lip + delta * d.v(u, u * u, u);
        const axis = d.norm(p - last);
        const z = d.norm(d.cross(d.Z, axis));
        const stream = T{ .p = (last + p) * d.s(0.5), .x = d.cross(axis, z), .y = axis, .z = z };
        const h = @sqrt(d.dot(p - last, p - last));
        d.tube(stream, radius, radius * 0.95, h + 0.006, 7, 0xf69f30, .wax);
        d.cyl(stream.move(0, 0, radius * 0.89), 0.009, h + 0.007, 5, 0xffdc87, .lit);
        last = p;
    }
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
