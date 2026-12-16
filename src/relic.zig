const shapes = @import("shapes.zig");
// Relics of the inn. Local XY is the ornamental face. The low split
// in the board uses the same footprint as the fixed contact in Jolt.
const d = @import("draw.zig");
const T = d.T;
const V = d.V;
const v = d.v;
const s = d.s;
const fl = d.fl;
const Point = [2]f32;

const Style = struct {
    dark: u32,
    cast: u32,
    rim: u32,
    core: u32,
    glow: u32,
    metal: d.Mat,
};
const moon = Style{ .dark = 0x382329, .cast = 0xae6230, .rim = 0xffcd71, .core = 0x055959, .glow = 0x6afde0, .metal = .brass };
const raven = Style{ .dark = 0x22182b, .cast = 0x343555, .rim = 0xc2c3df, .core = 0x951d32, .glow = 0xff9247, .metal = .silver };
const dusk = Style{ .dark = 0x191c3d, .cast = 0x53678a, .rim = 0xb9e1ff, .core = 0x532f92, .glow = 0xda9eff, .metal = .silver };
const amber = Style{ .dark = 0x40221a, .cast = 0x90562d, .rim = 0xffdc85, .core = 0xad6011, .glow = 0xffbf44, .metal = .brass };
const styles = [@import("rules.zig").maxPlayers]Style{ moon, raven, dusk, amber };

pub fn glow(index: usize) u32 {
    return styles[index].glow;
}

fn triangle(a: V, b: V, c: V, tint: u32, mat: d.Mat) void {
    d.quad(a, b, c, c, tint, mat);
}

// Split the oak into short branches tapering to hairlines. A thin warm edge
// catches the light on the side where the varnish has lifted.
fn split(t: T, length: f32, width: f32) void {
    const p = t.at(v(0, 0, width));
    const q = t.at(v(0, 0, -width));
    const a = t.at(v(length * 0.49, 0, -width * 0.41));
    const b = t.at(v(length * 0.52, 0, -width * 1.46));
    const tip = t.at(v(length, 0, width * 0.59));
    d.quad(p, a, b, q, 0x301716, .wood);
    triangle(a, tip, b, 0x301716, .wood);
    triangle(p, t.at(v(0, 0, width * 1.6)), a, 0xdb9555, .wood);
    triangle(a, t.at(v(length * 0.69, 0, -width * 3.7)), b, 0x421f18, .wood);
}

// Tapered cut stones and splinters are independent volumes. Leave wood
// visible between them, even in the low view across the playing surface.
fn fragment(t: T, size: V, color: u32, edge: u32, mat: d.Mat) void {
    const a = t.at(size * v(-0.89, -0.12, 0.83));
    const b = t.at(size * v(-1, -0.09, -0.53));
    const c = t.at(size * v(0.64, -0.08, -1));
    const e = t.at(size * v(1, -0.06, 0.72));
    const peak = t.at(size * v(0.39, 1, -0.15));
    const ridge = t.at(size * v(-0.46, 0.62, 0.45));
    d.quad(a, e, peak, ridge, color, mat);
    triangle(e, c, peak, edge, mat);
    d.quad(c, b, ridge, peak, color, mat);
    triangle(b, a, ridge, edge, mat);
}

fn breach(t: T, len: f32, style: Style) void {
    const root = t.move(-len * 0.325, 0.006, 0);
    d.shadow(root.move(0, -0.002, 0), 0.226, 0.205, 124);
    for ([_]f32{ -2.91, -1.69, -0.89, 0.42, 1.93, 2.53 }, 0..) |angle, i| {
        const scar = root.yaw(angle);
        split(scar, 0.29 + d.rand(i) * 0.22, 0.026);
        fragment(scar.move(0.146, -0.017, 0), v(0.099, 0.067 + d.rand(i) * 0.089, 0.075), 0x63301d, 0xd58a40, .wood);
    }
    // A trail of spalled enamel and magic crystals marks the rest of the
    // contact footprint. The three clusters have different broken profiles.
    for ([_][3]f32{ .{ -0.073, 0.041, 0.91 }, .{ 0.177, -0.041, -0.68 }, .{ 0.396, 0.008, 0.25 } }, 0..) |p, i| {
        const site = t.move(p[0] * len, 0.005, p[1]).yaw(p[2]);
        d.shadow(site.move(0, -0.002, 0), 0.184, 0.133, 82);
        split(site, 0.334, 0.027);
        split(site.yaw(2.84), 0.247, 0.038);
        const profile = ([_]V{ v(0.141, 0.167, 0.087), v(0.113, 0.114, 0.085), v(0.183, 0.168, 0.104) })[i];
        fragment(site.move(0, -0.01, 0), profile, style.cast, style.rim, style.metal);
        fragment(site.move(0.085, -0.008, -0.043).yaw(-1.1), v(0.072, if (i == 1) 0.207 else 0.097, 0.048), style.core, style.glow, .lit);
        fragment(site.move(-0.111, -0.012, 0.06).yaw(1.65), v(0.065, 0.077, 0.055), 0x68311e, 0xc67739, .wood);
    }
}

