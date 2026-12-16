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
#include <Jolt/Physics/Collision/Shape/StaticCompoundShape.h>
#include <algorithm>
#include <cstdio>
#include <stdexcept>
#include <string>
#include <memory>
using namespace JPH;
namespace {
RefConst<Shape> compound(const StaticCompoundShapeSettings &parts,const char *name) {
    const auto result=parts.Create();
    if(result.HasError())
        throw std::runtime_error(std::string("Jolt ")+name+" shape: "+result.GetError().c_str());
    return result.Get();
}
struct Solid {
    float p[3], x[3], y[3], z[3], half[3];
    bool cylinder;
};
#include "geometry.h"
template<size_t N>
RefConst<Shape> compound(const Solid (&parts)[N],bool fixed) {
    StaticCompoundShapeSettings settings;
    auto col=[](const float *a){return Vec4(a[0],a[1],a[2],0);};
    for(const auto &part:parts) {
        const auto &h=part.half;
        ConvexShape *shape;
        if(part.cylinder) shape=new CylinderShape(h[1],h[0],fixed?.012f:.015f);
        else shape=new BoxShape(Vec3(h[0],h[1],h[2]),.012f);
        if(fixed && &part!=parts) shape->SetDensity(0);
        auto axis=Mat44(col(part.x),col(part.y),col(part.z),Vec3::sZero());
        settings.AddShape(Vec3(part.p[0],part.p[1],part.p[2]),axis.GetQuaternion(),shape);
    }
    return compound(settings,fixed?"relic":"cup");
}
struct Contacts final: ContactListener {
    Hit hits[8];
    int count=0;
#ifdef SHARDS_PROBES
    uint64_t contacts[64]{};
#endif
    void OnContactAdded(const Body& a,const Body& b,const ContactManifold& m,ContactSettings&) override {
        // A turning block can hit a coin hard even with a stationary centre.
        // Keep one approaching point per manifold, not one cue per vertex.
        const auto normal=m.mWorldSpaceNormal;
        float speed=0;
        RVec3 point;
        for (uint i=0;i<m.mRelativeContactPointsOn1.size();++i) {
            const auto p=(m.GetWorldSpaceContactPointOn1(i)+m.GetWorldSpaceContactPointOn2(i))*0.5f;
            const auto approach=(a.GetPointVelocity(p)-b.GetPointVelocity(p)).Dot(normal);
            if (approach>speed) {speed=approach;point=p;}
        }
        if (speed<0.22f) return;
        const int first=int(a.GetUserData()),second=int(b.GetUserData());
#ifdef SHARDS_PROBES
        contacts[first]|=uint64_t(1)<<second;
        contacts[second]|=uint64_t(1)<<first;
#endif
        // Single-threaded update. Retain the strongest impacts in a collapse.
        int slot=0;
        while (slot<count && hits[slot].speed>=speed) ++slot;
        if (slot==8) return;
        count=std::min(count+1,8);
        for (int i=count-1;i>slot;--i) hits[i]=hits[i-1];
        hits[slot]={point.GetX(),point.GetY(),point.GetZ(),speed,first,second,
                    normal.GetX(),normal.GetY(),normal.GetZ()};
    }
};
struct World {
    // Validate shared geometry during C++ startup. No exceptions cross
    // into the Zig gameplay calls that instantiate the bodies.
    RefConst<Shape> mug=compound(cup,false);
    RefConst<Shape> shard=compound(relic,true);
    TempAllocatorImpl tmp{8u<<20};
    JobSystemSingleThreaded jobs{1024};
    BroadPhaseLayerInterfaceTable broad{2,2};
    ObjectLayerPairFilterTable pairs{2};
    std::unique_ptr<ObjectVsBroadPhaseLayerFilterTable> filter;
    Contacts contacts;
    PhysicsSystem sys;
    BodyID ids[64];
    float masses[64];
    int count=0;
    World() {
        broad.MapObjectToBroadPhaseLayer(0,BroadPhaseLayer(0));
        broad.MapObjectToBroadPhaseLayer(1,BroadPhaseLayer(1));
        pairs.EnableCollision(0,1); pairs.EnableCollision(1,1);
        filter=std::make_unique<ObjectVsBroadPhaseLayerFilterTable>(broad,2,pairs,2);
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
};
World *world;
#ifdef SHARDS_PROBES
int failOnceAt=-1;
#endif
}
void physics_init() {
    RegisterDefaultAllocator();
    Factory::sInstance=new Factory();
    RegisterTypes();
    world=new World;
#ifndef SHARDS_HEADLESS
    puts("Jolt 5.7.0 / rigid bodies / 120 Hz / single threaded");
#endif
}
void body_drop(int id) {
    auto &b=world->sys.GetBodyInterface();
    auto &key=world->ids[id];
    if(key.IsInvalid()) return;
    if(b.IsAdded(key)) b.RemoveBody(key);
    b.DestroyBody(key);
    key=BodyID();
}
void physics_clear() {
    for(int i=0;i<world->count;i++) body_drop(i);
    world->count=0;
    world->contacts.count=0;
#ifdef SHARDS_PROBES
    for(auto &mask:world->contacts.contacts)mask=0;
#endif
}
void physics_close() {
    if(!world) return;
    physics_clear();
    delete world;
    world=nullptr;
    UnregisterTypes();
    delete Factory::sInstance; Factory::sInstance=nullptr;
}
int body_add(int type,float x,float y,float z,float sx,float sy,float sz,float yaw,float mass,float friction,float bounce) {
    RefConst<Shape> shape;
    if(type==3) shape=world->shard;
    else if(type==2) shape=world->mug;
    else if(type==1) shape=new CylinderShape(sy/2,sx,0.015f);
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
    const int i=world->count;
#ifdef SHARDS_PROBES
    if(i==failOnceAt) {failOnceAt=-1;return -1;}
#endif
    if(i==64)return -1;
    world->masses[i]=mass;
    settings.mUserData=uint64_t(i);
    auto &bi=world->sys.GetBodyInterface();
    const auto *body=bi.CreateBody(settings);
    if(!body)return -1;
    world->count++;
    world->ids[i]=body->GetID();
    // Held tankards only join the simulation when put down.
    if(type!=2) bi.AddBody(body->GetID(),EActivation::DontActivate);
    return i;
}
void body_read(int id, Pose *out) {
    auto &bi=world->sys.GetBodyInterface();
    auto key=world->ids[id];
    RVec3 p; Quat q;
    bi.GetPositionAndRotation(key,p,q);
    const auto v=bi.GetLinearVelocity(key);
    *out={p.GetX(),p.GetY(),p.GetZ(),q.GetX(),q.GetY(),q.GetZ(),q.GetW(),v.Length(),v.GetX(),v.GetY(),v.GetZ()};
}
void body_place(int id,float x,float y,float z,float yaw) {
    auto &bi=world->sys.GetBodyInterface();
    const auto key=world->ids[id];
    bi.SetPositionRotationAndVelocity(key,RVec3(x,y,z),Quat::sRotation(Vec3::sAxisY(),yaw),
                                      Vec3::sZero(),Vec3::sZero());
    if(!bi.IsAdded(key)) bi.AddBody(key,EActivation::DontActivate);
}
void body_launch(int id,float x,float z,float ox,float oz) {
    auto &bi=world->sys.GetBodyInterface();
    const auto key=world->ids[id];
    // Convert drag speed to impulse at the chosen point in the disc's
    // mid-plane. Jolt computes torque from the actual inertia and lever arm.
    const auto strike=bi.GetCenterOfMassPosition(key)+Vec3(ox,0,oz);
    bi.AddImpulse(key,Vec3(x,0,z)*world->masses[id],strike);
}
float body_spin(int id) {
    return world->sys.GetBodyInterface().GetAngularVelocity(world->ids[id]).GetY();
}
int physics_step() {
    world->contacts.count=0;
    const auto error=world->sys.Update(1.f/120,1,&world->tmp,&world->jobs);
    if(error!=EPhysicsUpdateError::None) {
        fprintf(stderr,"Jolt update failed with flags %#x\n",unsigned(error));
        return -1;
    }
    return int(world->sys.GetNumActiveBodies(EBodyType::RigidBody));
}
int body_hits(Hit *out) {
    const auto &batch=world->contacts;
    std::copy_n(batch.hits,batch.count,out);
    return batch.count;
}

#ifdef SHARDS_PROBES
extern "C" void body_fail_once(int id){failOnceAt=id;}
extern "C" uint64_t body_contacts(int id){return world->contacts.contacts[id];}
extern "C" void body_wake(int id){world->sys.GetBodyInterface().ActivateBody(world->ids[id]);}
extern "C" int body_added(int id){return world->sys.GetBodyInterface().IsAdded(world->ids[id]);}
#endif
