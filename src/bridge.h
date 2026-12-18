#pragma once
#include <stdint.h>
#include <stddef.h>
struct Vertex { float p[3], n[3]; uint32_t rgba; float kind; uint16_t uv[2]; };
struct MeshBank {
    const Vertex *vertices;
    const uint32_t *indices;
    uint32_t vertexCount,indexCount;
};
struct Instance { float x[3], y[3], z[3], p[3]; uint32_t rgba; float blend[4], dx[4], dy[4], dz[4]; };
struct Batch { uint32_t firstIndex,indexCount,firstInstance,instanceCount,passes; };
struct Camera { float eye[4], right[4], up[4], front[4], key[4], fill[4]; };
struct Frame {
    Vertex *vertices;
    uint32_t count, split;
    Camera camera;
    int quit,mouseLook,walkTouch;
    uint32_t menuMask;
    const char *failure;
    const Instance *instances;
    const Batch *batches;
    uint32_t instanceCount,batchCount;
};
struct PointerSample { float x,y; };
struct Input {
    float dt,x,y;
    uint32_t keys;
    int down,pressed,released,cancel;
    float pressX,pressY;
    int touch;
    int stickHeld;
    float stickX,stickY,stickStartX,stickStartY;
    float wheel,turn,lift,lookX,lookY;
    const PointerSample *samples;
    size_t sampleCount;
    float viewWidth,viewHeight;
};
struct Pose { float x,y,z,qx,qy,qz,qw,speed,vx,vy,vz; };
struct Hit { float x,y,z,speed; int a,b; float nx,ny,nz; };
#include "abi.h"
extern "C" {
void game_update(const Input*,Frame*);
void game_meshes(MeshBank*);
#ifdef SHARDS_PROBES
int game_test();
#endif
void physics_init();
void physics_close();
void physics_clear();
int body_add(int type, float x,float y,float z,float sx,float sy,float sz,float yaw,float mass,float friction,float bounce);
void body_read(int id, Pose* p);
void body_drop(int id);
void body_place(int id,float x,float y,float z,float yaw);
void body_launch(int id,float x,float z,float ox,float oz);
float body_spin(int id);
int physics_step();
int body_hits(Hit* out);
void sound(int id,float strength);
void sound_init();
void sound_close();
#ifdef SHARDS_TEST
void sound_offline(float*,int);
#endif
void sound_mute(int mute);
}
