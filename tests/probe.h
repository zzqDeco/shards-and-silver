#pragma once
struct Probe {
    int state, round, player, shots, capture;
    float pawnX,pawnY,pawnR;
    int canShoot;
    float power;
    int precision;
    int contact;
    float eyeX,eyeY,eyeZ;
    int local, shortRoom, live, placed, inn, rooms, retry, range;
};
struct ObservedFrame : Frame, Probe {};
extern "C" void enable_replay();
extern "C" void observe(Probe*, const Camera*);
