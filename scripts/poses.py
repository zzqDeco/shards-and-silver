"""Read the two rigid Blender armatures. Blender samples keys at export time."""
import math

ZERO = (0, 0, 0)
IDENTITY = (0, 0, 0, 1)


def matrix(position, rotation):
    x, y, z, w = rotation
    return (
        (1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w), position[0]),
        (2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w), position[1]),
        (2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y), position[2]),
        (0, 0, 0, 1),
    )


def multiply(a, b):
    cols = list(zip(*b))
    return tuple(tuple(sum(x*y for x, y in zip(row, col)) for col in cols) for row in a)


def inverse(m):
    # Rigid bone offsets have orthogonal axes and no scale.
    return tuple((*axis[:3], -sum(a * b[3] for a, b in zip(axis, m[:3])))
                 for axis in list(zip(*m))[:3]) + ((0, 0, 0, 1),)


def literal(m):
    def vector(v):
        return '.{' + ','.join(format(f, '.8g') if f else '0' for f in v[:3]) + '}'
    return '.{' + ','.join(vector(axis) for axis in zip(*m)) + '}'


def bake_clips(model, name):
    nodes = model.doc['nodes']
    tracks = {}
    for anim in model.doc['animations']:
        for channel in anim['channels']:
            node, prop = (channel['target'][k] for k in ('node', 'path'))
            sampler = anim['samplers'][channel['sampler']]
            times = model.values(sampler['input'])
            values = model.values(sampler['output'])
            if prop == 'scale':
                if any(abs(x-1) > .00001 for v in values for x in v):
                    raise ValueError('Apply scale before rigging')
                continue
            tracks[node, prop] = {round(t[0] * 24): v for t, v in zip(times, values)}

    def transform(idx, frame, delta=False):
        def sample(prop, base):
            keys = tracks.get((idx, prop))
            if not keys:
                return nodes[idx].get(prop, base)
            if frame in keys:
                return keys[frame]
            first = next(iter(keys.values()))
            if any(math.dist(v, first) > .00001 for v in keys.values()):
                raise ValueError(f'Missing baked key in {nodes[idx]["name"]} at {frame}')
            return first
        p = sample('translation', ZERO)
        if delta:
            # Head and chest attachment points already follow the live character.
            p = tuple(x-y for x, y in zip(p, nodes[idx].get('translation', ZERO)))
        return matrix(p, sample('rotation', IDENTITY))

    if name == 'people':
        bones = {n['name']: i for i, n in enumerate(nodes) if (i, 'rotation') in tracks and 'mesh' not in n}
        rows = ['pub const Track = enum { ' + ','.join(bones) + ' };',
                'pub const tracks = [_][49][4][3]f32{']
        for i in bones.values():
            rows.append('.{' + ','.join(literal(transform(i, f, True)) for f in range(0, 145, 3)) + '},')
        return '\n'.join(rows + ['};'])

    if name != 'hands':
        raise ValueError(f'Unknown armature {name}')
    # A child's local transform is expressed between bone pivots. The rigid
    # meshes have their own bind offsets. Cancel the parent offset first.
    parent = {i: j for j, n in enumerate(nodes) for i in n.get('children', [])}
    meshes = {parent[i]: i for i, n in enumerate(nodes) if 'mesh' in n}
    rows = ['pub fn hand(id: Id, at: usize) [4][3]f32 {', '    return switch (id) {']
    for joint, item in meshes.items():
        poses = []
        for f in (1, 9, 17, 25, 33, 41, 49):
            m = multiply(transform(joint, f), transform(item, f))
            if parent[joint] in meshes:
                m = multiply(inverse(transform(meshes[parent[joint]], f)), m)
            poses.append(literal(m))
        rows.append('        .' + nodes[item]['name'] + ' => ([_][4][3]f32{' + ','.join(poses) + '})[at],')
    return '\n'.join(rows + ['        else => unreachable,', '    };', '}'])
