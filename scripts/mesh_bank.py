"""Build indexed mesh ranges and their local-space bounds."""

import struct

# The test in art.zig compares this order to the material IDs in the shaders.
MATERIALS = 'flat wood metal lit ink beam stone leather cloth wax silver ember oak brass foam plaster inlay pane bone enamel'.split()
VERTEX = struct.Struct('<6fIf2H')


def bake_meshes(out, triangles, spans, surfaces, record):
    vertices = {}
    indices = []
    catalog = []
    paint_ids = [MATERIALS.index(mat) for mat in surfaces]
    def emit(face, points):
        paint = face[-1]
        mat = paint_ids[(paint >> 24) & 127]
        # A zero alpha tags faces which receive the instance's dye.
        color = paint & 0xffffff if paint & 0x80000000 else paint | 0xff000000
        for j, p in enumerate(points):
            normal = face[9+3*j:12+3*j]
            uv = face[18+2*j:20+2*j]
            vertex = VERTEX.pack(*p, *normal, color, mat, *uv)
            indices.append(vertices.setdefault(vertex, len(vertices)))

    for name, (start, end) in spans.items():
        first = len(indices)
        lo = [float('inf')]*3
        hi = [float('-inf')]*3
        for offset in range(start, end):
            face = record.unpack_from(triangles, offset * record.size)
            points = (face[:3], face[3:6], face[6:9])
            for p in points:
                for axis, x in enumerate(p):
                    lo[axis] = min(lo[axis], x)
                    hi[axis] = max(hi[axis], x)
            emit(face, points)
        last = len(indices)
        # Weld sub-pixel details only on small repeated background props.
        # Quantize whole positions to keep shared edges together.
        if name.startswith(('cellar_', 'coopers_', 'rack_', 'tap_stool', 'wax_sconce')):
            cell = max(b-a for a, b in zip(lo, hi)) / 40
            for tri in range(start, end):
                face = record.unpack_from(triangles, tri * record.size)
                points = [tuple(round(x / cell)*cell for x in face[3*j:3*j+3]) for j in range(3)]
                if len(set(points)) == 3:
                    emit(face, points)
        center = ','.join(f'{(a+b)*.5:.9g}' for a,b in zip(lo,hi))
        half = ','.join(f'{(b-a)*.5:.9g}' for a,b in zip(lo,hi))
        catalog.append(f'    .{{ .start={first}, .end={last}, .far={len(indices)}, '
                       f'.center=.{{{center}}}, .half=.{{{half}}} }}, // {name}')
    out.joinpath('mesh_vertices.bin').write_bytes(b''.join(vertices))
    out.joinpath('mesh_indices.bin').write_bytes(struct.pack(f'<{len(indices)}I', *indices))
    return [
        'pub const materials = [_][]const u8{'+','.join('"'+s+'"' for s in MATERIALS)+'};',
        'pub const vertices align(4) = @embedFile("mesh_vertices.bin").*;',
        'pub const indices align(4) = @embedFile("mesh_indices.bin").*;',
        'pub const Range = struct {start:u32, end:u32, far:u32, center:[3]f32, half:[3]f32};',
        'pub const catalog = [_]Range{', *catalog, '};',
    ]
