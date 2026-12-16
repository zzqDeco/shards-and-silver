// Host tool. Emit only immutable constants, never a second editable copy.
const d = @import("draw.zig");
const l = @import("layout.zig");
extern fn printf([*:0]const u8, ...) c_int;
fn point(p: d.V) void {
    _ = printf("vec3(%.9g,%.9g,%.9g)", @as(f64, p[0]), @as(f64, p[1]), @as(f64, p[2]));
}
fn vector(name: [*:0]const u8, p: d.V) void {
    _ = printf("const vec3 %s=", name);
    point(p);
    _ = printf(";\n");
}
fn lights(name: [*:0]const u8, list: []const d.T, y: f32) void {
    _ = printf("const vec3 %s[]=vec3[](", name);
    for (list, 0..) |t, i| {
        if (i != 0) _ = printf(",");
        point(t.move(0, y, 0).p);
    }
    _ = printf(");\n");
}
pub fn main() void {
    vector("sunlight", l.sun);
    vector("shadowCenter", l.shadowCenter);
    vector("shadowExtent", l.shadowExtent);
    vector("firePoint", l.firePoint);
    vector("wheelPoint", l.wheel.move(0, 0.537, 0).p);
    vector("barBounce", l.bar.move(0, 0.48, 0).p);
    lights("porch", &l.porch, 0);
    lights("backLights", &l.backLights, 0);
    lights("barLights", &l.barLights, 0);
    lights("panes", &(l.westWindows ++ l.eastWindows ++ l.northWindows ++ l.southWindows), 1.876);
    _ = printf("const float southWall=%.4f,nearPlane=%.5f;\n", @as(f64, l.south), @as(f64, l.near));
    const materials = @typeInfo(d.Mat).@"enum";
    inline for (materials.field_names, materials.field_values) |name, value| {
        _ = printf("const float ");
        for (name) |c| _ = printf("%c", @as(c_int, c - 32));
        _ = printf("=%d.;\n", @as(c_int, value));
    }
    _ = printf("// limits.h\nconstexpr uint32_t maxVertices=%d;\n", @as(c_int, d.vertexLimit));
    _ = printf("// geometry.h\n");
    parts("cup", &shapes.cup);
    parts("shortRelic", &shapes.shortRelic);
    parts("longRelic", &shapes.longRelic);
    _ = printf("// abi.h\n");
    inline for (.{ "Vertex", "Camera", "Frame", "PointerSample", "Input", "Pose", "Hit" }) |name| verify(@field(d, name), name);
    _ = printf("#ifdef SHARDS_TEST\n");
    verify(@import("observation.zig").Probe, "Probe");
    _ = printf("namespace ui { struct Point {float x,y;};\n");
    const ui = @import("ui.zig");
    inline for (@typeInfo(ui).@"struct".decl_names) |name| {
        const value = @field(ui, name);
        if (@TypeOf(value) == ui.Rect) _ = printf("constexpr Point %s={%.0f,%.0f};\n", name.ptr, @as(f64, value.x), @as(f64, value.y));
    }
    _ = printf("constexpr int padThreshold=%d; constexpr Point keys[]={", @as(c_int, ui.padThreshold));
    for (0..12) |i| {
        const key = ui.key(i);
        _ = printf("{%.0f,%.0f},", @as(f64, key.x), @as(f64, key.y));
    }
    _ = printf("}; }\n#endif\n");
}

const shapes = @import("shapes.zig");
fn parts(name: [*:0]const u8, list: []const shapes.Part) void {
    _ = printf("static constexpr Solid %s[]={\n", name);
    for (list) |part| {
        const t = part.frame;
        _ = printf("    {");
        for ([_]d.V{ t.p, t.x, t.y, t.z, part.half }) |v| _ = printf("{%.9ef,%.9ef,%.9ef},", @as(f64, v[0]), @as(f64, v[1]), @as(f64, v[2]));
        _ = printf("%d},\n", @as(c_int, @intFromBool(part.cylinder)));
    }
    _ = printf("};\n");
}

fn verify(comptime T: type, comptime name: []const u8) void {
    _ = printf("static_assert(sizeof(" ++ name ++ ")==%u && alignof(" ++ name ++ ")==%u);\n", @as(c_uint, @sizeOf(T)), @as(c_uint, @alignOf(T)));
    inline for (@typeInfo(T).@"struct".field_names) |field| {
        _ = printf("static_assert(offsetof(" ++ name ++ "," ++ field ++ ")==%u);\n", @as(c_uint, @offsetOf(T, field)));
    }
}
