#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform sampler2D colortex4;
uniform sampler2D depthtex1;
uniform sampler2D shadowtex0;
uniform sampler3D voxelLightBTex;

uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;
uniform vec3 skyColor;
uniform vec3 fogColor;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
uniform vec4 lightningBoltPosition;
uniform float viewWidth;
uniform float viewHeight;
uniform float alphaTestRef;
uniform int isEyeInWater;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 worldNormal;
in vec3 worldBitangent;
in vec3 worldPos;
in vec3 rawPlayerPosOut;
in vec3 playerPosOut;
in vec3 viewPosOut;
in float isWater;
in float isFlowing;
in float isGlass;
in float isPortal;

/* RENDERTARGETS: 0,5 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 glassMetaOut;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

float getSharpBoltFlicker(float t) {
    float f = fract(sin(floor(t * 36.0) * 127.1) * 43758.5453);
    return step(0.40, f) * 0.85 + 0.15;
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec2 hash22Grad(vec2 p) {
    vec2 h = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
    return -1.0 + 2.0 * fract(sin(h) * 43758.5453123);
}

vec3 snoiseDeriv(vec2 p) {
    const float K1 = 0.366025404;
    const float K2 = 0.211324865;

    vec2 i = floor(p + (p.x + p.y) * K1);
    vec2 a = p - i + (i.x + i.y) * K2;
    float m = step(a.y, a.x);
    vec2 o = vec2(m, 1.0 - m);
    vec2 b = a - o + K2;
    vec2 c = a - 1.0 + 2.0 * K2;

    vec3 h = max(0.5 - vec3(dot(a, a), dot(b, b), dot(c, c)), 0.0);
    vec3 h2 = h * h;
    vec3 h4 = h2 * h2;

    vec2 ga = hash22Grad(i);
    vec2 gb = hash22Grad(i + o);
    vec2 gc = hash22Grad(i + 1.0);

    vec3 n = vec3(dot(a, ga), dot(b, gb), dot(c, gc));
    float val = 70.0 * dot(h4, n);

    vec3 temp = -8.0 * h2 * h * n;
    vec2 grad = 70.0 * (
        h4.x * ga + temp.x * a +
        h4.y * gb + temp.y * b +
        h4.z * gc + temp.z * c
    );
    return vec3(val, grad);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm5(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 5; i++) {
        v += a * valueNoise(p);
        p = rot * p * 2.06 + vec2(19.3, 37.1);
        a *= 0.48;
    }
    return v;
}

vec3 sampleSkyAndCloudReflection(vec3 wPos, vec3 reflectDir, vec3 lightDir, vec3 sunDir, vec3 directCol, float dayFactor, float sunsetFactor, float rain, float thunder) {
    float up = clamp(reflectDir.y, 0.0, 1.0);
    float horiz = pow(1.0 - up, 2.6);

    vec3 dayZenith = vec3(0.028, 0.16, 0.68);
    vec3 dayHoriz  = vec3(0.36, 0.62, 0.92);
    vec3 sunsetZenith = vec3(0.03, 0.05, 0.24);
    vec3 sunsetHoriz  = vec3(0.95, 0.30, 0.07);
    vec3 nightZenith = vec3(0.003, 0.006, 0.018);
    vec3 nightHoriz  = vec3(0.010, 0.018, 0.042);

    vec3 daySky = mix(dayZenith, dayHoriz, horiz);
    vec3 sunsetSky = mix(sunsetZenith, sunsetHoriz, horiz);
    vec3 nightSky = mix(nightZenith, nightHoriz, horiz);

    vec3 skyRefl = mix(nightSky, mix(daySky, sunsetSky, sunsetFactor), dayFactor);
    skyRefl = mix(skyRefl, pow(max(fogColor, vec3(0.0)), vec3(2.2)), horiz * 0.45);
    float reflSunDot = max(dot(reflectDir, sunDir), 0.0);
    float reflMoonDot = max(dot(reflectDir, -sunDir), 0.0);
    float clearRefl = clamp(1.0 - rain * 0.85 - thunder * 0.5, 0.0, 1.0);
    skyRefl += vec3(1.0, 0.46, 0.14) * pow(reflSunDot, 4.0) * sunsetFactor * clearRefl * 1.15;
    skyRefl += mix(vec3(1.0, 0.93, 0.80), vec3(1.0, 0.54, 0.22), sunsetFactor)
             * pow(reflSunDot, 32.0) * smoothstep(-0.08, 0.12, sunDir.y) * clearRefl * 1.45;
    skyRefl += vec3(0.48, 0.68, 1.0) * pow(reflMoonDot, 36.0) * smoothstep(0.018, 0.14, -sunDir.y) * clearRefl * 0.52;
    skyRefl = mix(skyRefl, vec3(0.08, 0.10, 0.14) * (0.20 + 0.80 * dayFactor), rain * 0.78);
    skyRefl = mix(skyRefl, vec3(0.020, 0.026, 0.040) * (0.25 + 0.75 * dayFactor), thunder * 0.85);

    #if CLOUD_LAYERS > 0
        if (reflectDir.y > 0.025 && wPos.y < 205.0) {
            float tC = (212.0 - wPos.y) / reflectDir.y;
            if (tC < 4500.0) {
                vec3 hitP = wPos + reflectDir * tC;
                vec2 wind = vec2(frameTimeCounter * 2.5, frameTimeCounter * 0.9);
                vec2 uv = (hitP.xz + wind) * 0.0024;
                float base = fbm5(uv);
                float erosion = valueNoise(uv * 5.6 + vec2(0.6, -frameTimeCounter * 0.03)) * 0.62;
                float shape = base - erosion * mix(0.18, 0.09, max(rain * 0.7, thunder));

                float cov = mix(0.48, 0.25, rain);
                cov = mix(cov, 0.07, thunder);
                float cAlpha = smoothstep(cov, cov + 0.17, shape) * exp(-tC * 0.00042) * smoothstep(0.025, 0.14, reflectDir.y);

                if (cAlpha > 0.005) {
                    vec3 cLit = mix(vec3(0.006, 0.010, 0.020), vec3(0.86, 0.93, 1.00), dayFactor);
                    cLit = mix(cLit, vec3(1.05, 0.48, 0.30), sunsetFactor * 0.85 * dayFactor);
                    cLit += mix(vec3(0.35, 0.48, 0.72) * 0.20, directCol * 0.35, dayFactor) * pow(max(dot(reflectDir, lightDir), 0.0), 8.0);
                    cLit = mix(cLit, mix(vec3(0.008, 0.011, 0.018), vec3(0.18, 0.22, 0.28), dayFactor), rain * 0.82);
                    cLit = mix(cLit, mix(vec3(0.004, 0.005, 0.009), vec3(0.05, 0.06, 0.09), dayFactor), thunder * 0.88);
                    skyRefl = mix(skyRefl, cLit, clamp(cAlpha * 0.90, 0.0, 0.94));
                }
            }
        }
    #endif

    return skyRefl;
}

float getWaterCloudShadow(vec3 wPos, vec3 lightDir, float rain, float thunder, out float cloudCover) {
    cloudCover = 0.0;
    #if CLOUD_LAYERS == 0 || CLOUD_SHADOW_STRENGTH == 0
        return 1.0;
    #else
        if (lightDir.y < 0.06 || wPos.y > 250.0) return 1.0;
        float t = max(0.0, (208.0 - wPos.y) / max(lightDir.y, 0.14));
        vec3 hitPos = wPos + lightDir * t;

        vec2 wind = vec2(frameTimeCounter * 2.5, frameTimeCounter * 0.9);
        vec2 uv = (hitPos.xz + wind) * 0.0024;
        float base = fbm5(uv);
        float erosion = valueNoise(uv * 5.6 + vec2(0.6, -frameTimeCounter * 0.03)) * 0.62;
        float shape = base - erosion * mix(0.18, 0.09, max(rain * 0.7, thunder));

        float coverage = mix(0.45, 0.23, rain);
        coverage = mix(coverage, 0.07, thunder);

        float cloudMask = smoothstep(coverage - 0.02, coverage + 0.13, shape);
        float sunFade = smoothstep(0.06, 0.18, lightDir.y);
        cloudCover = cloudMask * sunFade * (1.0 - rain * 0.35);

        float minLit = 0.32;
        #if CLOUD_SHADOW_STRENGTH == 2
            minLit = 0.03;
        #endif
        return mix(1.0, minLit, cloudCover);
    #endif
}

vec3 getVoxelBlockLightTint(vec3 wPos, vec3 wNormal) {
    vec3 defaultTint = vec3(1.0, 0.54, 0.18);
    #ifndef ENABLE_VOXEL_LIGHT
        return defaultTint;
    #else
        vec3 vPosF = worldToVoxelPosF(wPos + wNormal * 0.50, cameraPosition);
        if (all(greaterThan(vPosF, vec3(1.0))) && all(lessThan(vPosF, vec3(VOXEL_SIZE_F - 1.0)))) {
            vec3 vRGB = texture(voxelLightBTex, vPosF / VOXEL_SIZE_F).rgb;
            float vPeak = max(vRGB.r, max(vRGB.g, vRGB.b));
            if (vPeak > 0.002) {
                vec3 normCol = vRGB / vPeak;
                float edgeFade = 1.0 - smoothstep(VOXEL_HALF_F - 8.0, VOXEL_HALF_F - 1.2, length(vPosF - vec3(VOXEL_HALF_F)));
                float blend = smoothstep(0.002, 0.04, vPeak) * edgeFade;
                return mix(defaultTint, normCol, blend);
            }
        }
        return defaultTint;
    #endif
}

void evalTeardrop(vec2 dp, float r, bool teardrop, inout vec2 outNorm, inout float outMask) {
    if (r <= 0.004) return;
    vec2 s = dp;
    if (teardrop) {
        float yn = clamp(dp.y / r, -1.0, 1.0);
        s.x *= mix(0.92, 1.32, smoothstep(-0.6, 0.85, yn));
        s.y *= mix(1.05, 0.72, smoothstep(-0.2, 0.90, yn));
    }
    float d = length(s);
    if (d < r) {
        float m = 1.0 - smoothstep(r * 0.72, r, d);
        if (m > outMask) {
            outMask = m;
            outNorm = (s / r);
        }
    }
}

vec3 evalGlassCrystalDrops(vec2 uv, float t, bool isVertical) {
    vec2 outNorm = vec2(0.0);
    float outMask = 0.0;

    if (!isVertical) {
        vec2 st = uv * 5.2;
        vec2 id = floor(st);
        vec2 gv = fract(st) - 0.5;
        vec2 rnd = hash22(id + 23.1);
        float speed = 0.14 + rnd.x * 0.10;
        float cId = floor(t * speed + rnd.y * 8.0);
        float cyc = fract(t * speed + rnd.y * 8.0);
        vec2 pRnd = hash22(id + cId * 17.3);
        if (pRnd.x > 0.35) {
            vec2 dp = gv - (pRnd - 0.5) * 0.56;
            float r = (0.11 + rnd.y * 0.07) * smoothstep(0.0, 0.15, cyc) * (1.0 - smoothstep(0.70, 1.0, cyc));
            evalTeardrop(dp, r, false, outNorm, outMask);
        }
        return vec3(outNorm, outMask);
    }

    vec2 grid = vec2(2.6, 0.9);
    vec2 st = uv * grid;
    st.y += t * 0.32;
    vec2 id = floor(st);
    vec2 gv = fract(st) - 0.5;
    vec2 rnd = hash22(id + 11.7);

    if (rnd.x > 0.22) {
        float w = uv.y * 7.0 + rnd.y * 6.28;
        float x = (rnd.x - 0.5) * 0.68;
        x += (0.34 - abs(x)) * sin(2.0 * w) * pow(sin(w), 4.0) * 0.35;

        float ty = t * 0.85 + rnd.y * 6.28;
        float y = -sin(ty + sin(ty + sin(ty) * 0.5)) * 0.36;

        vec2 cellScale = vec2(1.0, grid.x / grid.y);
        vec2 dp = (gv - vec2(x, y)) * vec2(1.0, 1.0 / cellScale.y);
        evalTeardrop(dp, 0.085, true, outNorm, outMask);

        float trailDist = gv.y - y;
        if (trailDist > 0.04 && trailDist < 0.36) {
            float subY = fract(uv.y * 10.0) - 0.5;
            vec2 tp = vec2(gv.x - x, subY * (grid.y / 10.0)) * vec2(1.0, 1.0 / cellScale.y);
            float tFade = smoothstep(0.04, 0.09, trailDist) * (1.0 - smoothstep(0.18, 0.36, trailDist));
            evalTeardrop(tp, 0.028 * tFade, false, outNorm, outMask);
        }
    }

    vec2 st2 = uv * 7.2;
    vec2 id2 = floor(st2);
    vec2 gv2 = fract(st2) - 0.5;
    vec2 rnd2 = hash22(id2 + 91.3);
    float spd2 = 0.10 + rnd2.x * 0.08;
    float cId2 = floor(t * spd2 + rnd2.y * 10.0);
    float cyc2 = fract(t * spd2 + rnd2.y * 10.0);
    vec2 pRnd2 = hash22(id2 + cId2 * 23.1);
    if (pRnd2.x > 0.42) {
        vec2 sp = gv2 - (pRnd2 - 0.5) * 0.58;
        float r2 = (0.09 + rnd2.y * 0.065) * smoothstep(0.0, 0.16, cyc2) * (1.0 - smoothstep(0.68, 1.0, cyc2));
        evalTeardrop(sp, r2, false, outNorm, outMask);
    }

    return vec3(outNorm, outMask);
}

vec3 computeWaterRainRipples(vec2 xz, float t, float strength, float thunder) {
    if (strength < 0.02) return vec3(0.0);
    vec2 grad = vec2(0.0);
    float thinRingSum = 0.0;
    float duty = mix(0.46, 0.62, thunder);

    for (int layer = 0; layer < 2; layer++) {
        vec2 p = xz * (layer == 0 ? 1.05 : 1.75) + vec2(float(layer) * 13.7);
        vec2 cell = floor(p);
        vec2 f = fract(p);

        vec2 cellRnd = hash22(cell + float(layer) * 51.3);
        float speed = 0.85 + cellRnd.x * 0.45 + thunder * 0.25;
        float timeVal = t * speed + cellRnd.y * 10.0;
        float cycleId = floor(timeVal);
        float cycle = fract(timeVal);

        if (cycle < duty) {
            float phase = cycle / duty;
            vec2 dropRnd = hash22(cell + vec2(cycleId * 13.7, float(layer) * 31.1));
            vec2 center = 0.22 + 0.56 * dropRnd;
            vec2 diff = f - center;
            float dist = length(diff);

            float radius = phase * 0.44;
            float ring = dist - radius;
            float fade = (1.0 - phase) * (1.0 - phase) * smoothstep(0.0, 0.08, phase);

            float slopeEnv = exp(-ring * ring * 380.0) * fade;
            float waveSlope = -sin(ring * 52.0) * slopeEnv;

            if (dist > 0.001) {
                grad += (diff / dist) * waveSlope * (layer == 0 ? 0.22 : 0.14);
            }
            float thinRing = exp(-ring * ring * 1250.0) * fade;
            thinRingSum += thinRing * (layer == 0 ? 0.80 : 0.50);
        }
    }
    return vec3(grad * strength, thinRingSum * strength);
}

vec3 distortShadowClipPos(vec3 clipPos) {
    float dist = length(clipPos.xy);
    float distortFactor = dist * 0.85 + 0.15;
    clipPos.xy /= distortFactor;
    clipPos.z *= 0.5;
    return clipPos;
}

float getWaterShadow(vec3 pPos, vec3 wNormal) {
    vec4 shadowClipPos = shadowProjection * (shadowModelView * vec4(pPos + wNormal * 0.06, 1.0));
    shadowClipPos.z -= 0.0012;
    shadowClipPos.xyz = distortShadowClipPos(shadowClipPos.xyz);
    vec3 sc = shadowClipPos.xyz * 0.5 + 0.5;
    if (sc.x < 0.0 || sc.x > 1.0 || sc.y < 0.0 || sc.y > 1.0 || sc.z > 1.0) {
        return 1.0;
    }
    float depthMap = texture(shadowtex0, sc.xy).r;
    return sc.z <= depthMap ? 1.0 : 0.0;
}

void addSimplexWaveLayer(vec2 p, float angle, vec2 scale, vec2 drift, float amp, inout vec2 grad, inout float hSum) {
    float c = cos(angle);
    float s = sin(angle);
    mat2 R = mat2(c, -s, s, c);
    vec2 q = (R * p) * scale + drift;
    vec3 n = snoiseDeriv(q);
    vec2 gWorld = transpose(R) * (n.yz * scale);
    grad += gWorld * amp;
    hSum += (n.x * 0.5 + 0.5) * amp;
}

float aaWaveLayer(float maxFreq, float pxFootprint) {
    return smoothstep(0.58, 0.14, maxFreq * pxFootprint);
}

vec2 computeStillOceanGrad(vec2 p, float t, float rain, float thunder, float viewDist, float pxFootprint, out float waveHeight, out float windPatch) {
    float chop = 1.0 + rain * 0.45 + thunder * 1.15;
    float spd  = 1.0 + rain * 0.20 + thunder * 0.45;
    float wt   = t * spd;

    float wp = snoiseDeriv(p * 0.018 + vec2(t * 0.03, t * 0.015)).x * 0.5 + 0.5;
    windPatch = mix(0.62, 1.42, smoothstep(0.18, 0.82, wp));

    vec2 grad = vec2(0.0);
    float hSum = 0.0;

    float midFade  = 1.0 - smoothstep(45.0, 160.0, viewDist);
    float fineFade = 1.0 - smoothstep(14.0, 62.0, viewDist);

    addSimplexWaveLayer(p, 0.28, vec2(0.14, 0.24), vec2(wt * 0.14, wt * 0.34), 0.105, grad, hSum);
    vec2 warp1 = p + grad * 1.25;
    addSimplexWaveLayer(warp1, -0.48, vec2(0.28, 0.46), vec2(-wt * 0.18, wt * 0.48), 0.052 * aaWaveLayer(0.46, pxFootprint), grad, hSum);
    vec2 warp2 = p - grad * 0.70;
    addSimplexWaveLayer(warp2, 0.96, vec2(0.58, 0.95), vec2(wt * 0.28, -wt * 0.62), 0.021 * (0.40 + 0.60 * midFade) * aaWaveLayer(0.95, pxFootprint), grad, hSum);
    if (midFade > 0.02) {
        addSimplexWaveLayer(p + grad * 0.45, -1.18, vec2(1.22, 1.95), vec2(-wt * 0.46, wt * 0.88), 0.0072 * midFade * aaWaveLayer(1.95, pxFootprint), grad, hSum);
    }
    if (fineFade > 0.02) {
        addSimplexWaveLayer(p, 0.52, vec2(2.35, 3.60), vec2(wt * 0.68, wt * 1.15), 0.0024 * fineFade * aaWaveLayer(3.60, pxFootprint), grad, hSum);
    }

    float distPatchBlend = smoothstep(8.0, 38.0, viewDist);
    grad *= chop * mix(1.0, windPatch, distPatchBlend);
    waveHeight = clamp(hSum * 4.4, 0.0, 1.0);
    return grad;
}

vec2 computeFlowingStreamGrad(vec2 p, vec2 flowDir, float slopeLen, float t, float pxFootprint, out float flowH, out float rapidsFoam) {
    float cycle = t * 0.85;
    float ph0 = fract(cycle);
    float ph1 = fract(cycle + 0.5);
    float blend = abs(2.0 * ph0 - 1.0);

    float travel = mix(1.35, 2.45, clamp(slopeLen * 2.8, 0.0, 1.0));
    vec2 p0 = p - flowDir * (ph0 * travel);
    vec2 p1 = p - flowDir * (ph1 * travel);

    float ax = flowDir.x * flowDir.x;
    float az = flowDir.y * flowDir.y;
    vec2 sX = vec2(0.75, 1.85);
    vec2 sZ = vec2(1.85, 0.75);

    vec3 n0X = snoiseDeriv(p0 * sX);
    vec3 n0Z = snoiseDeriv(p0 * sZ);
    float v0 = n0X.x * ax + n0Z.x * az;
    vec2 g0 = (n0X.yz * sX) * ax + (n0Z.yz * sZ) * az;

    vec3 n1X = snoiseDeriv(p1 * sX + vec2(17.3, 31.7));
    vec3 n1Z = snoiseDeriv(p1 * sZ + vec2(17.3, 31.7));
    float v1 = n1X.x * ax + n1Z.x * az;
    vec2 g1 = (n1X.yz * sX) * ax + (n1Z.yz * sZ) * az;

    float vA = mix(v0, v1, blend);
    vec2 gA = mix(g0, g1, blend);

    float aaB = aaWaveLayer(2.60, pxFootprint);
    vec3 m0 = snoiseDeriv(p0 * 2.60 + vec2(5.1, 9.7));
    vec3 m1 = snoiseDeriv(p1 * 2.60 + vec2(23.4, 13.9));
    float vB = mix(m0.x, m1.x, blend);
    vec2 gB = mix(m0.yz, m1.yz, blend) * (2.60 * aaB);

    flowH = clamp((vA * 0.5 + 0.5) * 0.65 + (vB * 0.5 + 0.5) * 0.35, 0.0, 1.0);

    float steepness = smoothstep(0.20, 0.48, slopeLen);
    rapidsFoam = smoothstep(0.68, 0.94, flowH) * steepness * 0.20;

    return gA * 0.038 + gB * 0.014;
}

float causticsCell(vec2 p, float t) {
    vec2 n = floor(p);
    vec2 f = fract(p);
    float d1 = 2.0;
    float d2 = 2.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 g = vec2(float(x), float(y));
            vec2 o = hash22(n + g);
            o = 0.5 + 0.40 * sin(t * 1.15 + 6.2831 * o);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < d1) {
                d2 = d1;
                d1 = d;
            } else if (d < d2) {
                d2 = d;
            }
        }
    }
    float edge = sqrt(d2) - sqrt(d1);
    return exp(-edge * 11.5);
}

vec3 computePrismCaustics(vec2 xz, float t) {
    vec2 p1 = xz * 0.82 + vec2(t * 0.14, t * 0.09);
    vec2 p2 = mat2(0.8, -0.6, 0.6, 0.8) * xz * 1.18 - vec2(t * 0.16, -t * 0.10);
    float c1 = causticsCell(p1, t);
    float c2 = causticsCell(p2, t * 1.15 + 1.7);
    vec3 prism = vec3(
        c1 * 0.72 + c2 * 0.36,
        (c1 + c2) * 0.56,
        c1 * 0.36 + c2 * 0.72
    );
    return pow(clamp(prism, 0.0, 1.2), vec3(1.5)) * 0.55;
}

vec4 traceWaterSSR(vec3 viewPos, vec3 viewNormal, vec3 geomViewN, float waterPlayerY, float viewDist, bool rejectBelowSurface) {
    #ifndef ENABLE_WATER_SSR
        return vec4(0.0);
    #else
        vec3 viewDir = normalize(viewPos);
        vec3 reflDir = reflect(viewDir, viewNormal);
        if (reflDir.z > 0.06) return vec4(0.0);
        float zFade = 1.0 - smoothstep(-0.20, 0.06, reflDir.z);

        vec3 rayPos = viewPos + geomViewN * max(0.035, viewDist * 0.004);
        vec3 prevPos = rayPos;
        float stepSize = clamp(viewDist * 0.030, 0.07, 0.42);

        for (int i = 0; i < 36; i++) {
            prevPos = rayPos;
            rayPos += reflDir * stepSize;
            stepSize *= 1.14;

            vec4 proj = gbufferProjection * vec4(rayPos, 1.0);
            if (proj.w <= 0.0) break;
            vec3 ndc = proj.xyz / proj.w;
            vec2 uv = ndc.xy * 0.5 + 0.5;
            if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) break;

            float sceneDepth = texture(depthtex1, uv).r;
            if (sceneDepth >= 0.999) continue;

            float rayDepth = ndc.z * 0.5 + 0.5;
            if (rayDepth > sceneDepth && rayDepth < 0.999) {
                vec3 lo = prevPos;
                vec3 hi = rayPos;
                vec2 hitUV = uv;
                float hitDepth = sceneDepth;
                for (int r = 0; r < 4; r++) {
                    vec3 mid = (lo + hi) * 0.5;
                    vec4 mp = gbufferProjection * vec4(mid, 1.0);
                    vec3 mndc = mp.xyz / mp.w;
                    vec2 muv = mndc.xy * 0.5 + 0.5;
                    float md = texture(depthtex1, clamp(muv, 0.0, 1.0)).r;
                    if (md < 0.999 && mndc.z * 0.5 + 0.5 > md) {
                        hi = mid;
                        hitUV = muv;
                        hitDepth = md;
                    } else {
                        lo = mid;
                    }
                }

                if (hitDepth >= 0.999) continue;
                vec4 sView = gbufferProjectionInverse * vec4(vec3(hitUV, hitDepth) * 2.0 - 1.0, 1.0);
                float actualZ = sView.z / sView.w;
                float thickness = max(0.38, stepSize * 1.40);

                if (actualZ - hi.z < thickness && actualZ - hi.z > -0.25) {
                    if (rejectBelowSurface) {
                        vec3 hitPlayer = (gbufferModelViewInverse * vec4(sView.xyz / sView.w, 1.0)).xyz;
                        if (hitPlayer.y < waterPlayerY - 0.14) continue;
                    }
                    vec2 edge = smoothstep(0.0, 0.14, hitUV) * (1.0 - smoothstep(0.86, 1.0, hitUV));
                    float edgeFade = edge.x * edge.y * zFade;
                    vec3 reflCol = texture(colortex4, clamp(hitUV, 0.0, 1.0)).rgb;
                    return vec4(reflCol, edgeFade);
                }
            }
        }
        return vec4(0.0);
    #endif
}

void main() {
    float waterFootprint = clamp(length(fwidth(worldPos.xz)), 0.001, 2.0);
    float wfFootprint = clamp(length(fwidth(worldPos)), 0.001, 2.0);
    vec3 baseNormal = safeNormalize(worldNormal);
    vec3 viewDirWorld = safeNormalize(-playerPosOut);
    vec3 sunDir = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 lightDir = safeNormalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    float viewDist = length(playerPosOut);

    float sunHeight = sunDir.y;
    float dayFactor = smoothstep(-0.08, 0.24, sunHeight);
    float sunsetFactor = clamp(1.0 - abs(sunHeight - 0.05) / 0.22, 0.0, 1.0);
    float sunHorizonFade  = smoothstep(0.018, 0.14, sunHeight)  * smoothstep(0.018, 0.075, lightDir.y) * step(0.0, dot(lightDir, sunDir));
    float moonHorizonFade = smoothstep(0.018, 0.14, -sunHeight) * smoothstep(0.018, 0.075, lightDir.y) * step(0.0, -dot(lightDir, sunDir));
    float weatherAtten = clamp(1.0 - rainStrength * 0.80 - thunderStrength * 0.35, 0.015, 1.0);

    vec3 daySunCol = vec3(1.0, 0.94, 0.84) * 2.45;
    vec3 sunsetCol = vec3(1.0, 0.42, 0.12) * 2.35;
    vec3 nightMoonCol = vec3(0.32, 0.50, 0.92) * 0.38;
    vec3 directCol = (mix(daySunCol, sunsetCol, sunsetFactor) * sunHorizonFade + nightMoonCol * moonHorizonFade) * weatherAtten;

    float skyLight = clamp(lmcoord.y, 0.0, 1.0);
    float blockLight = clamp(lmcoord.x, 0.0, 1.0);
    vec3 placedTint = getVoxelBlockLightTint(worldPos, baseNormal);
    vec3 torchLight = placedTint * pow(blockLight, 2.0) * 2.25;
    torchLight += computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, viewDist, 0.72);

    vec3 boltFlash = vec3(0.0);
    if (lightningBoltPosition.w > 0.5) {
        float bDist = length(playerPosOut - lightningBoltPosition.xyz);
        float flick = getSharpBoltFlicker(frameTimeCounter);
        boltFlash = vec3(0.42, 0.58, 0.88) * (0.65 / (1.0 + bDist * bDist * 0.0008)) * flick * skyLight;
    }

    float cloudCover = 0.0;
    float cloudShad = getWaterCloudShadow(worldPos, lightDir, rainStrength, thunderStrength, cloudCover);

    // 地形(deferred.fsh)と100%完全同一の環境光（雨・雷雨・夜でも氷やガラスが浮かない！）
    float hemi = mix(0.68, 1.0, baseNormal.y * 0.5 + 0.5);
    vec3 dayAmbient = vec3(0.32, 0.48, 0.74) * 0.58;
    vec3 sunsetAmbient = vec3(0.42, 0.30, 0.48) * 0.50;
    vec3 nightAmbient = vec3(0.06, 0.10, 0.20) * 0.52;
    vec3 skyAmbient = mix(nightAmbient, mix(dayAmbient, sunsetAmbient, sunsetFactor), dayFactor);
    skyAmbient = mix(skyAmbient, vec3(0.20, 0.24, 0.31) * (0.34 + 0.34 * dayFactor), rainStrength * 0.78);
    skyAmbient = mix(skyAmbient, vec3(0.07, 0.09, 0.13) * (0.45 + 0.55 * dayFactor), thunderStrength * 0.80);
    #if CLOUD_SHADOW_STRENGTH == 2
        skyAmbient *= mix(vec3(1.0), vec3(0.66, 0.72, 0.84), cloudCover * dayFactor);
    #elif CLOUD_SHADOW_STRENGTH == 1
        skyAmbient *= mix(vec3(1.0), vec3(0.82, 0.86, 0.92), cloudCover * dayFactor);
    #endif

    bool isNether = (fogColor.r > fogColor.b * 1.8 + 0.08 && fogColor.g < 0.16);
    vec3 baseCaveCol = vec3(0.011, 0.014, 0.020);
    #if CAVE_DARKNESS == 0
        baseCaveCol = vec3(0.028, 0.032, 0.042);
    #elif CAVE_DARKNESS == 2
        baseCaveCol = vec3(0.0035, 0.0045, 0.0070);
    #endif
    vec3 caveAmbient = baseCaveCol + pow(max(fogColor, vec3(0.0)), vec3(2.2)) * (isNether ? 0.095 : 0.012);
    vec3 unifiedAmbient = ((skyAmbient + boltFlash) * pow(skyLight, 1.35) + caveAmbient) * hemi;

    // ========== 1. 静止水・流れる水・透き通る滝 ==========
    if (isWater > 0.5) {
        vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);

        vec3 dPdx = dFdx(rawPlayerPosOut);
        vec3 dPdy = dFdy(rawPlayerPosOut);
        vec3 rawCross = cross(dPdx, dPdy);
        vec3 geomN = (length(rawCross) > 0.000001) ? normalize(rawCross) : baseNormal;
        if (dot(geomN, baseNormal) < 0.0) geomN = -geomN;

        bool isWaterfall = (abs(baseNormal.y) <= 0.40 || abs(geomN.y) <= 0.40);

        if (!isWaterfall && (isEyeInWater == 1 || baseNormal.y < -0.40 || dot(geomN, viewDirWorld) < -0.05)) {
            float dummyH, dummyWP;
            vec2 gUp = computeStillOceanGrad(worldPos.xz, frameTimeCounter, rainStrength, thunderStrength, viewDist, waterFootprint, dummyH, dummyWP);
            vec3 nUp = normalize(vec3(-gUp.x * 0.42, 1.0, -gUp.y * 0.42));
            vec3 nUnder = -nUp;

            // 物理的なスネルの窓の臨界角 (水中 n=1.333 -> 空気 n=1.0: θc = 48.6°, cos(θc) ≈ 0.6614)
            float cosTheta = clamp(dot(nUnder, viewDirWorld), 0.0, 1.0);
            float tir = 1.0 - smoothstep(0.54, 0.72, cosTheta);
            float winT = clamp((cosTheta - 0.54) / 0.46, 0.0, 1.0);
            float uwFresnel = clamp(0.03 + 0.97 * pow(1.0 - winT, 3.4), 0.03, 1.0);
            float reflMix = max(tir, uwFresnel);

            // スネルの窓の内側：波でゆらめく空・太陽・星を透過屈折
            vec2 refrUV = clamp(screenUV + nUp.xz * 0.022, 0.002, 0.998);
            vec3 skyThrough = texture(colortex4, refrUV).rgb;
            if (any(isnan(skyThrough)) || any(isinf(skyThrough))) skyThrough = vec3(0.0);
            skyThrough *= vec3(0.84, 0.98, 1.04);

            // スネルの窓の外側：本物のSSR全反射をターコイズ水中霧と柔らかく融合させる！
            vec3 viewNUnder = safeNormalize(mat3(gbufferModelView) * nUnder);
            vec3 viewGeomUnder = safeNormalize(mat3(gbufferModelView) * (-geomN));
            vec4 uwSSR = traceWaterSSR(viewPosOut, viewNUnder, viewGeomUnder, playerPosOut.y, viewDist, false);
            vec3 uwWaterMist = vec3(0.055, 0.25, 0.36) * (0.28 + 0.72 * dayFactor) * max(skyLight, 0.22)
                             + torchLight * 0.38 + boltFlash * 0.30;
            vec3 uwReflSample = mix(uwWaterMist * 0.92, uwSSR.rgb * vec3(0.58, 0.94, 1.04) + uwWaterMist * 0.42, uwSSR.a * 0.62);
            vec3 uwInternalRefl = mix(uwReflSample, uwWaterMist * 1.25, 0.28);

            // 臨界角の縁に揺らめく銀色＆ほのかなプリズム光彩
            float rimBand = smoothstep(0.54, 0.66, cosTheta) * (1.0 - smoothstep(0.66, 0.76, cosTheta));
            vec3 rimCol = mix(vec3(0.35, 0.85, 1.0), vec3(0.95, 0.98, 1.05), 0.5) * rimBand * (0.14 + 0.22 * dayFactor) * max(skyLight, 0.25);
            float sparkle = pow(max(dot(nUp, lightDir), 0.0), 56.0) * 0.55 * skyLight * cloudShad;

            vec3 finalUnder = mix(skyThrough, uwInternalRefl, reflMix) + rimCol + directCol * sparkle * 0.30;
            color = vec4(finalUnder, clamp(mix(0.84, 0.96, reflMix), 0.84, 0.96));
            glassMetaOut = vec4(0.0);
            return;
        }

        float waveHeight = 0.5;
        float rippleRing = 0.0;
        float windPatch = 1.0;
        float streamFoam = 0.0;
        vec2 activeFlowDir = vec2(0.0);
        float activeFlowAmt = 0.0;
        vec2 finalGrad = vec2(0.0);
        vec3 n = geomN;

        if (!isWaterfall) {
            float slopeLen = clamp(length(geomN.xz), 0.0, 0.65);
            float slopeMask = smoothstep(0.015, 0.070, slopeLen);
            activeFlowAmt = clamp(max(slopeMask, isFlowing * 0.85), 0.0, 1.0);

            vec2 gradStill = vec2(0.0);
            float stillH = 0.5;
            if (activeFlowAmt < 0.99) {
                gradStill = computeStillOceanGrad(worldPos.xz, frameTimeCounter, rainStrength, thunderStrength, viewDist, waterFootprint, stillH, windPatch);
            }

            vec2 gradFlow = vec2(0.0);
            float flowH = 0.5;
            if (activeFlowAmt > 0.01) {
                vec2 btXZ = worldBitangent.xz;
                vec2 fallbackDir = (length(btXZ) > 0.01) ? normalize(btXZ) : vec2(1.0, 0.0);
                activeFlowDir = (slopeLen > 0.015) ? (geomN.xz / max(length(geomN.xz), 0.001)) : fallbackDir;
                gradFlow = computeFlowingStreamGrad(worldPos.xz, activeFlowDir, slopeLen, frameTimeCounter, waterFootprint, flowH, streamFoam);
            }

            finalGrad = mix(gradStill, gradFlow, activeFlowAmt);
            waveHeight = mix(stillH, flowH, activeFlowAmt);
            windPatch = mix(windPatch, 1.0, activeFlowAmt);

            float distFade = 1.0 - smoothstep(12.0, 28.0, viewDist);
            float rippleMask = rainStrength * smoothstep(0.80, 0.95, skyLight) * distFade * (1.0 - activeFlowAmt * 0.75);
            vec3 rip = computeWaterRainRipples(worldPos.xz, frameTimeCounter, rippleMask, thunderStrength);
            finalGrad += rip.xy;
            rippleRing = rip.z;

            n = safeNormalize(geomN + vec3(-finalGrad.x, 0.0, -finalGrad.y));
        } else {
            vec3 sideTan = (abs(baseNormal.x) > 0.5) ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
            float sideX = (abs(baseNormal.x) > 0.5) ? worldPos.z : worldPos.x;
            float sideY = worldPos.y;
            float tFall = frameTimeCounter;

            vec3 wf1 = snoiseDeriv(vec2(sideX * 2.85, sideY * 0.85 + tFall * 4.2));
            vec3 wf2 = snoiseDeriv(vec2(sideX * 5.20 + wf1.x * 0.14, sideY * 1.75 + tFall * 6.2));
            float aaWf1 = aaWaveLayer(2.85, wfFootprint);
            float aaWf2 = aaWaveLayer(5.20, wfFootprint);
            float gx = wf1.y * 2.85 * (0.018 * aaWf1) + wf2.y * 5.20 * (0.0065 * aaWf2);
            float gy = wf1.z * 0.85 * (0.018 * aaWf1) + wf2.z * 1.75 * (0.0065 * aaWf2);

            n = safeNormalize(baseNormal + sideTan * (-gx) + vec3(0.0, -gy, 0.0));
            float ribbon = (wf1.x * 0.5 + 0.5) * 0.62 + (wf2.x * 0.5 + 0.5) * 0.38;
            streamFoam = smoothstep(0.62, 0.90, ribbon) * 0.28;
            waveHeight = ribbon;
        }

        float terrainDepth = texture(depthtex1, screenUV).r;
        vec4 terrainView = gbufferProjectionInverse * vec4(vec3(screenUV, terrainDepth) * 2.0 - 1.0, 1.0);
        terrainView.xyz /= terrainView.w;
        float waterDepth = (terrainDepth >= 0.9999) ? 40.0 : max(0.0, length(terrainView.xyz) - length(viewPosOut));

        float shadow = getWaterShadow(playerPosOut, geomN) * cloudShad * max(sunHorizonFade, moonHorizonFade);

        vec3 viewN = safeNormalize(mat3(gbufferModelView) * n);
        float refrScale = isWaterfall
            ? (clamp(waterDepth * 0.0055, 0.0, 0.0055) / (1.0 + viewDist * 0.08))
            : (clamp(waterDepth * 0.0085, 0.0, 0.025) / (1.0 + viewDist * 0.045));
        vec2 refrUV = clamp(screenUV + viewN.xy * refrScale, 0.002, 0.998);
        float refrDepth = texture(depthtex1, refrUV).r;
        if (refrDepth <= gl_FragCoord.z + 0.00001) {
            refrUV = screenUV;
            refrDepth = terrainDepth;
        }
        vec3 underCol = texture(colortex4, refrUV).rgb;

        vec4 refrView = gbufferProjectionInverse * vec4(vec3(refrUV, refrDepth) * 2.0 - 1.0, 1.0);
        refrView.xyz /= refrView.w;
        float effDepth = (refrDepth >= 0.9999) ? 40.0 : max(0.0, length(refrView.xyz) - length(viewPosOut));
        vec3 terrainWorldPos = (gbufferModelViewInverse * vec4(refrView.xyz, 1.0)).xyz + cameraPosition;

        if (isWaterfall) {
            effDepth = min(effDepth, 0.68);
        }

        vec3 absorbSigma = mix(vec3(0.45, 0.145, 0.082), vec3(0.55, 0.24, 0.18), thunderStrength * 0.6);
        vec3 transmittance = exp(-effDepth * absorbSigma);

        vec3 ambientSky = mix(vec3(0.05, 0.09, 0.18), vec3(0.32, 0.50, 0.74), dayFactor) * 0.68;
        ambientSky *= mix(1.0, 0.42, thunderStrength);
        #if CLOUD_SHADOW_STRENGTH == 2
            ambientSky *= mix(vec3(1.0), vec3(0.68, 0.74, 0.86), cloudCover * dayFactor);
        #endif

        vec3 shallowTint = mix(vec3(0.018, 0.28, 0.34), vec3(0.012, 0.10, 0.14), thunderStrength * 0.65);
        vec3 deepTint    = vec3(0.004, 0.036, 0.115);
        vec3 waterScatter = mix(shallowTint, deepTint, 1.0 - exp(-effDepth * 0.16));
        waterScatter *= mix(0.88, 1.12, clamp(windPatch * 0.65, 0.0, 1.0));
        waterScatter *= (ambientSky * pow(skyLight, 1.2) * 1.12 + directCol * shadow * 0.42 + torchLight + boltFlash + vec3(0.018, 0.026, 0.038));

        vec3 causticLight = vec3(0.0);
        if (!isWaterfall) {
            float causticsFade = exp(-effDepth * 0.30) * smoothstep(0.08, 0.60, effDepth) * (1.0 - smoothstep(18.0, 42.0, viewDist));
            float cWeight = causticsFade * shadow * skyLight;
            if (cWeight > 0.005) {
                vec2 causticUV = terrainWorldPos.xz + lightDir.xz * effDepth * 0.22;
                vec3 caustics = computePrismCaustics(causticUV, frameTimeCounter);
                causticLight = directCol * caustics * cWeight * 0.24 * transmittance;
            }
        }

        float sssDir = pow(max(dot(-viewDirWorld, lightDir), 0.0), 4.0) * (0.35 + 0.65 * waveHeight);
        vec3 waterSSS = vec3(0.03, 0.46, 0.42) * directCol * shadow * skyLight * sssDir * 0.42 * (1.0 - exp(-effDepth * 0.6));

        vec3 transmitted = underCol * transmittance + waterScatter * (1.0 - transmittance) + causticLight + waterSSS;

        float reflWaveScale = mix(0.62, 0.95, smoothstep(3.0, 22.0, viewDist));
        vec3 reflN = isWaterfall ? n : safeNormalize(geomN + vec3(-finalGrad.x, 0.0, -finalGrad.y) * reflWaveScale);
        vec3 reflectDir = reflect(-viewDirWorld, reflN);
        if (!isWaterfall && reflectDir.y < 0.015) {
            vec3 flatRefl = reflect(-viewDirWorld, geomN);
            float fixT = clamp((0.02 - reflectDir.y) / max(flatRefl.y - reflectDir.y, 0.02), 0.0, 1.0);
            reflN = safeNormalize(mix(reflN, geomN, fixT));
            reflectDir = reflect(-viewDirWorld, reflN);
        }

        vec3 skyRefl = sampleSkyAndCloudReflection(worldPos, reflectDir, lightDir, sunDir, directCol, dayFactor, sunsetFactor, rainStrength, thunderStrength);
        vec3 caveReflFallback = vec3(0.014, 0.020, 0.032) + torchLight * 0.22;
        skyRefl = mix(caveReflFallback, skyRefl + boltFlash * 0.5, pow(skyLight, 1.45));

        vec3 totalRefl = skyRefl;
        if (!isWaterfall) {
            vec3 reflViewN = safeNormalize(mat3(gbufferModelView) * reflN);
            vec3 geomViewN = safeNormalize(mat3(gbufferModelView) * geomN);
            vec4 ssr = traceWaterSSR(viewPosOut, reflViewN, geomViewN, playerPosOut.y, viewDist, true);
            totalRefl = mix(skyRefl, ssr.rgb * 1.12, ssr.a * 0.96);
        }

        float cosV = clamp(dot(viewDirWorld, reflN), 0.0, 1.0);
        float fresnel = clamp(0.045 + 0.955 * pow(1.0 - cosV, 3.6), 0.045, 0.98);
        if (isWaterfall) {
            fresnel = clamp(fresnel * 0.40, 0.04, 0.42);
        } else {
            fresnel = clamp(fresnel * mix(1.12, 0.92, smoothstep(0.62, 1.42, windPatch)), 0.04, 0.98);
        }

        vec3 dNdx = dFdx(n);
        vec3 dNdy = dFdy(n);
        float nVar = clamp(dot(dNdx, dNdx) + dot(dNdy, dNdy), 0.0, 0.5);

        vec3 halfVec = safeNormalize(lightDir + viewDirWorld);
        float NdotH = max(dot(n, halfVec), 0.0);
        float NdotL = max(dot(n, lightDir), 0.0);

        float baseRough = isWaterfall ? 0.13 : mix(0.032, 0.056, smoothstep(0.62, 1.42, windPatch));
        float aaRough1 = clamp(sqrt(baseRough * baseRough + nVar * 1.20), 0.030, 0.42);
        float a1 = aaRough1 * aaRough1;
        float a1Sq = a1 * a1;
        float denom1 = NdotH * NdotH * (a1Sq - 1.0) + 1.0;
        float D1 = a1Sq / max(3.14159 * denom1 * denom1, 0.0003);

        float aaRough2 = clamp(sqrt(0.16 * 0.16 + nVar * 1.0), 0.15, 0.55);
        float a2 = aaRough2 * aaRough2;
        float a2Sq = a2 * a2;
        float denom2 = NdotH * NdotH * (a2Sq - 1.0) + 1.0;
        float D2 = a2Sq / max(3.14159 * denom2 * denom2, 0.0005);

        float specMask = smoothstep(-0.02, 0.035, NdotL) * mix(0.45, 1.0, fresnel);
        float nightGlintBoost = mix(1.55, 1.0, dayFactor);
        float specEnergy = (min(D1 * 0.075, 9.5) + min(D2 * 0.18, 1.9)) * specMask * nightGlintBoost;
        vec3 specularCol = directCol * specEnergy * shadow * skyLight * (isWaterfall ? 0.48 : 1.0);

        float shoreFoam = 0.0;
        if (!isWaterfall && effDepth < 0.55) {
            float foamZone = (1.0 - smoothstep(0.04, 0.42, effDepth)) * smoothstep(0.0, 0.06, effDepth);
            vec2 foamP = worldPos.xz;
            float fWave = sin(foamP.x * 2.8 + foamP.y * 2.2 + frameTimeCounter * 1.8) * 0.5 + 0.5;
            float fNoise = valueNoise(foamP * 4.5 + vec2(frameTimeCounter * 0.35, -frameTimeCounter * 0.25));
            shoreFoam = smoothstep(0.55, 0.85, fNoise * 0.7 + fWave * 0.3 + foamZone * 0.25) * foamZone * (0.28 + 0.42 * thunderStrength);
        }
        float totalFoam = clamp(shoreFoam + streamFoam * 0.50, 0.0, 0.65);
        vec3 foamLight = (ambientSky * pow(skyLight, 1.2) * 0.95 + directCol * shadow * 0.45 + torchLight * 0.45 + boltFlash * 0.5 + vec3(0.040, 0.052, 0.068)) * vec3(0.92, 0.97, 1.04);
        vec3 foamCol = foamLight * totalFoam * 0.55;

        vec3 ringCol = (vec3(0.08, 0.11, 0.18) + ambientSky * 0.45 + torchLight * 0.28 + boltFlash * 0.45) * rippleRing * 0.09;

        vec3 finalCol = mix(transmitted, totalRefl, fresnel) + specularCol + foamCol + ringCol;
        float edgeAlpha = isWaterfall
            ? clamp(0.46 + smoothstep(0.0, 0.18, waterDepth) * 0.44, 0.46, 0.90)
            : ((terrainDepth < 0.9999) ? clamp(smoothstep(0.0, 0.07, waterDepth), 0.35, 1.0) : 0.95);
        color = vec4(finalCol, edgeAlpha);
        glassMetaOut = vec4(0.0);
        return;
    }

    // ========== 1.5 ネザーポータルの異次元空間歪み＆回転プラズマ渦 ==========
    if (isPortal > 0.5) {
        vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
        vec2 pUV = (abs(baseNormal.x) > 0.5) ? worldPos.zy : worldPos.xy;
        vec2 parOff = (abs(baseNormal.x) > 0.5) ? viewDirWorld.zy : viewDirWorld.xy;
        vec2 flowP = pUV + parOff * 0.16;

        float tP = frameTimeCounter;
        const mat2 R_A = mat2(0.80, -0.60, 0.60, 0.80);
        const mat2 R_B = mat2(0.60,  0.80, -0.80, 0.60);

        vec2 q1 = (R_A * flowP) * 0.95 + vec2(tP * 0.24, -tP * 0.34);
        vec2 q2 = (R_B * flowP) * 1.15 + vec2(-tP * 0.28, tP * 0.22);
        vec2 swirlOff = vec2(fbm5(q1) - 0.5, fbm5(q2) - 0.5);

        vec2 warped = flowP + swirlOff * 1.15;
        float v1 = fbm5((R_A * warped) * 1.35 + vec2(tP * 0.18, -tP * 0.42));
        float v2 = fbm5((R_B * warped) * 2.10 + vec2(-tP * 0.26, tP * 0.31) + 5.3);
        float waveEnergy = sin(warped.x * 3.0 + warped.y * 2.6 - tP * 1.45 + v1 * 4.5) * 0.5 + 0.5;
        float filament = smoothstep(0.48, 0.86, v1 * 0.55 + v2 * 0.45) * (0.65 + 0.35 * waveEnergy);
        float corePulse = 0.90 + 0.10 * sin(tP * 1.6 + v1 * 6.2831);

        vec2 refrOff = swirlOff * (0.026 / (1.0 + viewDist * 0.05));
        vec2 refrUV = clamp(screenUV + refrOff, 0.002, 0.998);
        vec3 bgWarp = texture(colortex4, refrUV).rgb;
        if (any(isnan(bgWarp)) || any(isinf(bgWarp))) bgWarp = vec3(0.0);

        vec3 voidDeep  = vec3(0.07, 0.012, 0.16);
        vec3 voidMag   = vec3(0.68, 0.11, 0.96);
        vec3 voidLilac = vec3(1.18, 0.55, 1.38);
        vec3 vortexCol = mix(voidDeep, voidMag, smoothstep(0.24, 0.72, v1));
        vortexCol = mix(vortexCol, voidLilac, filament * 0.78) * corePulse;

        float fresnel = pow(1.0 - clamp(dot(viewDirWorld, baseNormal), 0.0, 1.0), 3.0);
        vec3 portalCol = mix(bgWarp * vec3(0.80, 0.52, 1.05), vortexCol, 0.64 + filament * 0.28)
                       + vec3(0.75, 0.22, 1.15) * fresnel * 0.45
                       + torchLight * 0.10;
        color = vec4(portalCol, clamp(0.68 + filament * 0.28, 0.68, 0.96));
        glassMetaOut = vec4(0.0);
        return;
    }

    // ========== 2. ガラス＆板ガラス（環境光・反射を地形と100%完全統一！） ==========
    vec4 texCol = texture(gtexture, texcoord) * glcolor;
    vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);

    if (isGlass > 0.5) {
        vec3 albedo = pow(max(texCol.rgb, vec3(0.0)), vec3(2.2));
        float NdotL = max(dot(baseNormal, lightDir), 0.0);
        float shadow = getWaterShadow(playerPosOut, baseNormal) * cloudShad * smoothstep(0.05, 0.25, skyLight);

        vec3 halfVec = safeNormalize(lightDir + viewDirWorld);
        float spec = pow(max(dot(baseNormal, halfVec), 0.0), 96.0) * shadow * skyLight;
        float fresnel = clamp(0.04 + 0.96 * pow(1.0 - clamp(dot(viewDirWorld, baseNormal), 0.0, 1.0), 4.2), 0.0, 1.0);

        vec3 reflectDir = reflect(-viewDirWorld, baseNormal);
        vec3 skyEnv = sampleSkyAndCloudReflection(worldPos, reflectDir, lightDir, sunDir, directCol, dayFactor, sunsetFactor, rainStrength, thunderStrength) * pow(skyLight, 1.35);
        vec3 viewN = safeNormalize(mat3(gbufferModelView) * baseNormal);
        vec4 ssr = traceWaterSSR(viewPosOut, viewN, viewN, playerPosOut.y, viewDist, false);
        vec3 envRefl = mix(skyEnv, ssr.rgb, ssr.a * 0.85);

        vec2 dropNorm = vec2(0.0);
        float dropMask = 0.0;
        #ifdef ENABLE_GLASS_DROPS
            float rainOnGlass = rainStrength * smoothstep(0.45, 0.85, skyLight) * (1.0 - smoothstep(12.0, 26.0, viewDist));
            if (rainOnGlass > 0.02) {
                bool isVertical = abs(baseNormal.y) < 0.5;
                vec2 gUV = (abs(baseNormal.x) > 0.5) ? worldPos.zy : (isVertical ? worldPos.xy : worldPos.xz);
                float spd = 1.0 + thunderStrength * 0.65;
                vec3 dl = evalGlassCrystalDrops(gUV, frameTimeCounter * spd, isVertical);
                dropNorm = dl.xy;
                dropMask = dl.z * rainOnGlass;
            }
        #endif

        vec3 glassLit = albedo * (unifiedAmbient + directCol * NdotL * shadow + torchLight) + directCol * spec * 0.45;
        glassLit = mix(glassLit, envRefl, fresnel * 0.30 * skyLight);

        float fogPassFactor = (texCol.a < 0.88) ? clamp(1.0 - texCol.a * 0.35, 0.55, 1.0) : 0.0;
        float glassFlag = (texCol.a < 0.88) ? 1.0 : 0.0;

        if (dropMask > 0.02) {
            float nZ = sqrt(max(1.0 - dot(dropNorm, dropNorm), 0.05));
            vec3 sphereN = normalize(vec3(dropNorm, nZ));

            vec2 refrUV = clamp(screenUV - dropNorm * 0.020, 0.002, 0.998);
            vec3 refrBg = texture(colortex4, refrUV).rgb;

            if (texCol.a > 0.08 && texCol.a < 0.92) {
                refrBg = mix(refrBg, refrBg * albedo * 1.35, texCol.a * 0.45);
            }

            // 暗い場所で黒っぽい筋にならない澄んだ透明クリスタル水滴！
            float bottomShadow = 1.0 - smoothstep(0.55, 0.98, length(dropNorm)) * smoothstep(-0.1, 0.8, -dropNorm.y) * 0.14;
            float caustic = smoothstep(0.15, 0.85, -dropNorm.y) * 0.24;
            float specDot = pow(max(dot(sphereN, normalize(vec3(-0.35, 0.55, 0.75))), 0.0), 42.0);
            vec3 localEnv = max(refrBg * 1.4, unifiedAmbient * 0.8 + torchLight * 0.35 + boltFlash * 0.5);

            vec3 dropCol = refrBg * (bottomShadow + caustic) + localEnv * specDot * 0.58;
            float baseAlpha = (texCol.a < 0.08) ? (0.04 + fresnel * 0.14) : texCol.a;
            vec3 baseCol = (texCol.a < 0.08) ? (envRefl * 0.75 + directCol * spec * 0.5) : glassLit;

            color = vec4(mix(baseCol, dropCol, dropMask), mix(baseAlpha, 0.92, dropMask));
            glassMetaOut = vec4(0.0, fogPassFactor, glassFlag, 1.0);
            return;
        }

        if (texCol.a < 0.08) {
            float clearAlpha = clamp(0.03 + fresnel * 0.13, 0.02, 0.20);
            color = vec4(envRefl * 0.75 + directCol * spec * 0.5 + torchLight * 0.06, clearAlpha);
            glassMetaOut = vec4(0.0, 1.0, 1.0, 1.0);
            return;
        }

        color = vec4(glassLit, texCol.a);
        glassMetaOut = vec4(0.0, fogPassFactor, glassFlag, 1.0);
        return;
    }

    // ========== 3. 氷・スライム・ハチミツ（地形と100%完全同一の環境光で浮き感を根絶！） ==========
    if (texCol.a < alphaTestRef) {
        discard;
    }

    vec3 albedo = pow(max(texCol.rgb, vec3(0.0)), vec3(2.2));
    float NdotL = max(dot(baseNormal, lightDir), 0.0);
    float shadow = getWaterShadow(playerPosOut, baseNormal) * cloudShad * smoothstep(0.05, 0.25, skyLight);

    vec3 halfVec = safeNormalize(lightDir + viewDirWorld);
    float spec = pow(max(dot(baseNormal, halfVec), 0.0), 72.0) * shadow * skyLight;
    float fresnel = clamp(0.04 + 0.96 * pow(1.0 - clamp(dot(viewDirWorld, baseNormal), 0.0, 1.0), 4.0), 0.0, 1.0);

    vec3 reflectDir = reflect(-viewDirWorld, baseNormal);
    vec3 skyEnv = sampleSkyAndCloudReflection(worldPos, reflectDir, lightDir, sunDir, directCol, dayFactor, sunsetFactor, rainStrength, thunderStrength) * pow(skyLight, 1.35);
    vec3 viewN = safeNormalize(mat3(gbufferModelView) * baseNormal);
    vec4 ssr = traceWaterSSR(viewPosOut, viewN, viewN, playerPosOut.y, viewDist, false);
    vec3 envRefl = mix(skyEnv, ssr.rgb, ssr.a * 0.85);

    vec3 lit = albedo * (unifiedAmbient + directCol * NdotL * shadow + torchLight) + directCol * spec * 0.45;
    lit = mix(lit, envRefl, fresnel * 0.28 * skyLight);

    color = vec4(lit, texCol.a);
    glassMetaOut = vec4(0.0);
}