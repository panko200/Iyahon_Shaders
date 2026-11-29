#version 430 compatibility
#include "/settings.glsl"

layout(local_size_x = 4, local_size_y = 4, local_size_z = 4) in;
const ivec3 workGroups = ivec3(VOXEL_WG, VOXEL_WG, VOXEL_WG);

uniform usampler3D voxelMapTex;
uniform sampler3D voxelLightBTex;
layout(rgba8) uniform writeonly image3D voxelLightAImg;

uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;

vec3 fetchPrev(ivec3 c) {
    if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, ivec3(VOXEL_SIZE)))) {
        return vec3(0.0);
    }
    return texelFetch(voxelLightBTex, c, 0).rgb;
}

void main() {
    ivec3 pos = ivec3(gl_GlobalInvocationID.xyz);
    if (any(greaterThanEqual(pos, ivec3(VOXEL_SIZE)))) return;

    #ifndef ENABLE_VOXEL_LIGHT
        imageStore(voxelLightAImg, pos, vec4(0.0));
        return;
    #else
        // カメラがブロックを跨いだ分だけ前フレームのボクセルを正確にシフト！
        float vScale = getVoxelScale();
        ivec3 shift = ivec3(floor(cameraPosition / vScale)) - ivec3(floor(previousCameraPosition / vScale));
        ivec3 p = pos + shift;

        vec3 c0 = fetchPrev(p);
        vec3 px = fetchPrev(p + ivec3( 1,  0,  0));
        vec3 nx = fetchPrev(p + ivec3(-1,  0,  0));
        vec3 py = fetchPrev(p + ivec3( 0,  1,  0));
        vec3 ny = fetchPrev(p + ivec3( 0, -1,  0));
        vec3 pz = fetchPrev(p + ivec3( 0,  0,  1));
        vec3 nz = fetchPrev(p + ivec3( 0,  0, -1));

        vec3 maxN = max(max(max(px, nx), max(py, ny)), max(pz, nz));
        vec3 avgN = (px + nx + py + ny + pz + nz) / 6.0;
        vec3 propagated = max(c0 * 0.55, mix(maxN, avgN, 0.24) * getVoxelDecay());

        uint emittedMask = texelFetch(voxelMapTex, pos, 0).r;
        bool hasLight;
        vec3 emittedCol = decodePlacedLightMask(emittedMask, hasLight);
        if (!hasLight && ((emittedMask & 128u) != 0u)) {
            propagated *= getVoxelWallPass();
        }
        vec3 result = hasLight ? max(propagated, emittedCol) : propagated;

        imageStore(voxelLightAImg, pos, vec4(result, 1.0));
    #endif
}