// Closed convex relief with a continuous chamfer on both faces. Outlines are
// counterclockwise. A pitched copy gives the opposite sweep of a wing.
fn relief(t: T, path: []const Point, depth: f32, style: Style) void {
    var center = d.zero;
    for (path) |p| center += t.at(v(p[0], p[1], 0));
    center /= s(fl(path.len));
    const outer = t.z * s(depth * 0.64);
    const cap = t.z * s(depth);
    var a = t.at(v(path[path.len - 1][0], path[path.len - 1][1], 0));
    for (path) |p| {
        const b = t.at(v(p[0], p[1], 0));
        const ia = d.mix(a, center, 0.26);
        const ib = d.mix(b, center, 0.26);
        d.quad(a - outer, b - outer, b + outer, a + outer, style.dark, .metal);
        d.quad(a + outer, b + outer, ib + cap, ia + cap, style.rim, style.metal);
        d.quad(ia - cap, ib - cap, b - outer, a - outer, style.rim, style.metal);
        triangle(ia + cap, ib + cap, center + cap, style.cast, style.metal);
        triangle(ib - cap, ia - cap, center - cap, style.cast, style.metal);
        a = b;
    }
}

fn jewel(t: T, w: f32, h: f32, z: f32, style: Style) void {
    const a = t.at(v(-w, 0, 0));
    const b = t.at(v(0, -h, 0));
    const c = t.at(v(w, 0, 0));
    const e = t.at(v(0, h, 0));
    const tip = t.at(v(-0.29 * w, 0.15 * h, z));
    triangle(a, b, tip, style.core, .lit);
    triangle(b, c, tip, style.glow, .lit);
    triangle(c, e, tip, 0xfff1ca, .lit);
    triangle(e, a, tip, style.glow, .lit);
}

