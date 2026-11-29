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
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
uniform float viewWidth;
uniform float viewHeight;
uniform float near;
uniform float far;
uniform int isEyeInWater;
uniform float blindness;
uniform float darknessFactor;
uniform ivec2 eyeBrightnessSmooth;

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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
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

// 12タップ＋ハードウェアミップマップ補間DoF（チラつき完全消滅＆負荷ほぼゼロ！）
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
        // ボケ半径に応じたミップマップでサンプル間の隙間とチラつきを完全に消去！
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

void evalLensTeardrop(vec2 dp, float r, bool teardrop, inout vec2 outNorm, inout float outMask) {
    if (r <= 0.004) return;
    vec2 s = dp;
    if (teardrop) {
        float yn = clamp(dp.y / r, -1.0, 1.0);
        s.x *= mix(0.92, 1.32, smoothstep(-0.6, 0.85, yn));
        s.y *= mix(1.05, 0.72, smoothstep(-0.2, 0.90, yn));
    }
    float d = length(s);
    if (d < r) {
        float m = 1.0 - smoothstep(r * 0.74, r, d);
        if (m > outMask) {
            outMask = m;
            outNorm = s / r;
        }
    }
}

vec3 evalCameraCrystalDrops(vec2 uv, float t, float aspect, float edgeMask, float thunder) {
    vec2 aUV = vec2(uv.x * aspect, uv.y);
    vec2 outNorm = vec2(0.0);
    float outMask = 0.0;

    vec2 grid1 = vec2(3.8, 1.3);
    vec2 st1 = aUV * grid1;
    st1.y += t * (0.20 + thunder * 0.12);
    vec2 id1 = floor(st1);
    vec2 gv1 = fract(st1) - 0.5;
    vec2 rnd1 = hash22(id1 + 31.7);

    if (rnd1.x > 0.36) {
        float w = aUV.y * 5.0 + rnd1.y * 6.28;
        float x = (rnd1.x - 0.5) * 0.66;
        x += (0.33 - abs(x)) * sin(2.0 * w) * pow(sin(w), 4.0) * 0.32;

        float ty = t * (0.62 + thunder * 0.24) + rnd1.y * 6.28;
        float y = -sin(ty + sin(ty + sin(ty) * 0.5)) * 0.35;

        float invRatio = grid1.y / grid1.x;
        vec2 dp1 = vec2(gv1.x - x, (gv1.y - y) * invRatio);
        evalLensTeardrop(dp1, 0.072 * (0.75 + 0.45 * rnd1.y), true, outNorm, outMask);

        float trailDist = gv1.y - y;
        if (trailDist > 0.05 && trailDist < 0.34) {
            float subY = fract(aUV.y * 14.0) - 0.5;
            vec2 tp = vec2(gv1.x - x, subY * (grid1.y / 14.0) * invRatio);
            float tFade = smoothstep(0.05, 0.10, trailDist) * (1.0 - smoothstep(0.18, 0.34, trailDist));
            evalLensTeardrop(tp, 0.022 * tFade, false, outNorm, outMask);
        }
    }

    vec2 st2 = aUV * 6.8;
    vec2 id2 = floor(st2);
    vec2 gv2 = fract(st2) - 0.5;
    vec2 rnd2 = hash22(id2 + 83.1);
    float speed2 = 0.11 + rnd2.x * 0.09;
    float cId2 = floor(t * speed2 + rnd2.y * 10.0);
    float cyc2 = fract(t * speed2 + rnd2.y * 10.0);
    vec2 pRnd2 = hash22(id2 + cId2 * 19.3);

    if (pRnd2.x > 0.48) {
        vec2 sp = gv2 - (pRnd2 - 0.5) * 0.56;
        float life = smoothstep(0.0, 0.14, cyc2) * (1.0 - smoothstep(0.62, 1.0, cyc2));
        float r2 = (0.085 + rnd2.y * 0.055) * life;
        evalLensTeardrop(sp, r2, false, outNorm, outMask);
    }

    return vec3(outNorm, outMask * edgeMask);
}

