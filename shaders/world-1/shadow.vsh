#version 430 compatibility
#include "/settings.glsl"

in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_midBlock;

uniform mat4 shadowModelView;
uniform mat4 shadowModelViewInverse;
uniform mat4 shadowProjection;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;

#ifdef ENABLE_VOXEL_LIGHT
    layout(rgba8) uniform writeonly image3D voxelMapImg;
#endif

out vec2 texcoord;
out vec4 glcolor;
out float isWater;

vec3 distortShadowClipPos(vec3 clipPos) {
    float dist = length(clipPos.xy);
    float distortFactor = dist * 0.85 + 0.15;
    clipPos.xy /= distortFactor;
    clipPos.z *= 0.5;
    return clipPos;
}

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor = gl_Color;

    float id = mc_Entity.x;
    isWater = (abs(id - 10000.0) < 0.5 || abs(id - 10005.0) < 0.5) ? 1.0 : 0.0;

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec4 playerPos = shadowModelViewInverse * viewPos;
    vec3 worldPos = playerPos.xyz + cameraPosition;

    #ifdef ENABLE_VOXEL_LIGHT
        vec3 emitCol;
        if (getPlacedBlockLightColor(id, emitCol)) {
            vec3 blockCenterWorld = worldPos + at_midBlock.xyz / 64.0;
            ivec3 vCoord = ivec3(floor(blockCenterWorld)) - ivec3(floor(cameraPosition)) + ivec3(32);
            if (all(greaterThanEqual(vCoord, ivec3(0))) && all(lessThan(vCoord, ivec3(64)))) {
                imageStore(voxelMapImg, vCoord, vec4(emitCol, 1.0));
            }
        }
    #endif

    vec2 windDir = normalize(vec2(1.0, 0.35));
    float gust = 0.75 + 0.25 * sin(frameTimeCounter * 1.15 + worldPos.x * 0.08) + 0.15 * sin(frameTimeCounter * 2.6 + worldPos.z * 0.12);
    float windMult = (1.0 + rainStrength * 0.65 + thunderStrength * 1.9) * mix(1.0, gust, thunderStrength);
    float t = frameTimeCounter * (2.2 + rainStrength * 0.7 + thunderStrength * 1.9);

    if (abs(id - 10001.0) < 0.5) {
        float w1 = sin(t + worldPos.x * 1.4 + worldPos.z * 1.1 + worldPos.y * 0.9);
        float w2 = cos(t * 1.3 + worldPos.z * 1.6 - worldPos.x * 0.8);
        vec2 stormLean = windDir * thunderStrength * 0.09 * gust;
        playerPos.xyz += vec3(w1 * 0.045 * windMult + stormLean.x, w2 * 0.02 * windMult, w2 * 0.045 * windMult + stormLean.y);
    } else if (abs(id - 10002.0) < 0.5) {
        if (gl_MultiTexCoord0.y < mc_midTexCoord.y) {
            float w1 = sin(t * 1.2 + worldPos.x * 1.8 + worldPos.z * 1.5);
            float w2 = cos(t * 0.9 + worldPos.z * 1.4 - worldPos.x * 1.1);
            vec2 stormLean = windDir * thunderStrength * 0.24 * gust;
            playerPos.xz += vec2(w1 * 0.075, w2 * 0.055) * windMult + stormLean;
        }
    }

    vec4 clipPos = shadowProjection * (shadowModelView * playerPos);
    clipPos.xyz = distortShadowClipPos(clipPos.xyz);
    gl_Position = clipPos;
}