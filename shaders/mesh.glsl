// Columns of an affine local-to-room transform, advanced once per instance.
layout(location=5) in vec3 axisX;
layout(location=6) in vec3 axisY;
layout(location=7) in vec3 axisZ;
layout(location=8) in vec3 origin;
layout(location=9) in vec4 dye;

vec3 meshPoint(vec3 p) {
    return origin + mat3(axisX,axisY,axisZ)*p;
}

vec3 meshNormal(vec3 nLocal) {
    // Cofactors account for non-uniform scale. Restore the sign for mirrored hands.
    vec3 x=cross(axisY,axisZ);
    vec3 nWorld=mat3(x,cross(axisZ,axisX),cross(axisX,axisY))*nLocal;
    return normalize(dot(axisX,x)<0. ? -nWorld : nWorld);
}