fn crown(t: T, short: bool, style: Style) void {
    for ([_]T{ t, t.pitch(d.pi) }, 0..) |wing, i| {
        if (short) {
            // Verdigris crescent. Its tips curl inwards around two sockets.
            relief(wing, &.{ .{ 0.711, 0.071 }, .{ 0.947, 0.056 }, .{ 1.012, 0.307 }, .{ 0.896, 0.401 }, .{ 0.795, 0.35 } }, 0.079, style);
            relief(wing, &.{ .{ 0.812, 0.36 }, .{ 1.012, 0.262 }, .{ 1.048, 0.405 }, .{ 0.924, 0.498 }, .{ 0.72, 0.494 } }, 0.087, style);
        } else {
            // Three overlapping pinions with one truncated on the broken side.
            relief(wing, &.{ .{ 0.732, 0.06 }, .{ 0.861, 0.045 }, .{ 0.858, 0.285 }, .{ 0.669, 0.378 } }, 0.059, style);
            relief(wing, &.{ .{ 0.776, 0.132 }, .{ 0.911, 0.1 }, .{ 0.963, 0.379 }, .{ 0.812, 0.473 } }, 0.079, style);
            const tip: Point = if (i == 0) .{ 1.122, 0.546 } else .{ 1.064, 0.423 };
            relief(wing, &.{ .{ 0.886, 0.209 }, .{ 1.017, 0.259 }, tip, .{ 0.938, 0.45 } }, 0.092, style);
        }
        const setting = if (short) wing.move(0.926, 0.388, 0) else wing.move(0.994, 0.367, 0).roll(0.97);
        for ([_]T{ setting, setting.pitch(d.pi) }) |face| {
            if (short) {
                jewel(face.move(0, 0, 0.087), 0.077, 0.056, 0.026, style);
            } else {
                jewel(face.move(0, 0, 0.092), if (i == 0) 0.081 else 0.047, 0.021, 0.013, style);
            }
        }
    }
    relief(t, &.{ .{ 0.653, 0 }, .{ 0.773, -0.159 }, .{ 0.913, -0.142 }, .{ 1.008, 0 }, .{ 0.913, 0.142 }, .{ 0.773, 0.159 } }, 0.109, style);
    for ([_]T{ t, t.pitch(d.pi) }) |face| {
        const socket = face.move(shapes.socket, 0, 0.108);
        // A beaded bezel follows the raised rim on both faces.
        for (0..8) |n| {
            const stud = socket.roll((fl(n) + 0.5) * d.pi / 4).move(0.127, 0, -0.002);
            d.cyl(stud.pitch(d.pi / 2), 0.017, 0.022, 6, style.rim, style.metal);
        }
        if (short) {
            d.cyl(socket.pitch(d.pi / 2), 0.119, 0.022, 10, 0x114349, .metal);
            jewel(socket.move(0, 0, 0.012), 0.106, 0.091, 0.053, style);
        } else {
            d.box(socket.roll(d.pi / 4), 0.187, 0.187, 0.021, 0xae5a2c, .brass);
            jewel(socket.move(0, 0, 0.012), 0.113, 0.118, 0.049, style);
        }
        // Worn enamel in the recess, and two nicks in the bright ridge.
        for ([_]f32{ -1, 1 }) |side| {
            const patina = face.move(0.87, side * 0.242, 0.077);
            d.box(patina.roll(-side * 0.27), 0.028, 0.127, 0.009, style.dark, .metal);
            d.box(patina.move(-0.031, side * 0.011, 0.001).roll(-side * 0.253), 0.009, 0.082, 0.008, style.rim, style.metal);
            d.box(patina.move(0.024, side * 0.044, 0.001).roll(side * 0.398), 0.042, 0.012, 0.009, style.cast, .metal);
        }
    }
}

// Each section is authored on both edges so that bites interrupt the
// silhouette, with exposed light facets set against the darker patina.
fn enamel(t: T, short: bool, style: Style) void {
    const jade = [_][3]f32{
        .{ -0.12, -0.111, 0.097 }, .{ 0.11, -0.158, 0.121 },  .{ 0.195, -0.18, 0.206 },
        .{ 0.231, -0.076, 0.193 }, .{ 0.25, -0.124, 0.197 },  .{ 0.358, -0.16, 0.221 },
        .{ 0.381, -0.222, 0.076 }, .{ 0.421, -0.226, 0.146 }, .{ 0.49, -0.245, 0.129 },
        .{ 0.548, -0.126, 0.198 }, .{ 0.644, -0.189, 0.238 }, .{ 0.726, -0.218, 0.21 },
        .{ 0.816, -0.157, 0.144 },
    };
    const ash = [_][3]f32{
        .{ -0.1, -0.073, 0.045 },  .{ 0.114, -0.123, 0.169 }, .{ 0.189, -0.132, 0.077 },
        .{ 0.237, -0.144, 0.147 }, .{ 0.38, -0.192, 0.177 },  .{ 0.456, -0.063, 0.16 },
        .{ 0.483, -0.138, 0.184 }, .{ 0.576, -0.176, 0.087 }, .{ 0.633, -0.182, 0.205 },
        .{ 0.707, -0.107, 0.182 }, .{ 0.819, -0.131, 0.108 },
    };
    const sections: []const [3]f32 = if (short) &jade else &ash;
    const colors = if (short) [_]u32{ 0x659b9b, 0x254655, 0x273340, 0x457278, 0xb0cbd0 } else [_]u32{ 0x8d89a6, 0x44416b, 0x2e1d39, 0x73749b, 0xd7d6f6 };
    for ([_]f32{ 1, -1 }) |side| {
        var last: [6]V = undefined;
        for (sections, 0..) |p, i| {
            const x = p[0];
            const face = [_]V{
                t.at(v(x, p[1], 0)),                   t.at(v(x, p[1] * 0.71, side * 0.041)),
                t.at(v(x, -0.038, side * 0.064)),      t.at(v(x, 0.038, side * 0.064)),
                t.at(v(x, p[2] * 0.71, side * 0.041)), t.at(v(x, p[2], 0)),
            };
            if (i > 0) {
                const a = if (side > 0) last else face;
                const b = if (side > 0) face else last;
                for (colors, 0..) |c, k| d.quad(a[k], b[k], b[k + 1], a[k + 1], c, if (k == 0 or k == 4) .silver else .metal);
            }
            last = face;
        }
    }
    for ([_]T{ t, t.pitch(d.pi) }) |face| {
        const vein = face.move(0.511, 0, 0.066);
        // Offset the traceries so they taper into the fractured edge.
        for ([_]f32{ -1, 1 }) |side| {
            for (0..4) |i| {
                const a = vein.move(-0.212 + 0.104 * fl(i), side * (0.046 + 0.011 * fl(i)), -0.007);
                d.box(a.roll(0.34 * side), 0.073, 0.016, 0.01, style.rim, style.metal);
                d.box(a.move(0.011, 0.013 * side, 0).roll(-0.28 * side), 0.044, 0.009, 0.012, style.cast, style.metal);
            }
        }
        d.box(vein, 0.374, 0.013, 0.006, style.glow, .lit);
        for (0..3) |i| {
            const p = vein.move(fl(i) * 0.111 - 0.11, 0, 0.004);
            d.box(p.roll(d.pi / 4), 0.067, 0.067, 0.009, style.dark, .metal);
            jewel(p.move(0, 0, 0.005), 0.034, 0.036, 0.011, style);
        }
    }
}

