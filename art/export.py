"""Export a game or study .blend in Blender 4.5 with Run Script."""
from pathlib import Path
import bpy

path = Path(bpy.data.filepath)
if path.parent.name == 'studies' and path.parent.parent.name == 'art' and path.suffix == '.blend':
    output = path.with_suffix('.glb')
elif path.parent.name == 'art' and path.suffix == '.blend':
    output = path.parents[1] / 'src/art' / (path.stem + '.glb')
else:
    raise ValueError("Save the source in art/ before export")
scene = bpy.context.scene
scene.frame_set(scene.frame_start)
bpy.ops.export_scene.gltf(
    filepath=str(output), export_format='GLB', export_yup=True,
    export_vertex_color='ACTIVE', export_texcoords=True,
    export_animations=any(o.type == 'ARMATURE' for o in scene.objects),
    export_animation_mode='SCENE', export_frame_range=True,
    export_frame_step=3 if path.stem == 'people' else 1,
    export_force_sampling=True, export_extras=False,
    export_cameras=False, export_lights=False,
)
