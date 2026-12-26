"""Build indexed, flat-shaded mesh ranges and their local-space bounds."""

import math
import struct

# The test in art.zig compares this order to the material IDs in the shaders.
MATERIALS = 'flat wood metal lit ink beam stone leather cloth wax silver ember oak brass foam plaster inlay pane'.split()
VERTEX = struct.Struct('<6fIf2H')
LOD_PREFIXES = (
    'cellar_', 'coopers_', 'rack_', 'tap_stool', 'wax_sconce',
    'guild_stool', 'house_lantern', 'house_chain', 'vintners_tun',
    'orchard_bin', 'cider_case', 'draught_tap', 'guild_banner',
)


def _write(path, data):
    if not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)


def bake_meshes(out, triangles, spans, surfaces, record, update=_write):
    vertices = {}
    indices = []
    catalog = []
    paint_ids = [MATERIALS.index(mat) for mat in surfaces]

    def emit(face, points, normal=None):
        paint = face[-1]
        mat = paint_ids[(paint >> 24) & 127]
        # A zero alpha tags faces which receive the instance's dye.
        color = paint & 0xffffff if paint & 0x80000000 else paint | 0xff000000
        n = face[9:12] if normal is None else normal
        for j, p in enumerate(points):
            uv = face[12+2*j:14+2*j]
            vertex = VERTEX.pack(*p, *n, color, mat, *uv)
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
        # Weld sub-pixel details only on repeated background props.
        # Quantize whole positions to keep shared edges together, recomputing
        # normals and dropping degenerate or flipped triangles.
        if name.startswith(LOD_PREFIXES):
            cell = max(b-a for a, b in zip(lo, hi)) / 40
            coarse = []
            for tri in range(start, end):
                face = record.unpack_from(triangles, tri * record.size)
                points = [tuple(round(x / cell)*cell for x in face[3*j:3*j+3]) for j in range(3)]
                if len(set(points)) < 3:
                    continue
                p0, p1, p2 = points
                e1 = (p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2])
                e2 = (p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2])
                nx = e1[1] * e2[2] - e1[2] * e2[1]
                ny = e1[2] * e2[0] - e1[0] * e2[2]
                nz = e1[0] * e2[1] - e1[1] * e2[0]
                length = math.sqrt(nx * nx + ny * ny + nz * nz)
                if length <= 1e-8:
                    continue
                inv = 1.0 / length
                new_n = (nx * inv, ny * inv, nz * inv)
                orig_n = face[9:12]
                if new_n[0] * orig_n[0] + new_n[1] * orig_n[1] + new_n[2] * orig_n[2] <= 0.2:
                    continue
                coarse.append((face, points, new_n))
            if coarse and len(coarse) <= (end - start) * 0.85:
                for face, points, new_n in coarse:
                    emit(face, points, new_n)
        center = ','.join(f'{(a+b)*.5:.9g}' for a, b in zip(lo, hi))
        half = ','.join(f'{(b-a)*.5:.9g}' for a, b in zip(lo, hi))
        catalog.append(f'    .{{ .start={first}, .end={last}, .far={len(indices)}, '
                       f'.center=.{{{center}}}, .half=.{{{half}}} }}, // {name}')
    update(out / 'mesh_vertices.bin', b''.join(vertices))
    update(out / 'mesh_indices.bin', struct.pack(f'<{len(indices)}I', *indices))
    return [
        'pub const materials = [_][]const u8{'+','.join('"'+s+'"' for s in MATERIALS)+'};',
        'pub const vertices align(4) = @embedFile("mesh_vertices.bin").*;',
        'pub const indices align(4) = @embedFile("mesh_indices.bin").*;',
        'pub const Range = struct {start:u32, end:u32, far:u32, center:[3]f32, half:[3]f32};',
        'pub const catalog = [_]Range{', *catalog, '};',
    ]
