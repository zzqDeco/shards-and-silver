// Fixed in the room, just below the hanging candle wheels. A sheared Y
// projection gives a uniform texel footprint as the camera moves.
const vec3 sunlight = vec3(-.56, 1., .39);
vec3 lightSpace(vec3 world) {
    return vec3((world.xz - world.y * sunlight.xz + vec2(4.,.5))/vec2(22.5,17.),
                (2.90-world.y)/6.3);
}

// Values shared with Mat in src/draw.zig.
const float WOOD=1., METAL=2., LIT=3., INK=4., BEAM=5., STONE=6., LEATHER=7.,
            CLOTH=8., WAX=9., SILVER=10., EMBER=11., OAK=12., BRASS=13.,
            FOAM=14., PLASTER=15., INLAY=16.;
const float nearPlane=.06;
const float depthScale=1.00075;

