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
#include <cstdlib>
#include <memory>
using namespace JPH;
namespace {
RefConst<Shape> compound(const StaticCompoundShapeSettings &parts,const char *name) {
    const auto result=parts.Create();
    if(result.HasError()) {
        fprintf(stderr,"Jolt %s shape: %s\n",name,result.GetError().c_str());
        std::abort();
    }
    return result.Get();
}
// Same local origin as models.mug. The handle and its two lugs are part of
// the moving body, so it can rest on its side without burying the grip.
RefConst<Shape> mugShape(float radius,float height) {
    StaticCompoundShapeSettings cup;
    const auto identity=Quat::sIdentity();
    cup.AddShape(Vec3::sZero(),identity,new CylinderShape(height/2,radius,0.015f));
    cup.AddShape(Vec3(.552f,0,0),identity,new BoxShape(Vec3(.045f,.2f,.047f),.012f));
    for(float side:{-1.f,1.f}) {
        cup.AddShape(Vec3(.426f,side*.269f,0),identity,new BoxShape(Vec3(.055f,.063f,.062f),.012f));
        cup.AddShape(Vec3(.496f,side*.22f,0),Quat::sRotation(Vec3::sAxisZ(),-side*.75f),
                     new BoxShape(Vec3(.088f,.04f,.041f),.012f));
    }
    return compound(cup,"mug");
}
RefConst<Shape> shardShape(float length,float height,float width) {
    StaticCompoundShapeSettings parts;
    parts.AddShape(Vec3::sZero(),Quat::sIdentity(),new BoxShape(Vec3(length/2,height/2,width/2),.012f));
    // Use the same local frame and length scale as relic.zig.
    const bool shortRelic=length<1.6f;
    const auto axis=shortRelic ? Quat::sRotation(Vec3::sAxisY(),JPH_PI) : Quat::sIdentity();
    const float scale=shortRelic ? .85f : 1.13f;
    const auto origin=axis*Vec3(-length*.325f,-height/2,0);
    const auto tilt=axis*Quat::sRotation(Vec3::sAxisZ(),.697f)*Quat::sRotation(Vec3::sAxisX(),shortRelic ? .966f : -.966f);
    auto at=[&](float x,float y=0.f){return origin+tilt*Vec3(x*scale,y,0);};
    auto roll=[&](float angle){return tilt*Quat::sRotation(Vec3::sAxisZ(),angle);};
    // Avoid shifting the base's centre of mass when Jolt recentres the
    // compound. These fixed details contribute collision geometry only.
    auto detail=[&](Vec3Arg p,QuatArg q,ConvexShape *shape){
        shape->SetDensity(0);
        parts.AddShape(p,q,shape);
    };
    // Start above the flat discs so a bank hits only the low bumper.
    const float ridgeStart=.50f;
    const float halfRidge=(.83f*scale-ridgeStart)/2;
    detail(origin+tilt*Vec3(ridgeStart+halfRidge,0,0),tilt,new BoxShape(Vec3(halfRidge,.15f,.05f),.012f));
    detail(at(.825f),tilt,new BoxShape(Vec3(.068f*scale,.181f,.095f),.012f));
    for(float side:{-1.f,1.f}) {
        detail(at(.855f,side*.248f),roll(-side*.388f),new BoxShape(Vec3(.064f*scale,.195f,.071f),.012f));
        detail(at(.947f,side*.429f),tilt,new BoxShape(Vec3(.072f*scale,.059f,.081f),.012f));
    }
    detail(at(1.114f),roll(-JPH_PI/2),new CylinderShape(.226f*scale,.068f,.012f));
    detail(at(1.35f),roll(JPH_PI/4),new BoxShape(Vec3(.097f*scale,.097f,.07f),.012f));
    return compound(parts,"shard");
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
    physics_clear();
    delete world;
    UnregisterTypes();
    delete Factory::sInstance; Factory::sInstance=nullptr;
}
int body_add(int type,float x,float y,float z,float sx,float sy,float sz,float yaw,float mass,float friction,float bounce) {
    RefConst<Shape> shape;
    if(type==3) shape=shardShape(sx,sy,sz);
    else if(type==2) shape=mugShape(sx,sy);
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
    int i=world->count++;
    if(i>=64) {
        fputs("Jolt table exceeds 64 body slots\n",stderr);
        std::abort();
    }
    world->masses[i]=mass;
    settings.mUserData=uint64_t(i);
    auto &bi=world->sys.GetBodyInterface();
    const auto *body=bi.CreateBody(settings);
    if(!body) {
        fprintf(stderr,"Jolt failed to create body %d\n",i);
        std::abort();
    }
    world->ids[i]=body->GetID();
    // Held tankards only join the simulation when put down.
    if(type!=2) bi.AddBody(body->GetID(),dynamic?EActivation::Activate:EActivation::DontActivate);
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
    bi.AddBody(key,EActivation::Activate);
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
        std::abort();
    }
    return int(world->sys.GetNumActiveBodies(EBodyType::RigidBody));
}
int body_hits(Hit *out) {
    const auto &batch=world->contacts;
    std::copy_n(batch.hits,batch.count,out);
    return batch.count;
}

#ifdef SHARDS_PROBES
extern "C" uint64_t body_contacts(int id){return world->contacts.contacts[id];}
extern "C" int body_added(int id){return world->sys.GetBodyInterface().IsAdded(world->ids[id]);}
#endif
