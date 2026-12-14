#pragma once
#include <stdint.h>
struct Vertex { float x,y,z, nx,ny,nz; uint32_t rgba; float kind; };
struct Camera { float eye[4], right[4], up[4], front[4], lamp[4], fill[4]; };
struct Frame {
    Vertex *vertices;
    uint32_t count, split;
    Camera camera;
    int quit, state, round, player, shots, capture;
};
struct Input {
    float dt,x,y;
    uint32_t keys;
    int down,pressed,released,cancel;
    float pressX,pressY;
};
struct Pose { float x,y,z,qx,qy,qz,qw,speed; };
extern "C" {
void game_update(const Input*,Frame*);
int game_test();
void physics_init();
void physics_close();
void physics_clear();
int body_add(int type, float x,float y,float z,float sx,float sy,float sz,float yaw,float mass,float friction,float bounce);
void body_read(int id, Pose* p);
void body_drop(int id);
void body_launch(int id,float x,float z);
int physics_step();
float impact();
void sound(int id,float strength);
void sound_init();
void sound_close();
void sound_mute(int mute);
}
