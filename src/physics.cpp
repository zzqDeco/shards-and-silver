#include "bridge.h"
#include <Jolt/Jolt.h>
#include <Jolt/RegisterTypes.h>
#include <Jolt/Core/Factory.h>
#include <Jolt/Core/JobSystemSingleThreaded.h>
#include <Jolt/Core/TempAllocator.h>
#include <Jolt/Physics/PhysicsSystem.h>
#include <Jolt/Physics/Collision/BroadPhase/BroadPhaseLayerInterfaceTable.h>
#include <Jolt/Physics/Collision/BroadPhase/ObjectVsBroadPhaseLayerFilterTable.h>
#include <Jolt/Physics/Collision/ObjectLayerPairFilterTable.h>
#include <Jolt/Physics/Body/BodyCreationSettings.h>
#include <Jolt/Physics/Collision/Shape/BoxShape.h>
#include <Jolt/Physics/Collision/Shape/CylinderShape.h>
#include <cstdio>
#include <cstdlib>
using namespace JPH;
namespace {
struct Contacts final: ContactListener {
    float peak=0;
#ifdef SHARDS_PROBES
    uint64_t contacts[64]{};
#endif
    void OnContactAdded(const Body& a,const Body& b,const ContactManifold& m,ContactSettings&) override {
        const float speed=std::abs((a.GetLinearVelocity()-b.GetLinearVelocity()).Dot(m.mWorldSpaceNormal));
        peak=std::max(peak,speed);
#ifdef SHARDS_PROBES
        if(speed>0.22f) {
            contacts[a.GetUserData()]|=uint64_t(1)<<b.GetUserData();
            contacts[b.GetUserData()]|=uint64_t(1)<<a.GetUserData();
        }
#endif
    }
};
struct World {
    TempAllocatorImpl tmp{8u<<20};
    JobSystemSingleThreaded jobs{1024};
    BroadPhaseLayerInterfaceTable broad{2,2};
    ObjectLayerPairFilterTable pairs{2};
    ObjectVsBroadPhaseLayerFilterTable *filter;
    Contacts contacts;
    PhysicsSystem sys;
    BodyID ids[64];
    int count=0;
    World() {
        broad.MapObjectToBroadPhaseLayer(0,BroadPhaseLayer(0));
        broad.MapObjectToBroadPhaseLayer(1,BroadPhaseLayer(1));
        pairs.EnableCollision(0,1); pairs.EnableCollision(1,1);
        filter=new ObjectVsBroadPhaseLayerFilterTable(broad,2,pairs,2);
        sys.Init(128,0,512,512,broad,*filter,pairs);
        sys.SetContactListener(&contacts);
        auto settings=sys.GetPhysicsSettings();
        settings.mTimeBeforeSleep=0.24f;
        settings.mPointVelocitySleepThreshold=0.055f;
        settings.mNumVelocitySteps=12;
        settings.mNumPositionSteps=4;
        sys.SetPhysicsSettings(settings);
        sys.SetGravity(Vec3(0,-12,0));
    }
    ~World() {delete filter;}
};
World *world;
}
void physics_init() {
    RegisterDefaultAllocator();
    Factory::sInstance=new Factory();
    RegisterTypes();
    world=new World;
    puts("Jolt 5.7.0 / rigid bodies / 120 Hz / single threaded");
}
void body_drop(int id) {
    auto &b=world->sys.GetBodyInterface();
    auto &key=world->ids[id];
    if(!key.IsInvalid()) {b.RemoveBody(key);b.DestroyBody(key);key=BodyID();}
}
void physics_clear() {
    for(int i=0;i<world->count;i++) body_drop(i);
    world->count=0;
    world->contacts.peak=0;
#ifdef SHARDS_PROBES
    for(auto &mask:world->contacts.contacts)mask=0;
#endif
}
void physics_close() {
    physics_clear();
    delete world;
    UnregisterTypes();
    delete Factory::sInstance; Factory::sInstance=nullptr;
}
int body_add(int type,float x,float y,float z,float sx,float sy,float sz,float yaw,float mass,float friction,float bounce) {
    RefConst<Shape> shape;
    if(type==1) shape=new CylinderShape(sy/2,sx,0.015f);
    else shape=new BoxShape(Vec3(sx/2,sy/2,sz/2),0.012f);
    bool dynamic=mass>0;
    BodyCreationSettings settings(shape.GetPtr(),RVec3(x,y,z),Quat::sRotation(Vec3::sAxisY(),yaw),
        dynamic?EMotionType::Dynamic:EMotionType::Static,dynamic?1:0);
    settings.mFriction=friction; settings.mRestitution=bounce;
    if(dynamic) {
        settings.mOverrideMassProperties=EOverrideMassProperties::CalculateInertia;
        settings.mMassPropertiesOverride.mMass=mass;
        settings.mMotionQuality=EMotionQuality::LinearCast;
        settings.mLinearDamping=0.31f;
        settings.mAngularDamping=0.92f;
    }
    int i=world->count++;
    if(i>=64) std::abort();
    settings.mUserData=uint64_t(i);
    world->ids[i]=world->sys.GetBodyInterface().CreateAndAddBody(settings,dynamic?EActivation::Activate:EActivation::DontActivate);
    if(world->ids[i].IsInvalid()) std::abort();
    return i;
}
void body_read(int id, Pose *out) {
    auto &bi=world->sys.GetBodyInterface();
    auto key=world->ids[id];
    RVec3 p; Quat q;
    bi.GetPositionAndRotation(key,p,q);
    *out={p.GetX(),p.GetY(),p.GetZ(),q.GetX(),q.GetY(),q.GetZ(),q.GetW(),bi.GetLinearVelocity(key).Length()};
}
void body_launch(int id,float x,float z) {
    auto &bi=world->sys.GetBodyInterface();
    auto key=world->ids[id];
    bi.ActivateBody(key);
    bi.SetLinearAndAngularVelocity(key,Vec3(x,0,z),Vec3(0,x*0.32f-z*0.06f,0));
}
int physics_step() {
    if(world->sys.Update(1.f/120,1,&world->tmp,&world->jobs)!=EPhysicsUpdateError::None) std::abort();
    return int(world->sys.GetNumActiveBodies(EBodyType::RigidBody));
}
float impact(){float p=world->contacts.peak;world->contacts.peak=0;return p;}

#ifdef SHARDS_PROBES
extern "C" uint64_t body_contacts(int id){return world->contacts.contacts[id];}
#endif