vec3 computeSunLensFlare(vec2 uv) {
    #ifndef ENABLE_LENS_FLARE
        return vec3(0.0);
    #else
        if (isEyeInWater == 1 || sunPosition.z >= 0.0) return vec3(0.0);

        vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
        float sunVisWeather = smoothstep(-0.04, 0.12, sunDir.y) * clamp(1.0 - rainStrength * 0.95 - thunderStrength, 0.0, 1.0);
        if (sunVisWeather < 0.01) return vec3(0.0);

        vec4 sunClip = gbufferProjection * vec4(sunPosition, 1.0);
        if (sunClip.w <= 0.0) return vec3(0.0);
        vec2 sunUV = (sunClip.xy / sunClip.w) * 0.5 + 0.5;
        if (sunUV.x < -0.25 || sunUV.x > 1.25 || sunUV.y < -0.25 || sunUV.y > 1.25) return vec3(0.0);

        float occl = 0.0;
        vec2 stepOff = vec2(0.008, 0.014);
        occl += step(0.9995, texture(depthtex1, clamp(sunUV, 0.0, 1.0)).r);
        occl += step(0.9995, texture(depthtex1, clamp(sunUV + vec2( stepOff.x, 0.0), 0.0, 1.0)).r);
        occl += step(0.9995, texture(depthtex1, clamp(sunUV + vec2(-stepOff.x, 0.0), 0.0, 1.0)).r);
        occl += step(0.9995, texture(depthtex1, clamp(sunUV + vec2(0.0,  stepOff.y), 0.0, 1.0)).r);
        occl += step(0.9995, texture(depthtex1, clamp(sunUV + vec2(0.0, -stepOff.y), 0.0, 1.0)).r);
        occl *= 0.2;
        if (occl < 0.01) return vec3(0.0);

        float aspect = viewWidth / max(viewHeight, 1.0);
        vec2 aspectVec = vec2(aspect, 1.0);
        vec2 axis = vec2(0.5) - sunUV;

        float sunset = clamp(1.0 - abs(sunDir.y - 0.05) / 0.24, 0.0, 1.0);
        vec3 baseTint = mix(vec3(1.0, 0.90, 0.72), vec3(1.0, 0.48, 0.18), sunset);

        vec3 flare = vec3(0.0);
        float d1 = length((uv - (sunUV + axis * 0.55)) * aspectVec);
        flare += baseTint * vec3(1.0, 0.85, 0.65) * (1.0 - smoothstep(0.01, 0.085, d1)) * 0.08;

        float d2 = length((uv - (sunUV + axis * 1.25)) * aspectVec);
        float ring2 = 1.0 - smoothstep(0.0, 0.032, abs(d2 - 0.075));
        flare += vec3(0.55, 0.82, 1.0) * ring2 * 0.038;

        float d3 = length((uv - (sunUV + axis * 1.65)) * aspectVec);
        flare += vec3(1.0, 0.62, 0.32) * (1.0 - smoothstep(0.005, 0.055, d3)) * 0.065;

        vec2 relSun = (uv - sunUV) * aspectVec;
        float streak = exp(-abs(relSun.y) * 55.0) * exp(-abs(relSun.x) * 3.8);
        flare += baseTint * streak * 0.12;

        float edgeFade = smoothstep(0.0, 0.25, 1.0 - length(sunUV - 0.5));
        return flare * occl * sunVisWeather * (0.35 + 0.65 * edgeFade);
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
    float aspect = viewWidth / max(viewHeight, 1.0);
    float ign = getIGN(gl_FragCoord.xy);

    vec4 camState = texelFetch(dofFocusTex, ivec2(0, 0), 0);
    float focusDist = (camState.r >= 0.5 && camState.r <= 12.5) ? camState.r : 11.5;
    float eyeExposure = 1.06;
    float darkAdapt = 0.0;
    #if EYE_ADAPTATION > 0
        if (camState.g >= 0.10 && camState.g <= 6.0) {
            eyeExposure = camState.g;
            darkAdapt = clamp(camState.b, 0.0, 1.0);
        }
    #endif
    eyeExposure = mix(eyeExposure, 1.0, clamp(max(blindness, darknessFactor * 0.8), 0.0, 1.0));

    vec2 sampleUV = texcoord;
    float lensDropMask = 0.0;
    vec2 lensDropNorm = vec2(0.0);
    float d0Hand = texture(depthtex0, texcoord).r;
    float d1Hand = texture(depthtex1, texcoord).r;
    float d2Hand = texture(depthtex2, texcoord).r;
    bool isHand = (d1Hand < d2Hand - 0.0001);

    #ifdef ENABLE_LENS_DROPS
        float outdoorFactor = smoothstep(228.0, 239.2, float(eyeBrightnessSmooth.y));
        float lensWet = rainStrength * outdoorFactor * float(isEyeInWater == 0);
        if (lensWet > 0.01) {
            vec2 pCentered = (texcoord - 0.5) * 2.0;
            float edgeMask = smoothstep(0.58, 0.98, length(pCentered * vec2(0.84, 1.0))) * lensWet;
            if (edgeMask > 0.005) {
                vec3 ld = evalCameraCrystalDrops(texcoord, frameTimeCounter, aspect, edgeMask, thunderStrength);
                lensDropNorm = ld.xy;
                lensDropMask = ld.z;
                sampleUV = clamp(texcoord - lensDropNorm * 0.026, 0.002, 0.998);
            }
        }
    #endif

    if (!isHand && isEyeInWater == 1) {
        float tw = frameTimeCounter * 2.1;
        vec2 uwWave = vec2(
            sin(texcoord.y * 18.0 + tw) * 0.65 + cos(texcoord.x * 13.0 - tw * 0.85) * 0.35,
            cos(texcoord.x * 16.0 - tw * 0.9) * 0.65 + sin(texcoord.y * 12.0 + tw * 1.1) * 0.35
        ) * 0.0014;
        vec2 candUV = clamp(texcoord + uwWave, 0.002, 0.998);
        if (texture(depthtex1, candUV).r >= texture(depthtex2, candUV).r - 0.0001) {
            sampleUV = candUV;
        }
    } else if (!isHand && isEyeInWater == 2) {
        float tl = frameTimeCounter * 3.8;
        vec2 lavaWave = vec2(
            sin(texcoord.y * 24.0 + tl) * 0.65 + cos(texcoord.x * 17.0 - tl * 0.8) * 0.35,
            cos(texcoord.x * 20.0 - tl * 1.1) * 0.65 + sin(texcoord.y * 15.0 + tl * 0.9) * 0.35
        ) * 0.0042;
        vec2 candUV = clamp(texcoord + lavaWave, 0.002, 0.998);
        if (texture(depthtex1, candUV).r >= texture(depthtex2, candUV).r - 0.0001) {
            sampleUV = candUV;
        }
    }

    vec2 heatUV = texcoord;
    if (!isHand && isEyeInWater == 0) {
        float centerDist = linearizeDepth(clamp(d0Hand, 0.001, 0.9999));
        heatUV = applyLavaHeatUV(texcoord, centerDist, 0.0);
    }

    vec2 baseUV = (isEyeInWater == 1 || isEyeInWater == 2) ? sampleUV : heatUV;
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

    if (lensDropMask > 0.02) {
        float nZ = sqrt(max(1.0 - dot(lensDropNorm, lensDropNorm), 0.05));
        vec3 sphereN = normalize(vec3(lensDropNorm, nZ));

        vec3 r0 = texture(colortex0, sampleUV).rgb;
        vec3 r1 = texture(colortex0, clamp(sampleUV + vec2( invRes.x * 1.4,  invRes.y * 1.4), 0.002, 0.998)).rgb;
        vec3 r2 = texture(colortex0, clamp(sampleUV + vec2(-invRes.x * 1.4,  invRes.y * 1.4), 0.002, 0.998)).rgb;
        vec3 r3 = texture(colortex0, clamp(sampleUV + vec2( invRes.x * 1.4, -invRes.y * 1.4), 0.002, 0.998)).rgb;
        vec3 r4 = texture(colortex0, clamp(sampleUV + vec2(-invRes.x * 1.4, -invRes.y * 1.4), 0.002, 0.998)).rgb;
        vec3 refracted = r0 * 0.44 + (r1 + r2 + r3 + r4) * 0.14;

        float rad = length(lensDropNorm);
        float bottomShadow = 1.0 - smoothstep(0.55, 0.98, rad) * smoothstep(-0.1, 0.85, -lensDropNorm.y) * 0.30;
        float caustic = smoothstep(0.10, 0.85, -lensDropNorm.y) * 0.24;
        float specDot = pow(max(dot(sphereN, normalize(vec3(-0.35, 0.55, 0.75))), 0.0), 48.0);
        vec3 envTint = max(refracted * 1.6, vec3(0.035, 0.05, 0.08));

        vec3 dropColor = refracted * (bottomShadow + caustic) + envTint * specDot * 0.55;
        col = mix(col, dropColor, lensDropMask);
    }

    #ifdef ENABLE_BLOOM
        vec2 bloomUV = (lensDropMask > 0.02) ? sampleUV : baseUV;
        float handSelfEmit = smoothstep(0.95, 1.85, dot(col, vec3(0.2126, 0.7152, 0.0722)));
        float bloomWeight = isHand ? (0.22 * handSelfEmit) : 0.22;
        col += texture(colortex3, bloomUV).rgb * bloomWeight * (1.0 - blindness * 0.25);
    #endif
    if (!isHand && isEyeInWater == 0 && blindness < 0.35) {
        col += computeSunLensFlare(texcoord);
    }

    col *= eyeExposure;

    if (darkAdapt > 0.01) {
        float pixLuma = dot(col, vec3(0.2126, 0.7152, 0.0722));
        float shadowMask = 1.0 - smoothstep(0.02, 0.22, pixLuma);
        vec3 rodVision = vec3(pixLuma * 0.86, pixLuma * 0.96, pixLuma * 1.15);
        col = mix(col, rodVision, darkAdapt * shadowMask * 0.22);
    }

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

    col *= vec3(1.025, 1.008, 0.975);
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    float sat = 1.14;
    #if VIBRANCE_LEVEL == 0
        sat = 1.02;
    #elif VIBRANCE_LEVEL == 2
        sat = 1.28;
    #endif
    col = mix(vec3(luma), col, sat);

    vec2 centered = texcoord - 0.5;
    float vig = 1.0 - dot(centered, centered) * 0.22;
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