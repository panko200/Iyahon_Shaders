#version 430 compatibility
#include "/settings.glsl"

// Half-Res No-TAA 3D Hemisphere Alchemy AO (Vogel-disk sampling, proportional radius falloff)
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

uniform sampler2D aoGeomTex;
uniform mat4 gbufferProjection;

layout(r16f) uniform writeonly image2D aoHalfAImg;

vec3 unprojectHalf(ivec2 q, vec2 invFullRes, float linearDepth, vec4 unproj) {
    vec2 uv = (vec2(q) * 2.0 + 0.5) * invFullRes;
    return vec3(fma(uv, unproj.xy, unproj.zw), -1.0) * linearDepth;
}

float ign(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

void main() {
    ivec2 hp = ivec2(gl_GlobalInvocationID.xy);
    ivec2 hRes = imageSize(aoHalfAImg);
    if (hp.x >= hRes.x || hp.y >= hRes.y) return;

    #if AO_QUALITY == 0
        imageStore(aoHalfAImg, hp, vec4(1.0));
        return;
    #else
        vec4 geomC = texelFetch(aoGeomTex, hp, 0);
        float depthC = geomC.w;
        if (depthC <= 0.0 || depthC > 60.0) {
            imageStore(aoHalfAImg, hp, vec4(1.0));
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
        vec3 geomN = normalize(geomC.xyz);

        const float worldRadius = 1.25;
        float rawScreenRadius = (worldRadius * 0.5 * float(hRes.y) * abs(projY)) / max(depthC, 0.15);
        float screenRadiusPx = clamp(rawScreenRadius, 2.0, 48.0);
        float effWorldRadius = max(worldRadius * min(1.0, screenRadiusPx / max(rawScreenRadius, 1e-4)), 1e-4);

        #if AO_QUALITY == 1
            const int NUM_TAPS = 6;
        #elif AO_QUALITY == 2
            const int NUM_TAPS = 8;
        #else
            const int NUM_TAPS = 12;
        #endif

        const float GOLDEN_ANGLE = 2.39996323;
        float rot = ign(vec2(hp)) * 6.2831853;
        vec2 centerPx = vec2(hp) + 0.5;
        float bias = 0.012 * depthC + 0.010;
        float occ = 0.0;

        for (int i = 0; i < NUM_TAPS; i++) {
            float rFrac = sqrt((float(i) + 0.5) / float(NUM_TAPS));
            float ang = float(i) * GOLDEN_ANGLE + rot;
            float stepPx = max(rFrac * screenRadiusPx, 1.0);
            ivec2 hq = ivec2(floor(centerPx + vec2(cos(ang), sin(ang)) * stepPx));

            if (hq.x >= 0 && hq.x < hRes.x && hq.y >= 0 && hq.y < hRes.y) {
                float dS = texelFetch(aoGeomTex, hq, 0).w;
                if (dS > 0.0) {
                    vec3 v = unprojectHalf(hq, invFullRes, dS, unproj) - posC;
                    float dist = length(v);
                    if (dist > 1e-5 && dist < effWorldRadius) {
                        float ndotv = dot(geomN, v);
                        if (ndotv > bias) {
                            float elev = max((ndotv - bias) / dist - 0.06, 0.0);
                            float rFall = (1.0 - rFrac * rFrac) * (1.0 - smoothstep(effWorldRadius * 0.25, effWorldRadius, dist));
                            float rangeAtten = smoothstep(effWorldRadius * 1.30, effWorldRadius * 0.45, max(depthC - dS, 0.0));
                            occ += elev * rFall * rangeAtten;
                        }
                    }
                }
            }
        }

        float ao = clamp(1.0 - (occ / float(NUM_TAPS)) * 4.8, 0.0, 1.0);
        imageStore(aoHalfAImg, hp, vec4(ao, 0.0, 0.0, 1.0));
    #endif
}
