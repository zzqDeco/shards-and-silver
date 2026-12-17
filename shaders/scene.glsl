#include "layout.glsl"
// Sheared projection fixed in the room below the hanging wheel.
vec3 lightSpace(vec3 world) {
    return vec3((world.xz - world.y * (sunlight.xz / sunlight.y) - shadowCenter.xz) / shadowExtent.xz,
                (shadowCenter.y-world.y) / shadowExtent.y);
}
const float depthScale=1.00075;
