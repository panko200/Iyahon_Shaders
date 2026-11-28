#version 430 compatibility
#include "/settings.glsl"

// Half-Res 3x3 Geometric-Normal Bilateral Filter
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

uniform sampler2D aoHalfATex;
uniform sampler2D aoGeomTex;
uniform mat4 gbufferProjection;

layout(r16f) uniform writeonly image2D aoHalfBImg;

vec3 unprojectHalf(ivec2 q, vec2 invFullRes, float linearDepth, vec4 unproj) {
    vec2 uv = (vec2(q) * 2.0 + 0.5) * invFullRes;
    return vec3(fma(uv, unproj.xy, unproj.zw), -1.0) * linearDepth;
}

void main() {
    ivec2 hp = ivec2(gl_GlobalInvocationID.xy);
    ivec2 hRes = imageSize(aoHalfBImg);
    if (hp.x >= hRes.x || hp.y >= hRes.y) return;

    #if AO_QUALITY == 0
        imageStore(aoHalfBImg, hp, vec4(1.0));
        return;
    #else
        vec4 geomC = texelFetch(aoGeomTex, hp, 0);
        float depthC = geomC.w;
        float aoC = texelFetch(aoHalfATex, hp, 0).r;
        if (depthC <= 0.0 || depthC > 60.0) {
            imageStore(aoHalfBImg, hp, vec4(1.0));
            return;
        }

        vec2 invFullRes = 1.0 / vec2(max(hRes * 2, ivec2(1)));
        float projX = gbufferProjection[0][0];
        float projY = gbufferProjection[1][1];
        vec4 unproj = vec4(
            2.0 / projX,
            2.0 / projY,
            (-1.0 + gbufferProjection[2][0]) / projX,
            (-1.0 + gbufferProjection[2][1]) / projY
        );

        vec3 posC = unprojectHalf(hp, invFullRes, depthC, unproj);
        vec3 nC = geomC.xyz;

        const float kernel[3] = float[3](0.18, 0.125, 0.08);
        float sumAO = aoC * kernel[0];
        float sumW = kernel[0];
        float planeTol = max(0.035 * depthC + 0.02, 0.025);

        for (int dy = -1; dy <= 1; dy++) {
            for (int dx = -1; dx <= 1; dx++) {
                if (dx == 0 && dy == 0) continue;
                ivec2 hq = hp + ivec2(dx, dy);
                if (hq.x < 0 || hq.x >= hRes.x || hq.y < 0 || hq.y >= hRes.y) continue;

                vec4 geomS = texelFetch(aoGeomTex, hq, 0);
                float depthS = geomS.w;
                if (depthS <= 0.0 || depthS > 60.0) continue;

                vec3 posS = unprojectHalf(hq, invFullRes, depthS, unproj);
                float planeDist = abs(dot(posS - posC, nC));
                float wZ = exp(-planeDist / planeTol);
                if (wZ < 0.02) continue;

                float wN = pow(max(dot(nC, geomS.xyz), 0.0), 14.0);
                float wK = kernel[abs(dx) + abs(dy)];
                float w = wK * wZ * wN;

                sumAO += texelFetch(aoHalfATex, hq, 0).r * w;
                sumW += w;
            }
        }

        imageStore(aoHalfBImg, hp, vec4(clamp(sumAO / sumW, 0.0, 1.0), 0.0, 0.0, 1.0));
    #endif
}
