#version 330 compatibility
#include "/settings.glsl"

const bool colortex0MipmapEnabled = true;

uniform sampler2D colortex0;
uniform sampler2D colortex2;
uniform sampler2D colortex3;
uniform sampler2D colortex5;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D depthtex2;
uniform sampler2D dofFocusTex;

uniform float frameTimeCounter;
uniform float viewWidth;
uniform float viewHeight;
uniform float near;
uniform float far;
uniform int isEyeInWater;

in vec2 texcoord;

layout(location = 0) out vec4 color;

vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    vec3 perChan = (x * (a * x + b)) / (x * (c * x + d) + e);
    perChan *= (c / a);

    float luma = max(dot(x, vec3(0.2126, 0.7152, 0.0722)), 0.0001);
    float mappedLuma = ((luma * (a * luma + b)) / (luma * (c * luma + d) + e)) * (c / a);
    vec3 lumaPreserved = x * (mappedLuma / luma);
    float desatT = smoothstep(0.6, 7.5, luma);
    vec3 res = mix(mix(perChan, min(lumaPreserved, vec3(1.0)), 0.28), perChan, desatT);
    return clamp(res, 0.0, 1.0);
}

float getIGN(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

float linearizeDepth(float d) {
    return (2.0 * near * far) / max(far + near - (d * 2.0 - 1.0) * (far - near), 0.0001);
}

vec3 applyDepthOfField(vec2 uv, vec3 baseCol, float focusDist, float ign) {
    #if DOF_STRENGTH == 0
        return baseCol;
    #else
        float d0 = texture(depthtex0, uv).r;
        float d1 = texture(depthtex1, uv).r;
        float d2 = texture(depthtex2, uv).r;
        if (d0 < d2 - 0.0001) return baseCol;

        float effD = (d0 < d1 - 0.0001 && texture(colortex5, uv).b > 0.5) ? d1 : d0;
        float pixDist = linearizeDepth(clamp(effD, 0.001, 0.9999));

        float macroMode = 1.0 - smoothstep(5.5, 8.8, focusDist);
        float closeness = 1.0 - smoothstep(1.2, 8.0, focusDist);
        float bgBlur = smoothstep(focusDist + 0.8, focusDist + 13.0, pixDist) * (0.22 + 0.78 * closeness);
        float fgBlurMacro = 0.0;
        if (pixDist < focusDist - 0.4) {
            fgBlurMacro = (1.0 - smoothstep(max(focusDist - 2.6, 0.1), max(focusDist - 0.4, 0.2), pixDist)) * 0.48;
        }
        float blurMacro = max(bgBlur, fgBlurMacro);
        float blurFar = (1.0 - smoothstep(1.2, 6.8, pixDist)) * 0.62;

        float blurAmt = mix(blurFar, blurMacro, macroMode);
        if (blurAmt < 0.02) return baseCol;

        float maxPx = 4.5;
        #if DOF_STRENGTH == 2
            maxPx = 8.2;
        #elif DOF_STRENGTH == 3
            maxPx = 14.0;
        #endif

        float blurPx = maxPx * blurAmt;
        float mip = clamp(log2(max(blurPx * 0.36, 1.0)), 0.0, 1.75);

        vec2 invRes = 1.0 / vec2(viewWidth, viewHeight);
        vec2 radiusUV = invRes * blurPx;

        const int SAMPLES = 12;
        float startAngle = ign * 2.3999632;
        vec3 accum = baseCol;
        float totalWeight = 1.0;

        for (int i = 0; i < SAMPLES; i++) {
            float fi = float(i) + 0.5;
            float r = sqrt(fi / float(SAMPLES));
            float ang = startAngle + fi * 2.3999632;
            vec2 off = vec2(cos(ang), sin(ang)) * r * radiusUV;
            vec2 sUV = clamp(uv + off, 0.002, 0.998);

            float sd0 = texture(depthtex0, sUV).r;
            float sd2 = texture(depthtex2, sUV).r;
            if (sd0 < sd2 - 0.0001) continue;

            vec3 sCol = textureLod(colortex0, sUV, mip).rgb;
            float sLuma = dot(sCol, vec3(0.2126, 0.7152, 0.0722));
            float bokehWeight = 1.0 + clamp(sLuma * 0.32, 0.0, 2.0);

            accum += sCol * bokehWeight;
            totalWeight += bokehWeight;
        }
        return accum / totalWeight;
    #endif
}

float computeLavaHeatMask(vec2 uv, float centerDist) {
    if (abs(texture(colortex2, uv).b - 0.94) < 0.025) return 0.0;
    float heat = 0.0;
    float offs[4] = float[4](0.010, 0.028, 0.052, 0.082);
    for (int i = 0; i < 4; i++) {
        vec2 sUV = vec2(uv.x, max(uv.y - offs[i], 0.002));
        float flag = texture(colortex2, sUV).b;
        if (abs(flag - 0.94) < 0.025) {
            float ld = texture(depthtex0, sUV).r;
            float lavaDist = linearizeDepth(clamp(ld, 0.001, 0.9999));
            if (centerDist >= lavaDist - 1.2) {
                float maxHeightUV = clamp(1.55 / max(lavaDist, 2.5), 0.009, 0.090);
                if (offs[i] < maxHeightUV) {
                    float hFade = 1.0 - smoothstep(0.0, maxHeightUV, offs[i]);
                    float distScale = clamp(4.5 / max(lavaDist, 4.5), 0.0, 1.0) * (1.0 - smoothstep(18.0, 38.0, lavaDist));
                    heat = max(heat, hFade * distScale);
                }
            }
        }
    }
    return heat;
}

vec2 applyLavaHeatUV(vec2 uv, float centerDist, float extraFarHaze) {
    #ifndef ENABLE_LAVA_HEAT_HAZE
        return uv;
    #else
        if (abs(texture(colortex2, uv).b - 0.94) < 0.025) return uv;
        float lavaHeat = computeLavaHeatMask(uv, centerDist);
        float amp = max(lavaHeat * 0.00052, extraFarHaze);
        if (amp < 0.00003) return uv;
        float t = frameTimeCounter;
        float wx = sin(uv.y * 84.0 - t * 6.5 + sin(uv.x * 36.0 + t * 2.4) * 1.2) * 0.65
                 + cos(uv.y * 145.0 - t * 9.8 - uv.x * 50.0) * 0.35;
        float wy = cos(uv.x * 68.0 + uv.y * 58.0 - t * 5.6) * 0.22;
        vec2 candUV = clamp(uv + vec2(wx, wy) * amp, 0.002, 0.998);
        float cd0 = texture(depthtex0, candUV).r;
        float cd2 = texture(depthtex2, candUV).r;
        if (cd0 < cd2 - 0.0001) return uv;
        if (abs(texture(colortex2, candUV).b - 0.94) < 0.025) return uv;
        float cDist = linearizeDepth(clamp(cd0, 0.001, 0.9999));
        if (cDist < centerDist - 2.0) return uv;
        return candUV;
    #endif
}

void main() {
    float ign = getIGN(gl_FragCoord.xy);
    vec4 camState = texelFetch(dofFocusTex, ivec2(0, 0), 0);
    float focusDist = (camState.r >= 0.5 && camState.r <= 12.5) ? camState.r : 11.5;
    float eyeExposure = 1.12;
    #if EYE_ADAPTATION > 0
        if (camState.g >= 0.10 && camState.g <= 6.0) {
            eyeExposure = camState.g;
        }
    #endif

    // 溶岩真上の空気 ＋ ネザー遠景の繊細・短周期リアル陽炎（ENABLE_LAVA_HEAT_HAZE で切替可能）
    vec2 uv = texcoord;
    float d0 = texture(depthtex0, texcoord).r;
    float d2 = texture(depthtex2, texcoord).r;
    bool isHand = (d0 < d2 - 0.0001);

    if (!isHand && isEyeInWater == 0) {
        float pixDist = linearizeDepth(clamp(d0, 0.001, 0.9999));
        uv = applyLavaHeatUV(texcoord, pixDist, 0.0);
        #ifdef ENABLE_LAVA_HEAT_HAZE
            float hazeMask = smoothstep(22.0, 68.0, pixDist);
            if (hazeMask > 0.005) {
                float t = frameTimeCounter;
                float wx = sin(uv.y * 140.0 - t * 9.5 + sin(uv.x * 58.0 + t * 3.2)) * 0.62
                         + cos(uv.y * 235.0 - t * 14.0 - uv.x * 84.0) * 0.38;
                float wy = cos(uv.x * 115.0 + uv.y * 92.0 - t * 8.2) * 0.40;
                vec2 off = vec2(wx, wy) * (0.00036 * hazeMask);
                vec2 candUV = clamp(uv + off, 0.002, 0.998);
                float cd0 = texture(depthtex0, candUV).r;
                float cd2 = texture(depthtex2, candUV).r;
                if (cd0 >= cd2 - 0.0001 && linearizeDepth(clamp(cd0, 0.001, 0.9999)) > 18.0) {
                    uv = candUV;
                }
            }
        #endif
    }

    vec3 col = texture(colortex0, uv).rgb;
    col = applyDepthOfField(uv, col, focusDist, ign);

    #ifdef ENABLE_BLOOM
        col += texture(colortex3, uv).rgb * 0.26;
    #endif

    col *= eyeExposure;

    float contrastPow = 1.0;
    #if CONTRAST_LEVEL == 0
        contrastPow = 0.88;
    #elif CONTRAST_LEVEL == 2
        contrastPow = 1.15;
    #elif CONTRAST_LEVEL == 3
        contrastPow = 1.32;
    #endif
    if (abs(contrastPow - 1.0) > 0.001) {
        float preLuma = dot(col, vec3(0.2126, 0.7152, 0.0722));
        float hiProtect = smoothstep(0.32, 1.45, preLuma);
        float effPow = mix(contrastPow, 1.0, hiProtect);
        col = pow(max(col / 0.18, vec3(0.0)), vec3(effPow)) * 0.18;
    }

    col = acesToneMap(col);

    col *= vec3(1.04, 0.99, 0.95);
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    float sat = 1.16;
    #if VIBRANCE_LEVEL == 0
        sat = 1.04;
    #elif VIBRANCE_LEVEL == 2
        sat = 1.30;
    #endif
    col = mix(vec3(luma), col, sat);

    vec2 centered = texcoord - 0.5;
    float vig = 1.0 - dot(centered, centered) * 0.28;
    col *= clamp(vig, 0.0, 1.0);

    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));
    col += (ign - 0.5) / 255.0;

    color = vec4(clamp(col, 0.0, 1.0), 1.0);
}