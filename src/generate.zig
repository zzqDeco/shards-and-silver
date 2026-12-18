// Host tool. Emit only immutable constants, never a second editable copy.
const d = @import("draw.zig");
const l = @import("layout.zig");
extern fn printf([*:0]const u8, ...) c_int;
fn targets(name: [*:0]const u8, count: usize, comptime rect: fn (usize) @import("ui.zig").Rect) void {
    _ = printf("constexpr Point %s[]={", name);
    for (0..count) |i| {
        const area = rect(i);
        _ = printf("{%.0f,%.0f},", @as(f64, area.x), @as(f64, area.y));
    }
    _ = printf("};\n");
}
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
    projection();
    vector("sunlight", l.sun);
    vector("shadowCenter", l.shadowCenter);
    vector("shadowExtent", l.shadowExtent);
    vector("firePoint", l.firePoint);
    vector("wheelPoint", l.wheelPoint);
    vector("barBounce", l.barBounce);
    vector("barFacing", l.bar.z);
    lights("porch", &l.porch, 0);
    lights("backLights", &l.backLights, 0);
    lights("barLights", &l.barLights, 0);
    lights("panes", &l.panes, l.window.light);
    _ = printf("const float paneRadius=%.9g,paneSpring=%.9g,paneSill=%.9g;\n", @as(f64, l.window.radius), @as(f64, l.window.spring - l.window.light), @as(f64, l.window.sill - l.window.light));
    _ = printf("const float roomFloor=%.9g,southWall=%.9g,nearPlane=%.9g;\n", @as(f64, l.floor), @as(f64, l.south), @as(f64, l.near));
    const materials = @typeInfo(d.Mat).@"enum";
    inline for (materials.field_names, materials.field_values) |name, value| {
        _ = printf("const float ");
        for (name) |c| _ = printf("%c", @as(c_int, c - 32));
        _ = printf("=%d.;\n", @as(c_int, value));
    }
    _ = printf("// limits.h\nconstexpr uint32_t maxVertices=%d;\n", @as(c_int, d.vertexLimit));
    _ = printf("constexpr uint32_t maxInstances=%d;\n", @as(c_int, d.instanceLimit));
    _ = printf("// geometry.h\n");
    parts("cup", &shapes.cup);
    parts("relic", &shapes.relic);
    _ = printf("// abi.h\n");
    inline for (.{ "Vertex", "MeshBank", "Instance", "Batch", "Camera", "Frame", "PointerSample", "Input", "Pose", "Hit" }) |name| verify(@field(d, name), name);
    _ = printf("// probe_abi.h\n#ifdef SHARDS_TEST\n");
    verify(@import("observation.zig").Probe, "Probe");
    _ = printf("namespace ui { struct Point {float x,y;};\n");
    const ui = @import("ui.zig");
    inline for (@typeInfo(ui).@"struct".decl_names) |name| {
        const value = @field(ui, name);
        if (@TypeOf(value) == ui.Rect) _ = printf("constexpr Point %s={%.0f,%.0f};\n", name.ptr, @as(f64, value.x), @as(f64, value.y));
    }
    _ = printf("constexpr int padThreshold=%d;\n", @as(c_int, ui.padThreshold));
    targets("keys", 12, ui.key);
    targets("tables", 4, ui.found);
    targets("codeSlots", 9, ui.codeSlot);
    _ = printf("}\n#endif\n");
    constants();
}

fn touchMenu() void {
    const routing = @import("game_input.zig");
    const ui = @import("ui.zig");
    _ = printf("// touch_menu.h\nnamespace touch_menu {\nconstexpr uint32_t anywhere=%uu;\n", routing.anywhere);
    _ = printf("struct Target {uint32_t bit; float left,top,right,bottom;};\nconstexpr Target targets[]={\n");
    inline for (@typeInfo(routing.Button).@"enum".field_names) |name| {
        const button = @field(routing.Button, name);
        const b = @field(ui, name).bounds(true);
        _ = printf("    {%uu,%.9ef,%.9ef,%.9ef,%.9ef},\n", routing.bit(button), @as(f64, b[0]), @as(f64, b[1]), @as(f64, b[2]), @as(f64, b[3]));
    }
    _ = printf("}; }\n");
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

const account = @import("account_types.zig");
const wire = @import("wire.zig");
const view = @import("viewport.zig");
const fontColumns = 50;

fn projection() void {
    _ = printf("const vec2 viewSize=vec2(%d.,%d.),renderSize=vec2(%d.,%d.);\n", @as(c_int, view.width), @as(c_int, view.height), @as(c_int, view.fullWidth), @as(c_int, view.fullHeight));
    _ = printf("const vec2 viewCenter=viewSize*.5,viewScale=viewSize/renderSize;\n");
    _ = printf("const float fontColumns=%d.;\n", @as(c_int, fontColumns));
}

// Keep native spellings independent of the Zig field names. These exhaustive
// switches require every new status to have an explicit native counterpart.
fn editorEnums() void {
    _ = printf("namespace login_ui {\nenum Page : int {\n");
    inline for (@typeInfo(account.Page).@"enum".field_names) |name| {
        const page = @field(account.Page, name);
        const cpp: [*:0]const u8 = switch (page) {
            .login => "Login",
            .register => "Register",
            .recover => "Recover",
        };
        _ = printf("    %s = %d,\n", cpp, @backingInt(page));
    }
    _ = printf("};\nenum Status : int {\n");
    inline for (@typeInfo(account.Status).@"enum".field_names) |name| {
        const status = @field(account.Status, name);
        const cpp: [*:0]const u8 = switch (status) {
            .ready => "Ready",
            .sending => "Sending",
            .name => "InvalidName",
            .password => "InvalidPassword",
            .code => "InvalidCode",
            .denied => "Denied",
            .busy => "SlowDown",
            .offline => "Offline",
            .receipt => "SaveCode",
            .logout_failed => "LogoutUnconfirmed",
            .restoring => "Restoring",
            .retry_restore => "RetryRestore",
            .session_only => "SessionOnly",
            .clear_failed => "ClearFailed",
            .save_failed => "SaveFailed",
        };
        _ = printf("    %s = %d,\n", cpp, @backingInt(status));
    }
    _ = printf("};\n}\n");
}

fn constants() void {
    touchMenu();
    _ = printf("// game_constants.h\n#pragma once\n#include <stdint.h>\nnamespace view_size {\n");
    inline for (.{ "width", "height", "fullWidth", "fullHeight", "cx", "cy" }) |name|
        _ = printf("constexpr int " ++ name ++ "=%d;\n", @as(c_int, @field(view, name)));
    _ = printf("}\nnamespace ui_font { constexpr uint32_t columns=%d; }\n", @as(c_int, fontColumns));
    _ = printf("namespace wire {\nconstexpr uint8_t version=%d;\n", @as(c_int, wire.version));
    inline for (.{ "moveBytes", "snapshotBytes", "accountBytes" }) |name|
        _ = printf("constexpr unsigned " ++ name ++ "=%d;\n", @as(c_int, @field(wire, name)));
    _ = printf("}\n");
    editorEnums();

    _ = printf("// wire.go\n// Code generated by scripts/generate.sh from src/wire.zig. DO NOT EDIT.\n\npackage main\n\nconst (\n");
    _ = printf("\tprotocolVersion = %d\n", @as(c_int, wire.version));
    inline for (.{ "moveBytes", "snapshotBytes", "accountBytes", "roleOffset" }) |name|
        _ = printf("\t%-15s = %d\n", @as([*:0]const u8, name), @as(c_int, @field(wire, name)));
    _ = printf(")\n");
}
