#version 430 compatibility
#include "/settings.glsl"

in vec4 at_tangent;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform int blockEntityId;

#ifdef ENABLE_VOXEL_LIGHT
    layout(r32ui) uniform uimage3D voxelMapImg;
#endif

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 worldNormal;
out vec3 worldTangent;
out vec3 worldBitangent;
out vec3 worldPosOut;
out vec3 playerPosOut;
out float isEnderChest;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

void main() {
    gl_Position = ftransform();
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 rawLM = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    lmcoord = clamp((rawLM - 0.03125) / 0.9375, 0.0, 1.0);
    glcolor = gl_Color;

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec4 playerPos = gbufferModelViewInverse * viewPos;
    vec3 worldPos = playerPos.xyz + cameraPosition;

    vec3 viewN = safeNormalize(gl_NormalMatrix * gl_Normal);
    vec3 rawT = (length(at_tangent.xyz) > 0.001) ? (gl_NormalMatrix * at_tangent.xyz) :
                (abs(viewN.y) < 0.9 ? cross(viewN, vec3(0.0, 1.0, 0.0)) : cross(viewN, vec3(1.0, 0.0, 0.0)));
    vec3 viewT = safeNormalize(rawT - viewN * dot(rawT, viewN));
    float handedness = (at_tangent.w < 0.0) ? -1.0 : 1.0;
    vec3 viewB = safeNormalize(cross(viewT, viewN) * handedness);

    mat3 invRot = mat3(gbufferModelViewInverse);
    worldNormal    = safeNormalize(invRot * viewN);
    worldTangent   = safeNormalize(invRot * viewT);
    worldBitangent = safeNormalize(invRot * viewB);

    worldPosOut  = worldPos;
    playerPosOut = playerPos.xyz;
    isEnderChest = (blockEntityId == 10019) ? 1.0 : 0.0;

    #ifdef ENABLE_VOXEL_LIGHT
        if (blockEntityId == 10019) {
            ivec3 vCoord = worldToVoxelCell(worldPos - worldNormal * 0.05, cameraPosition);
            if (all(greaterThanEqual(vCoord, ivec3(0))) && all(lessThan(vCoord, ivec3(VOXEL_SIZE)))) {
                imageAtomicOr(voxelMapImg, vCoord, 8u);
            }
        }
    #endif
}
