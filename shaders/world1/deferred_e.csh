#version 430 compatibility
#include "/settings.glsl"

// Full-Res 2x2 Joint Bilateral Upsample
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(1.0, 1.0);

uniform sampler2D aoHalfBTex;
uniform sampler2D aoGeomTex;
uniform sampler2D depthtex0;
uniform sampler2D depthtex2;
uniform mat4 gbufferProjection;

layout(r16f) uniform writeonly image2D aoOutImg;

float getLinearDepth(ivec2 q) {
    float d = texelFetch(depthtex0, q, 0).r;
    float dNoHand = texelFetch(depthtex2, q, 0).r;
    if (d >= 0.99999 || d < dNoHand - 0.0001) return 0.0;
    float ndcZ = d * 2.0 - 1.0;
    float denom = ndcZ + gbufferProjection[2][2];
    float lin = (abs(denom) > 1e-6) ? (gbufferProjection[3][2] / denom) : 65500.0;
    return clamp(lin, 0.01, 65500.0);
}

vec3 unprojectFull(ivec2 q, vec2 invFullRes, float linearDepth, vec4 unproj) {
    vec2 uv = (vec2(q) + 0.5) * invFullRes;
    return vec3(fma(uv, unproj.xy, unproj.zw), -1.0) * linearDepth;
}

vec3 unprojectHalf(ivec2 q, vec2 invFullRes, float linearDepth, vec4 unproj) {
    vec2 uv = (vec2(q) * 2.0 + 0.5) * invFullRes;
    return vec3(fma(uv, unproj.xy, unproj.zw), -1.0) * linearDepth;
}

void main() {
    ivec2 p = ivec2(gl_GlobalInvocationID.xy);
    ivec2 outRes = imageSize(aoOutImg);
    if (p.x >= outRes.x || p.y >= outRes.y) return;

    #if AO_QUALITY == 0
        imageStore(aoOutImg, p, vec4(1.0));
        return;
    #else
        ivec2 res = textureSize(depthtex0, 0);
        if (p.x >= res.x || p.y >= res.y) {
            imageStore(aoOutImg, p, vec4(1.0));
            return;
        }

        float depthFull = getLinearDepth(p);
        if (depthFull <= 0.0 || depthFull > 60.0) {
            imageStore(aoOutImg, p, vec4(1.0));
            return;
        }

        vec2 invFullRes = 1.0 / vec2(res);
        float projX = gbufferProjection[0][0];
        float projY = gbufferProjection[1][1];
        vec4 unproj = vec4(
            2.0 / projX,
            2.0 / projY,
            (-1.0 + gbufferProjection[2][0]) / projX,
            (-1.0 + gbufferProjection[2][1]) / projY
        );

        vec3 posFull = unprojectFull(p, invFullRes, depthFull, unproj);
        ivec2 hRes = textureSize(aoGeomTex, 0);
        vec2 hCoord = vec2(p) * 0.5;
        ivec2 h0 = ivec2(floor(hCoord));
        vec2 f = clamp(hCoord - vec2(h0), 0.0, 1.0);

        float planeTol = max(0.04 * depthFull + 0.02, 0.025);
        float sumAO = 0.0;
        float sumW = 0.0;
        float bestDiff = 1e9;
        float bestAO = 1.0;

        for (int dy = 0; dy <= 1; dy++) {
            float wy = (dy == 0) ? (1.0 - f.y) : f.y;
            for (int dx = 0; dx <= 1; dx++) {
                float wx = (dx == 0) ? (1.0 - f.x) : f.x;
                ivec2 hq = clamp(h0 + ivec2(dx, dy), ivec2(0), hRes - 1);

                vec4 geomS = texelFetch(aoGeomTex, hq, 0);
                float depthS = geomS.w;
                if (depthS <= 0.0) continue;

                float aoS = texelFetch(aoHalfBTex, hq, 0).r;
                float diffZ = abs(depthS - depthFull);
                if (diffZ < bestDiff) {
                    bestDiff = diffZ;
                    bestAO = aoS;
                }

                vec3 posS = unprojectHalf(hq, invFullRes, depthS, unproj);
                float planeDist = abs(dot(posFull - posS, geomS.xyz));
                float w = (wx * wy) * exp(-planeDist / planeTol);

                sumAO += aoS * w;
                sumW += w;
            }
        }

        float finalAO = (sumW > 1e-4) ? (sumAO / sumW) : bestAO;
        imageStore(aoOutImg, p, vec4(clamp(finalAO, 0.0, 1.0), 0.0, 0.0, 1.0));
    #endif
}
