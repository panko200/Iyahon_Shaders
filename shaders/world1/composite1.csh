#version 430 compatibility
#include "/settings.glsl"

layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

uniform sampler2D colortex0;
uniform sampler2D depthtex2;
uniform sampler2D dofFocusTex;
layout(rgba16f) uniform writeonly image2D dofFocusImg;

uniform float near;
uniform float far;
uniform float frameTime;

float linearizeDepth(float d) {
    return (2.0 * near * far) / max(far + near - (d * 2.0 - 1.0) * (far - near), 0.0001);
}

void main() {
    float dt = clamp(frameTime, 0.001, 0.1);
    vec4 prevState = texelFetch(dofFocusTex, ivec2(0, 0), 0);

    // 1. 非対称 DoF オートフォーカス
    float centerD = clamp(texture(depthtex2, vec2(0.5, 0.5)).r, 0.001, 0.9999);
    float targetDist = clamp(linearizeDepth(centerD), 0.8, 11.5);

    float prevDist = prevState.r;
    if (prevDist < 0.5 || prevDist > 12.5 || isnan(prevDist)) {
        prevDist = targetDist;
    }

    float tauDoF = (targetDist > prevDist) ? 0.14 : 1.10;
    float alphaDoF = 1.0 - exp(-dt / tauDoF);
    float newDist = mix(prevDist, targetDist, clamp(alphaDoF, 0.0, 1.0));

    // 2. 暗順応・明順応（標準でも洞窟⇔外の変化がしっかり気持ちよく体感できるカーブ！）
    float prevExp  = prevState.g;
    float prevDark = prevState.b;
    if (prevExp < 0.25 || prevExp > 5.0 || isnan(prevExp)) {
        prevExp = 1.06;
    }
    if (prevDark < 0.0 || prevDark > 1.0 || isnan(prevDark)) {
        prevDark = 0.0;
    }

    float newExp  = 1.06;
    float newDark = 0.0;

    #if EYE_ADAPTATION > 0
        float logSum = 0.0;
        float wSum = 0.0;
        for (int y = 0; y < 8; y++) {
            for (int x = 0; x < 8; x++) {
                vec2 uv = (vec2(float(x), float(y)) + 0.5) / 8.0;
                float radial = length(uv - 0.5);
                float w = max(1.0 - radial * 1.05, 0.25);

                vec3 c = max(texture(colortex0, uv).rgb, vec3(0.0));
                float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
                logSum += w * log(clamp(luma, 0.004, 8.0));
                wSum += w;
            }
        }
        float avgLuma = exp(logSum / max(wSum, 0.001));

        float minExp  = 0.58;
        float maxExp  = 2.18;
        float keyBase = 0.26;
        #if EYE_ADAPTATION == 1
            minExp = 0.74;
            maxExp = 1.62;
        #elif EYE_ADAPTATION == 3
            minExp = 0.46;
            maxExp = 2.85;
        #endif

        float desiredKey = mix(0.075, keyBase, smoothstep(0.010, 0.26, avgLuma));
        float targetExp = clamp(desiredKey / max(avgLuma, 0.009), minExp, maxExp);
        float targetDark = 1.0 - smoothstep(0.015, 0.12, avgLuma);

        // 明順応(暗→明): 0.55秒で眩しさがスーッと引く / 暗順応(明→暗): 2.5秒かけてじわ〜っと目が慣れる！
        float tauExp = (targetExp < prevExp) ? 0.55 : 2.50;
        float alphaExp = 1.0 - exp(-dt / tauExp);
        newExp = mix(prevExp, targetExp, clamp(alphaExp, 0.0, 1.0));

        float tauDark = (targetDark < prevDark) ? 0.60 : 2.75;
        float alphaDark = 1.0 - exp(-dt / tauDark);
        newDark = mix(prevDark, targetDark, clamp(alphaDark, 0.0, 1.0));
    #endif

    imageStore(dofFocusImg, ivec2(0, 0), vec4(newDist, newExp, newDark, 1.0));
}