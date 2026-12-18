"""Bake the game's Blender GLBs into a platform-local Zig module and Vulkan atlas."""
import json
import math
import re
import struct
import subprocess
import sys
from pathlib import Path

from poses import bake_clips

ART = Path(__file__).resolve().parents[1] / 'src/art'
# Flat-shaded triangle. Three positions, one normal, three UV pairs, tint + surface.
TRIANGLE = struct.Struct('<12f6HI')


class Model:
    def __init__(self, path):
        glb = path.read_bytes()
        magic, version, length, size, tag = struct.unpack_from('<4sIII4s', glb)
        if (magic, version, length, tag) != (b'glTF', 2, len(glb), b'JSON'):
            raise ValueError(f'Invalid glTF 2 container in {path}')
        self.doc = json.loads(glb[20:20+size])
        size_bytes, tag = struct.unpack_from('<I4s', glb, size+20)
        self.data = glb[size+28:]
        if tag != b'BIN\0' or len(self.data) != size_bytes:
            raise ValueError(f'Invalid binary chunk in {path}')
        atlas, = self.doc['images']
        if self.view(atlas['bufferView']) != (ART / 'patina.png').read_bytes():
            raise ValueError(f'Reload the shared atlas in {path.stem}.blend and export again')

    def view(self, index):
        view = self.doc['bufferViews'][index]
        start = view.get('byteOffset', 0)
        return self.data[start:start + view['byteLength']]

    def values(self, index):
        # Blender's uncompressed, non-interleaved accessors only.
        a = self.doc['accessors'][index]
        count = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[a['type']]
        fmt = {5121: 'B', 5123: 'H', 5125: 'I', 5126: 'f'}[a['componentType']]
        row = struct.Struct('<' + fmt * count)
        start = a.get('byteOffset', 0)
        view = self.doc['bufferViews'][a['bufferView']]
        if view.get('byteStride', row.size) != row.size or 'sparse' in a:
            raise ValueError('Use dense, non-interleaved buffers')
        data = self.view(a['bufferView'])[start:start + row.size * a['count']]
        values = list(row.iter_unpack(data))
        if a.get('normalized'):
            scale = {'H': 65535, 'B': 255}[fmt]
            return [tuple(v / scale for v in p) for p in values]
        return values


def srgb(v):
    return round(255 * (12.92 * v if v <= .0031308 else 1.055 * v ** (1 / 2.4) - .055))


def pack(model, primitive, surfaces, output):
    if primitive.get('mode', 4) != 4:
        raise ValueError('Only triangle primitives are supported')
    material = model.doc['materials'][primitive['material']]['name']
    name = material.lstrip('@')
    layer = surfaces.setdefault(name, len(surfaces))
    if material.startswith('@'):
        layer |= 128
    p, n, uv, col = (model.values(primitive['attributes'][k])
                     for k in ('POSITION', 'NORMAL', 'TEXCOORD_0', 'COLOR_0'))
    pixels = [(round(u * 65535), round(v * 65535)) for u, v in uv]
    if (0, 0) in pixels:
        raise ValueError('UV zero is reserved for untextured geometry')
    palette = {}
    indices = [i for i, in model.values(primitive['indices'])]
    for k in range(0, len(indices), 3):
        a, b, c = indices[k:k + 3]
        if col[a] != col[b] or col[b] != col[c]:
            raise ValueError('Each flat facet must use one vertex colour')
        if col[a] not in palette:
            red, green, blue, _ = map(srgb, col[a])
            palette[col[a]] = red | green << 8 | blue << 16 | layer << 24
        if not math.isclose(sum(v*v for v in n[a]), 1, abs_tol=.001):
            raise ValueError('Invalid normal in ' + material)
        output.extend(TRIANGLE.pack(*p[a], *p[b], *p[c], *n[a],
                                    *pixels[a], *pixels[b], *pixels[c], palette[col[a]]))


def update(path, data):
    if not path.exists() or path.read_bytes() != data:
        path.write_bytes(data)


def texture(out):
    # Use the host ImageIO decoder. The input atlas is RGB8 without alpha.
    bmp = out / 'patina.bmp'
    subprocess.run(['sips', '-s', 'format', 'bmp', ART/'patina.png', '--out', bmp],
                   stdout=subprocess.DEVNULL, check=True)
    blob = bmp.read_bytes()
    start, _, width, height, planes, bits, encoding = struct.unpack_from('<IIiiHHI', blob, 10)
    if (width, abs(height), planes, bits, encoding) != (256, 256, 1, 24, 0):
        raise ValueError('Expected the 256 by 256 RGB atlas')
    rows = ['static constexpr uint8_t artPixels[] = {']
    for y in range(256):
        i = start + (y if height < 0 else 255-y) * width * 3
        row = struct.iter_unpack('BBB', blob[i:i+width*3])
        rows.append(''.join(f'{r},{g},{b},255,' for b, g, r in row))
    update(out/'art_pixels.h', ('\n'.join(rows)+'\n};\n').encode())


def bake(out):
    out.mkdir(exist_ok=True, parents=True)
    surfaces, spans = {}, {}
    triangles = bytearray()
    animations = []
    for asset in sorted(ART.glob('*.glb')):
        model = Model(asset)
        # Object translations lay parts out in the editor. Game transforms and
        # bone sockets place these same mesh-local vertices in the world.
        for mesh in model.doc['meshes']:
            name = mesh['name']
            if not re.fullmatch('[a-z][a-z_0-9]*', name) or name in spans:
                raise ValueError('Invalid or duplicate mesh name ' + name)
            start = len(triangles) // TRIANGLE.size
            for primitive in mesh['primitives']:
                pack(model, primitive, surfaces, triangles)
            spans[name] = (start, len(triangles) // TRIANGLE.size)
        if model.doc.get('animations'):
            animations.append(bake_clips(model, asset.stem))
    bank = [
        'pub const Id = enum { ' + ','.join(spans) + ' };',
        'pub const surfaces = [_][]const u8{' + ','.join(map(json.dumps, surfaces)) + '};',
        'pub const spans = [_][2]usize{',
        *(f'    .{{ {a}, {b} }}, // {name}' for name, (a, b) in spans.items()),
        '};',
        'pub const triangles align(4) = @embedFile("triangles.bin").*;',
        *animations,
    ]
    update(out/'triangles.bin', triangles)
    update(out/'collection.zig', ('\n'.join(bank) + '\n').encode())
    texture(out)
    print(f'Art: {len(spans)} meshes, {len(triangles)//TRIANGLE.size} triangles, {len(animations)} rigs')


if __name__ == '__main__':
    bake(Path(sys.argv[1]))
