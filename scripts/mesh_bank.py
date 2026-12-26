"""Build indexed mesh ranges and their local-space bounds."""

import math
import struct

# The test in art.zig compares this order to the material IDs in the shaders.
MATERIALS = 'flat wood metal lit ink beam stone leather cloth wax silver ember oak brass foam plaster inlay pane bone enamel'.split()
VERTEX = struct.Struct('<6fIf2H')
COARSE_PREFIXES = (
    'cellar_', 'coopers_', 'rack_', 'tap_stool', 'wax_sconce',
    'guild_stool', 'house_lantern', 'house_chain', 'vintners_tun',
    'orchard_bin', 'cider_case', 'draught_tap', 'guild_banner',
    'riichi_bone', 'riichi_face_',
)


def _coarse_normal(points, face):
    ax, ay, az = points[0]
    bx, by, bz = points[1]
    cx, cy, cz = points[2]
    ux, uy, uz = bx - ax, by - ay, bz - az
    vx, vy, vz = cx - ax, cy - ay, cz - az
    nx = uy * vz - uz * vy
    ny = uz * vx - ux * vz
    nz = ux * vy - uy * vx
    length = math.sqrt(nx * nx + ny * ny + nz * nz)
    if length <= 1e-8:
        return None
    nx /= length
    ny /= length
    nz /= length
    ox = (face[9] + face[12] + face[15]) / 3.0
    oy = (face[10] + face[13] + face[16]) / 3.0
    oz = (face[11] + face[14] + face[17]) / 3.0
    if nx * ox + ny * oy + nz * oz <= 0.2:
        return None
    return (nx, ny, nz)


def _write(path, data):
    if not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)


def bake_meshes(out, triangles, spans, surfaces, record, update=_write):
    vertices = {}
    indices = []
    catalog = []
    paint_ids = [MATERIALS.index(mat) for mat in surfaces]

    def emit(face, points, flat_normal=None):
        paint = face[-1]
        mat = paint_ids[(paint >> 24) & 127]
        # A zero alpha tags faces which receive the instance's dye.
        color = paint & 0xffffff if paint & 0x80000000 else paint | 0xff000000
        for j, p in enumerate(points):
            normal = flat_normal if flat_normal is not None else face[9+3*j:12+3*j]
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
        # Weld sub-pixel details only on repeated props and distant tiles.
        # Quantize whole positions to keep shared edges together, recomputing
        # outward normals and dropping collinear or flipped triangles.
        if name.startswith(COARSE_PREFIXES):
            span = max(b - a for a, b in zip(lo, hi))
            cell = span / (20 if name.startswith('riichi_') else 40) if span > 0 else 0
            coarse_tris = []
            if cell > 0:
                for tri in range(start, end):
                    face = record.unpack_from(triangles, tri * record.size)
                    points = tuple(tuple(round(x / cell) * cell for x in face[3*j:3*j+3]) for j in range(3))
                    if len(set(points)) != 3:
                        continue
                    normal = _coarse_normal(points, face)
                    if normal is not None:
                        coarse_tris.append((face, points, normal))
            if coarse_tris and len(coarse_tris) < int(0.85 * (end - start)):
                for face, points, normal in coarse_tris:
                    emit(face, points, normal)
        center = ','.join(f'{(a+b)*.5:.9g}' for a,b in zip(lo,hi))
        half = ','.join(f'{(b-a)*.5:.9g}' for a,b in zip(lo,hi))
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
