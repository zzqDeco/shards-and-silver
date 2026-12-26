// Columns of an affine local-to-room transform, advanced once per instance.
layout(location=5) in vec3 axisX;
layout(location=6) in vec3 axisY;
layout(location=7) in vec3 axisZ;
layout(location=8) in vec3 origin;
layout(location=9) in vec4 dye;

// A linear falloff measured along the local bone. Plate, pins and
// trim stay rigid. Both color and shadow passes use the same pose.
layout(location=10) in vec4 weights;
layout(location=11) in vec4 dx;
layout(location=12) in vec4 dy;
layout(location=13) in vec4 dz;

vec3 meshPoint(vec3 p,float material,out mat3 basis) {
    basis=mat3(axisX,axisY,axisZ);
    vec3 point=origin+basis*p;
    if(material!=LEATHER && material!=CLOTH && material!=FLAT) return point;
    float w=clamp(dot(weights,vec4(p,1.)),0.,1.);
    if(w>0.) {
        mat3 delta=mat3(dx.xyz,dy.xyz,dz.xyz);
        vec3 offset=vec3(dx.w,dy.w,dz.w)+delta*p;
        // Differentiate the weighted position for the normal at the fold.
        basis+=w*delta;
        if(w<1.) basis+=outerProduct(offset,weights.xyz);
        point+=w*offset;
    }
    return point;
}

vec3 meshNormal(vec3 nLocal,mat3 basis) {
    // Cofactors account for non-uniform scale. Restore the sign for mirrored hands.
    vec3 x=cross(basis[1],basis[2]);
    vec3 nWorld=mat3(x,cross(basis[2],basis[0]),cross(basis[0],basis[1]))*nLocal;
    float n2=dot(nWorld,nWorld);
    vec3 unit=n2>1e-12 ? nWorld*inversesqrt(n2) : vec3(0.,1.,0.);
    return dot(basis[0],x)<0. ? -unit : unit;
}
