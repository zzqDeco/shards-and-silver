#pragma once
#include <stdint.h>
struct Vertex { float x,y,z, nx,ny,nz; uint32_t rgba; float kind; };
struct Camera { float eye[4], right[4], up[4], front[4], key[4], fill[4]; };
struct Frame {
    Vertex *vertices;
    uint32_t count, split;
    Camera camera;
    int quit, state, round, player, shots, capture;
    float pawnX,pawnY,pawnR;
    int canShoot;
    float power;
    int topView;
    int contact;
    float eyeX,eyeY,eyeZ;
    int local, duo, live, placed;
};
struct Input {
    float dt,x,y;
    uint32_t keys;
    int down,pressed,released,cancel;
    float pressX,pressY;
    int touch;
    float wheel,turn,lift;
    int tour;
    int cancelHit;
    float maxTravel2;
};
struct Pose { float x,y,z,qx,qy,qz,qw,speed,vx,vy,vz; };
struct Hit { float x,y,z,speed; int a,b; float nx,ny,nz; };
extern "C" {
void game_update(const Input*,Frame*);
bool cancel_hit(float startX,float x0,float y0,float x1,float y1);
int game_test();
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
void sound_offline(float*,int);
void sound_mute(int mute);
}
