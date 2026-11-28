#version 430 compatibility
#include "/settings.glsl"

// Half-Res Geometry Prepass: linear depth + edge-aware 90-degree geometric normal
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
const vec2 workGroupsRender = vec2(0.5, 0.5);

uniform sampler2D depthtex0;
uniform sampler2D depthtex2;
uniform mat4 gbufferProjection;

layout(rgba16f) uniform writeonly image2D aoGeomImg;

float getLinearDepth(ivec2 q) {
    float d = texelFetch(depthtex0, q, 0).r;
    float dNoHand = texelFetch(depthtex2, q, 0).r;
    if (d >= 0.99999 || d < dNoHand - 0.0001) return 0.0;
    float ndcZ = d * 2.0 - 1.0;
    float denom = ndcZ + gbufferProjection[2][2];
    float lin = (abs(denom) > 1e-6) ? (gbufferProjection[3][2] / denom) : 65500.0;
    return clamp(lin, 0.01, 65500.0);
}

vec3 unprojectFull(ivec2 q, vec2 invRes, float linearDepth, vec4 unproj) {
    vec2 uv = (vec2(q) + 0.5) * invRes;
    return vec3(fma(uv, unproj.xy, unproj.zw), -1.0) * linearDepth;
}

void main() {
    ivec2 hp = ivec2(gl_GlobalInvocationID.xy);
    ivec2 hRes = imageSize(aoGeomImg);
    if (hp.x >= hRes.x || hp.y >= hRes.y) return;

    #if AO_QUALITY == 0
        imageStore(aoGeomImg, hp, vec4(0.0, 0.0, 1.0, 0.0));
        return;
    #else
        ivec2 res = textureSize(depthtex0, 0);
        ivec2 p = min(hp * 2, res - 1);
        vec2 invRes = 1.0 / vec2(res);

        float depthC = getLinearDepth(p);
        if (depthC <= 0.0 || depthC > 60.0) {
            imageStore(aoGeomImg, hp, vec4(0.0, 0.0, 1.0, 0.0));
            return;
        }

        float projX = gbufferProjection[0][0];
        float projY = gbufferProjection[1][1];
        vec4 unproj = vec4(
            2.0 / projX,
            2.0 / projY,
            (-1.0 + gbufferProjection[2][0]) / projX,
            (-1.0 + gbufferProjection[2][1]) / projY
        );

        vec3 posC = unprojectFull(p, invRes, depthC, unproj);

        bool hasL = (p.x > 0);
        bool hasR = (p.x < res.x - 1);
        bool hasD = (p.y > 0);
        bool hasU = (p.y < res.y - 1);

        float dL = hasL ? getLinearDepth(p - ivec2(1, 0)) : 0.0;
        float dR = hasR ? getLinearDepth(p + ivec2(1, 0)) : 0.0;
        float dD = hasD ? getLinearDepth(p - ivec2(0, 1)) : 0.0;
        float dU = hasU ? getLinearDepth(p + ivec2(0, 1)) : 0.0;

        hasL = hasL && (dL > 0.0);
        hasR = hasR && (dR > 0.0);
        hasD = hasD && (dD > 0.0);
        hasU = hasU && (dU > 0.0);

        vec3 posL = hasL ? unprojectFull(p - ivec2(1, 0), invRes, dL, unproj) : posC;
        vec3 posR = hasR ? unprojectFull(p + ivec2(1, 0), invRes, dR, unproj) : posC;
        vec3 posD = hasD ? unprojectFull(p - ivec2(0, 1), invRes, dD, unproj) : posC;
        vec3 posU = hasU ? unprojectFull(p + ivec2(0, 1), invRes, dU, unproj) : posC;

        vec3 dX = (hasL && (!hasR || abs(dL - depthC) < abs(dR - depthC))) ? (posC - posL) : (hasR ? (posR - posC) : vec3(0.0));
        vec3 dY = (hasD && (!hasU || abs(dD - depthC) < abs(dU - depthC))) ? (posC - posD) : (hasU ? (posU - posC) : vec3(0.0));

        float lenX = length(dX);
        float lenY = length(dY);
        vec3 geomN = vec3(0.0, 0.0, 1.0);
        if (lenX > 1e-7 && lenY > 1e-7) {
            vec3 rawN = cross(dX / lenX, dY / lenY);
            float nLen = length(rawN);
            if (nLen > 1e-5) {
                geomN = rawN / nLen;
                if (dot(geomN, -posC) < 0.0) geomN = -geomN;
            }
        }

        imageStore(aoGeomImg, hp, vec4(geomN, min(depthC, 64.0)));
    #endif
}
