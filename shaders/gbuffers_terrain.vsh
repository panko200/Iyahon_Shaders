#version 430 compatibility
#include "/settings.glsl"

in vec4 mc_Entity;
in vec2 mc_midTexCoord;
in vec4 at_midBlock;
in vec4 at_tangent;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
uniform int renderStage;

#ifdef ENABLE_VOXEL_LIGHT
    layout(r32ui) uniform uimage3D voxelMapImg;
#endif

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 worldNormal;
out vec3 worldTangent;
out vec3 worldBitangent;
out vec3 playerPosOut;
out vec3 worldPosOut;
out vec4 spriteBounds;
out float matFlag;
flat out int blockGroup;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 midUV = (gl_TextureMatrix[0] * vec4(mc_midTexCoord, 0.0, 1.0)).xy;
    vec2 halfSize = abs(texcoord - midUV);
    spriteBounds = vec4(midUV - halfSize, max(halfSize * 2.0, vec2(0.00001)));

    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glcolor = gl_Color;

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec4 playerPos = gbufferModelViewInverse * viewPos;
    vec3 worldPos = playerPos.xyz + cameraPosition;

    float id = mc_Entity.x;
    matFlag = 0.5;
    blockGroup = 0;

    #ifdef ENABLE_VOXEL_LIGHT
        bool isTerrainMesh = (dot(at_midBlock.xyz, at_midBlock.xyz) > 0.5);
        #ifdef MC_RENDER_STAGE_TERRAIN_SOLID
            bool isSolidTerrainStage = (renderStage == MC_RENDER_STAGE_TERRAIN_SOLID);
        #else
            bool isSolidTerrainStage = isTerrainMesh;
        #endif
        vec3 blockCenterWorld = worldPos + at_midBlock.xyz / 64.0;
        ivec3 vCoord = worldToVoxelCell(blockCenterWorld, cameraPosition);
        if (all(greaterThanEqual(vCoord, ivec3(0))) && all(lessThan(vCoord, ivec3(VOXEL_SIZE)))) {
            uint emitBit = getPlacedBlockLightBit(id);
            if (emitBit != 0u) {
                imageAtomicOr(voxelMapImg, vCoord, emitBit);
            } else if (isTerrainMesh && isSolidTerrainStage && abs(id - 10001.0) >= 0.5 && abs(id - 10002.0) >= 0.5 && abs(id - 10004.0) >= 0.5 && abs(id - 10000.0) >= 0.5 && abs(id - 10005.0) >= 0.5) {
                imageAtomicOr(voxelMapImg, vCoord, 128u);
            }
        }
    #endif

    vec2 windDir = normalize(vec2(1.0, 0.35));
    float gust = 0.75 + 0.25 * sin(frameTimeCounter * 1.15 + worldPos.x * 0.08) + 0.15 * sin(frameTimeCounter * 2.6 + worldPos.z * 0.12);
    float windMult = (1.0 + rainStrength * 0.65 + thunderStrength * 1.9) * mix(1.0, gust, thunderStrength);
    float t = frameTimeCounter * (2.2 + rainStrength * 0.7 + thunderStrength * 1.9);

    if (abs(id - 10001.0) < 0.5) {
        matFlag = 0.75;
        float w1 = sin(t + worldPos.x * 1.4 + worldPos.z * 1.1 + worldPos.y * 0.9);
        float w2 = cos(t * 1.3 + worldPos.z * 1.6 - worldPos.x * 0.8);
        vec2 stormLean = windDir * thunderStrength * 0.09 * gust;
        playerPos.xyz += vec3(w1 * 0.045 * windMult + stormLean.x, w2 * 0.02 * windMult, w2 * 0.045 * windMult + stormLean.y);
    } else if (abs(id - 10002.0) < 0.5) {
        matFlag = 0.75;
        if (gl_MultiTexCoord0.y < mc_midTexCoord.y) {
            float w1 = sin(t * 1.2 + worldPos.x * 1.8 + worldPos.z * 1.5);
            float w2 = cos(t * 0.9 + worldPos.z * 1.4 - worldPos.x * 1.1);
            vec2 stormLean = windDir * thunderStrength * 0.24 * gust;
            playerPos.xz += vec2(w1 * 0.075, w2 * 0.055) * windMult + stormLean;
        }
    } else if ((id >= 10009.5 && id <= 10016.5) || abs(id - 10018.0) < 0.5 || abs(id - 10019.0) < 0.5) {
        matFlag = 1.0;
    } else if (abs(id - 10017.0) < 0.5) {
        matFlag = 0.60;
    } else if (abs(id - 10004.0) < 0.5) {
        matFlag = 0.36;
    } else if (abs(id - 10020.0) < 0.5) {
        blockGroup = 1;
        matFlag = 0.94;
        #ifdef ENABLE_PROCEDURAL_LAVA
            if (gl_Normal.y > 0.5) {
                float lWave = sin(frameTimeCounter * 1.45 + worldPos.x * 1.9 + worldPos.z * 1.6) * 0.018
                            + cos(frameTimeCounter * 1.15 - worldPos.x * 1.4 + worldPos.z * 2.1) * 0.012;
                playerPos.y += lWave;
            }
        #endif
    } else if (abs(id - 10021.0) < 0.5) {
        blockGroup = 2;
    } else if (abs(id - 10022.0) < 0.5 || abs(id - 10023.0) < 0.5) {
        blockGroup = 3;
    }

    gl_Position = gl_ProjectionMatrix * (gbufferModelView * playerPos);

    // Iris公式 at_tangent 仕様に完全準拠した TBN 行列！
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

    playerPosOut = playerPos.xyz;
    worldPosOut = playerPos.xyz + cameraPosition;
}