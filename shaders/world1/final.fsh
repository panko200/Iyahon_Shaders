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

uniform mat4 gbufferProjection;
uniform mat4 gbufferModelView;
uniform float frameTimeCounter;
uniform float viewWidth;
uniform float viewHeight;
uniform float near;
uniform float far;
uniform int isEyeInWater;
uniform float blindness;
uniform float darknessFactor;

in vec2 texcoord;

layout(location = 0) out vec4 color;

const vec3 BH_DIR = vec3(0.42124, 0.44130, -0.79234);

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

float frostHash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float frostNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(frostHash21(i), frostHash21(i + vec2(1.0, 0.0)), f.x),
        mix(frostHash21(i + vec2(0.0, 1.0)), frostHash21(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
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

// ジ・エンド専用：巨大ブラックホールに連動した宇宙映画風レンズフレア！
vec3 computeBlackHoleLensFlare(vec2 uv) {
    #ifndef ENABLE_LENS_FLARE
        return vec3(0.0);
    #else
        vec3 bhView = (mat3(gbufferModelView) * BH_DIR) * 100.0;
        if (bhView.z >= 0.0) return vec3(0.0);

        vec4 bhClip = gbufferProjection * vec4(bhView, 1.0);
        if (bhClip.w <= 0.0) return vec3(0.0);
        vec2 bhUV = (bhClip.xy / bhClip.w) * 0.5 + 0.5;
        if (bhUV.x < -0.25 || bhUV.x > 1.25 || bhUV.y < -0.25 || bhUV.y > 1.25) return vec3(0.0);

        // 黒曜石の柱や島に隠れたらスッと消える遮蔽チェック
        float occl = 0.0;
        vec2 stepOff = vec2(0.010, 0.016);
        occl += step(0.9995, texture(depthtex1, clamp(bhUV, 0.0, 1.0)).r);
        occl += step(0.9995, texture(depthtex1, clamp(bhUV + vec2( stepOff.x, 0.0), 0.0, 1.0)).r);
        occl += step(0.9995, texture(depthtex1, clamp(bhUV + vec2(-stepOff.x, 0.0), 0.0, 1.0)).r);
        occl += step(0.9995, texture(depthtex1, clamp(bhUV + vec2(0.0,  stepOff.y), 0.0, 1.0)).r);
        occl += step(0.9995, texture(depthtex1, clamp(bhUV + vec2(0.0, -stepOff.y), 0.0, 1.0)).r);
        occl *= 0.2;
        if (occl < 0.01) return vec3(0.0);

        float aspect = viewWidth / max(viewHeight, 1.0);
        vec2 aspectVec = vec2(aspect, 1.0);
        vec2 axis = vec2(0.5) - bhUV;

        vec3 flare = vec3(0.0);
        float d1 = length((uv - (bhUV + axis * 0.55)) * aspectVec);
        flare += vec3(0.85, 0.55, 1.0) * (1.0 - smoothstep(0.01, 0.08, d1)) * 0.065;

        float d2 = length((uv - (bhUV + axis * 1.25)) * aspectVec);
        float ring2 = 1.0 - smoothstep(0.0, 0.030, abs(d2 - 0.072));
        flare += vec3(0.50, 0.78, 1.0) * ring2 * 0.035;

        float d3 = length((uv - (bhUV + axis * 1.65)) * aspectVec);
        flare += vec3(0.95, 0.45, 0.85) * (1.0 - smoothstep(0.005, 0.050, d3)) * 0.055;

        // ブラックホール中心を通る上品な紫白アナモルフィック光の筋
        vec2 relBH = (uv - bhUV) * aspectVec;
        float streak = exp(-abs(relBH.y) * 62.0) * exp(-abs(relBH.x) * 3.4);
        flare += vec3(0.88, 0.68, 1.0) * streak * 0.14;

        float edgeFade = smoothstep(0.0, 0.25, 1.0 - length(bhUV - 0.5));
        return flare * occl * (0.35 + 0.65 * edgeFade);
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
    vec2 invRes = 1.0 / vec2(viewWidth, viewHeight);
    float ign = getIGN(gl_FragCoord.xy);

    vec4 camState = texelFetch(dofFocusTex, ivec2(0, 0), 0);
    float focusDist = (camState.r >= 0.5 && camState.r <= 12.5) ? camState.r : 11.5;
    float eyeExposure = 1.06;
    #if EYE_ADAPTATION > 0
        if (camState.g >= 0.10 && camState.g <= 6.0) {
            eyeExposure = camState.g;
        }
    #endif
    eyeExposure = mix(eyeExposure, 1.0, clamp(max(blindness, darknessFactor * 0.8), 0.0, 1.0));

    vec2 baseUV = texcoord;
    float d0h = texture(depthtex0, texcoord).r;
    float d1h = texture(depthtex1, texcoord).r;
    float d2h = texture(depthtex2, texcoord).r;
    bool isHand = (d1h < d2h - 0.0001);
    if (!isHand && isEyeInWater == 0) {
        float pixDist = linearizeDepth(clamp(d0h, 0.001, 0.9999));
        baseUV = applyLavaHeatUV(texcoord, pixDist, 0.0);
    } else if (!isHand && isEyeInWater == 1) {
        float tw = frameTimeCounter * 2.1;
        vec2 uwWave = vec2(
            sin(texcoord.y * 18.0 + tw) * 0.65 + cos(texcoord.x * 13.0 - tw * 0.85) * 0.35,
            cos(texcoord.x * 16.0 - tw * 0.9) * 0.65 + sin(texcoord.y * 12.0 + tw * 1.1) * 0.35
        ) * 0.0014;
        vec2 candUV = clamp(texcoord + uwWave, 0.002, 0.998);
        if (texture(depthtex1, candUV).r >= texture(depthtex2, candUV).r - 0.0001) {
            baseUV = candUV;
        }
    } else if (!isHand && isEyeInWater == 2) {
        float tl = frameTimeCounter * 3.8;
        vec2 lavaWave = vec2(
            sin(texcoord.y * 24.0 + tl) * 0.65 + cos(texcoord.x * 17.0 - tl * 0.8) * 0.35,
            cos(texcoord.x * 20.0 - tl * 1.1) * 0.65 + sin(texcoord.y * 15.0 + tl * 0.9) * 0.35
        ) * 0.0042;
        vec2 candUV = clamp(texcoord + lavaWave, 0.002, 0.998);
        if (texture(depthtex1, candUV).r >= texture(depthtex2, candUV).r - 0.0001) {
            baseUV = candUV;
        }
    }

    vec3 cM  = texture(colortex0, baseUV).rgb;
    vec3 cNW = texture(colortex0, baseUV + vec2(-invRes.x, -invRes.y)).rgb;
    vec3 cNE = texture(colortex0, baseUV + vec2( invRes.x, -invRes.y)).rgb;
    vec3 cSW = texture(colortex0, baseUV + vec2(-invRes.x,  invRes.y)).rgb;
    vec3 cSE = texture(colortex0, baseUV + vec2( invRes.x,  invRes.y)).rgb;

    vec3 lumaW = vec3(0.299, 0.587, 0.114);
    float lM  = dot(cM, lumaW);
    float lNW = dot(cNW, lumaW);
    float lNE = dot(cNE, lumaW);
    float lSW = dot(cSW, lumaW);
    float lSE = dot(cSE, lumaW);

    float lMin = min(lM, min(min(lNW, lNE), min(lSW, lSE)));
    float lMax = max(lM, max(max(lNW, lNE), max(lSW, lSE)));
    float contrast = lMax - lMin;

    vec3 col = cM;
    if (contrast > max(0.06, lMax * 0.14)) {
        vec2 dir = vec2(-((lNW + lNE) - (lSW + lSE)), ((lNW + lSW) - (lNE + lSE)));
        float dirLen = length(dir);
        if (dirLen > 0.001) {
            dir = clamp(dir / dirLen, -1.0, 1.0) * invRes * 0.85;
            vec3 cA = texture(colortex0, baseUV + dir).rgb;
            vec3 cB = texture(colortex0, baseUV - dir).rgb;
            col = mix(cM, (cA + cB) * 0.5, 0.42);
        }
    }

    col = applyDepthOfField(baseUV, col, focusDist, ign);

    if (!isHand && blindness > 0.01) {
        float bLod = 1.5 * blindness;
        vec2 bOff = invRes * (3.2 * blindness);
        vec3 bCol = textureLod(colortex0, baseUV, bLod).rgb * 0.36
                  + (textureLod(colortex0, clamp(baseUV + vec2( bOff.x,  bOff.y), 0.002, 0.998), bLod).rgb
                   + textureLod(colortex0, clamp(baseUV + vec2(-bOff.x,  bOff.y), 0.002, 0.998), bLod).rgb
                   + textureLod(colortex0, clamp(baseUV + vec2( bOff.x, -bOff.y), 0.002, 0.998), bLod).rgb
                   + textureLod(colortex0, clamp(baseUV + vec2(-bOff.x, -bOff.y), 0.002, 0.998), bLod).rgb) * 0.16;
        col = mix(col, bCol, clamp(blindness * 0.72, 0.0, 0.72));
    }

    #ifdef ENABLE_BLOOM
        float handSelfEmit = smoothstep(0.95, 1.85, dot(col, vec3(0.2126, 0.7152, 0.0722)));
        float bloomWeight = isHand ? (0.24 * handSelfEmit) : 0.24;
        col += texture(colortex3, baseUV).rgb * bloomWeight * (1.0 - blindness * 0.25);
    #endif
    if (!isHand && isEyeInWater == 0 && blindness < 0.35) {
        col += computeBlackHoleLensFlare(texcoord);
    }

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

    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    float sat = 1.14;
    #if VIBRANCE_LEVEL == 0
        sat = 1.02;
    #elif VIBRANCE_LEVEL == 2
        sat = 1.28;
    #endif
    col = mix(vec3(luma), col, sat);

    vec2 centered = texcoord - 0.5;
    float vig = 1.0 - dot(centered, centered) * 0.24;
    col *= clamp(vig, 0.0, 1.0);

    float edgeR = length((texcoord - 0.5) * vec2(1.15, 1.0)) * 2.0;
    if (isEyeInWater == 2) {
        float lavaEdge = smoothstep(0.22, 1.08, edgeR);
        float lavaPulse = 0.85 + 0.15 * sin(frameTimeCounter * 4.5 + texcoord.y * 8.0);
        col = mix(col, vec3(1.0, 0.34, 0.05) * lavaPulse, lavaEdge * 0.58);
    } else if (isEyeInWater == 3) {
        float softWave = frostNoise(texcoord * vec2(4.0, 3.0) + vec2(0.0, frameTimeCounter * 0.04)) * 0.14;
        float frostEdge = smoothstep(0.32, 1.12, edgeR + softWave);
        float innerIce = smoothstep(0.68, 1.25, edgeR + softWave * 0.6);
        col = mix(col, vec3(0.74, 0.88, 0.98), frostEdge * 0.52);
        col = mix(col, vec3(0.90, 0.96, 1.00), innerIce * 0.45);
        col *= vec3(0.93, 0.98, 1.04);
    }
    if (blindness > 0.001) {
        col *= (1.0 - smoothstep(0.32, 1.02, edgeR) * blindness * 0.85);
    }
    if (darknessFactor > 0.001) {
        col *= (1.0 - smoothstep(0.28, 1.05, edgeR) * darknessFactor * 0.72);
    }

    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));
    col += (ign - 0.5) / 255.0;

    color = vec4(clamp(col, 0.0, 1.0), 1.0);
}