fn binding(t: T, short: bool, style: Style) void {
    const ring = t.roll(-d.pi / 2);
    d.cyl(ring.move(0, 1.115, 0), 0.062, 0.41, 9, if (short) 0x321c26 else 0x1b192e, .leather);
    for ([_]f32{ 0.972, 1.259 }) |x| d.cyl(ring.move(0, x, 0), 0.083, 0.047, 10, style.rim, style.metal);
    // One helical strip with a bright edge along the worn leather.
    var a = t.at(v(0.976, 0.068, 0));
    for (1..41) |i| {
        const angle = fl(i) * d.pi / 4;
        const b = t.at(v(0.976 + fl(i) * 0.0061, 0.068 * @cos(angle), 0.068 * @sin(angle)));
        const w = t.x * s(0.032);
        const e = t.x * s(0.009);
        d.quad(a, b, b + w, a + w, if (short) 0x7a3840 else 0x4c4479, .leather);
        d.quad(a + w, b + w, b + w + e, a + w + e, if (short) 0xc08349 else 0x917797, style.metal);
        a = b;
    }
    if (short) {
        d.tube(ring.move(0, 1.31, 0), 0.075, 0.132, 0.091, 9, style.rim, style.metal);
        d.tube(ring.move(0, 1.401, 0), 0.132, 0.067, 0.091, 9, style.cast, style.metal);
        d.cyl(ring.move(0, 1.356, 0), 0.132, 0.029, 9, style.core, .lit);
        d.tube(ring.move(0, 1.466, 0), 0.07, 0.024, 0.047, 7, style.glow, .lit);
    } else {
        relief(t, &.{ .{ 1.237, 0 }, .{ 1.344, -0.132 }, .{ 1.501, 0 }, .{ 1.344, 0.132 } }, 0.079, style);
        for ([_]T{ t, t.pitch(d.pi) }) |face| jewel(face.move(1.357, 0, 0.08), 0.086, 0.071, 0.029, style);
    }
}

// The raised jewel is the common attachment point for the belt and glove.
pub fn anchor(t: T, len: f32) V {
    return shapes.ornament(shapes.base(t, len), len).at(v(shapes.socket, 0, 0));
}

pub fn draw(t: T, index: usize, landed: bool) void {
    const len = @import("rules.zig").shardWidths[index];
    const short = shapes.small(len);
    const style = styles[index];
    const foot = shapes.base(t, len);
    if (landed) breach(foot, len, style);
    const axis = shapes.ornament(foot, len);
    enamel(axis, short, style);
    crown(axis, short, style);
    binding(axis, short, style);
}
