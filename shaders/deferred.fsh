#version 330 compatibility
#include "/settings.glsl"

/*
const int colortex0Format = RGB16F;
const int colortex1Format = RGB16;
const int colortex3Format = RGB16F;
const int colortex4Format = RGBA16F;
const int colortex5Format = RGBA8;
*/

const int shadowMapResolution = 2048; // [1024 2048 4096]
const float shadowDistance = 192.0; // [128.0 192.0 256.0]
const float shadowDistanceRenderMul = 1.0;
const float shadowIntervalSize = 0.5;
const float sunPathRotation = -35.0;

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex5;
uniform sampler2D depthtex0;
uniform sampler2D depthtex2;
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
uniform sampler3D voxelLightBTex;
uniform sampler2D aoOutTex;

uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;
uniform vec3 fogColor;
uniform vec3 skyColor;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float wetness;
uniform float thunderStrength;
uniform vec4 lightningBoltPosition;
uniform int biome_precipitation;
uniform float temperature;
uniform float viewWidth;
uniform float viewHeight;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
uniform int worldDay;

in vec2 texcoord;

/* RENDERTARGETS: 0,4 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 sceneCopy;

const vec2 POISSON_8[8] = vec2[8](
    vec2(-0.707,  0.258), vec2(-0.203,  0.840),
    vec2( 0.621,  0.519), vec2( 0.912, -0.195),
    vec2( 0.412, -0.767), vec2(-0.322, -0.893),
    vec2(-0.840, -0.457), vec2( 0.185,  0.145)
);

const float LOW_CLOUD_BASE  = 175.0;
const float LOW_CLOUD_TOP   = 255.0;
const float GIANT_CLOUD_TOP = 475.0;
const float MID_CLOUD_BASE  = 350.0;
const float MID_CLOUD_TOP   = 388.0;
const float HIGH_CLOUD_ALT  = 560.0;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

float getIGN(vec2 p) {
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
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

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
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

float valueNoise3D(vec3 p) {
    float iy = floor(p.y);
    float fy = fract(p.y);
    fy = fy * fy * (3.0 - 2.0 * fy);
    vec2 off0 = vec2(iy * 37.3, iy * 17.7);
    vec2 off1 = vec2((iy + 1.0) * 37.3, (iy + 1.0) * 17.7);
    return mix(valueNoise(p.xz + off0), valueNoise(p.xz + off1), fy);
}

float fbm3(vec2 p) {
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    float v = 0.54 * valueNoise(p);
    p = rot * p * 2.06 + vec2(19.3, 37.1);
    v += 0.30 * valueNoise(p);
    p = rot * p * 2.06 + vec2(19.3, 37.1);
    v += 0.16 * valueNoise(p);
    return v;
}

float fbm4(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * valueNoise(p);
        p = rot * p * 2.05 + vec2(19.3, 37.1);
        a *= 0.5;
    }
    return v;
}

float getSharpBoltFlicker(float t) {
    float f = fract(sin(floor(t * 36.0) * 127.1) * 43758.5453);
    return step(0.40, f) * 0.85 + 0.15;
}

float getSheetLightning(vec3 worldPos, float t, float thunder) {
    if (thunder < 0.2) return 0.0;
    float slot = floor(t * 0.34);
    float localSec = fract(t * 0.34) / 0.34;
    float trig = hash21(vec2(slot, 17.3));
    if (trig < 0.58) return 0.0;

    float flash = 0.0;
    float dt1 = localSec - 0.30;
    if (dt1 >= 0.0 && dt1 < 0.28) {
        flash += smoothstep(0.0, 0.010, dt1) * exp(-dt1 * 22.0);
    }
    float dt2 = localSec - 0.42;
    if (dt2 >= 0.0 && dt2 < 0.25) {
        flash += smoothstep(0.0, 0.008, dt2) * exp(-dt2 * 28.0) * 0.85;
    }
    if (flash < 0.005) return 0.0;

    vec2 dirSeed = hash22(vec2(slot, 41.9)) * 2.0 - 1.0;
    vec2 centerXZ = cameraPosition.xz + safeNormalize(vec3(dirSeed.x, 0.0, dirSeed.y)).xz * 720.0;
    float d = length(worldPos.xz - centerXZ);
    return flash * exp(-d * 0.0022) * thunder * 3.0;
}

vec3 getVoxelBlockLightTint(vec3 worldPos, vec3 sampleNormal, bool needGrad, out vec3 voxelGrad) {
    vec3 defaultTint = vec3(1.0, 0.54, 0.18);
    voxelGrad = vec3(0.0);
    #ifndef ENABLE_VOXEL_LIGHT
        return defaultTint;
    #else
        vec3 vPosF = worldToVoxelPosF(worldPos + sampleNormal * 0.50, cameraPosition);
        if (all(greaterThan(vPosF, vec3(1.0))) && all(lessThan(vPosF, vec3(VOXEL_SIZE_F - 1.0)))) {
            vec3 uvc = vPosF / VOXEL_SIZE_F;
            vec3 vRGB = texture(voxelLightBTex, uvc).rgb;
            float vPeak = max(vRGB.r, max(vRGB.g, vRGB.b));
            float edgeFade = 1.0 - smoothstep(VOXEL_HALF_F - 8.0, VOXEL_HALF_F - 1.2, length(vPosF - vec3(VOXEL_HALF_F)));
            #ifdef ENABLE_BLOCKLIGHT_PBR
                if (needGrad && edgeFade > 0.01) {
                    float stepV = 1.0 / VOXEL_SIZE_F;
                    float lC  = dot(vRGB, vec3(0.3333));
                    float lxP = dot(texture(voxelLightBTex, uvc + vec3(stepV, 0.0, 0.0)).rgb, vec3(0.3333));
                    float lyP = dot(texture(voxelLightBTex, uvc + vec3(0.0, stepV, 0.0)).rgb, vec3(0.3333));
                    float lzP = dot(texture(voxelLightBTex, uvc + vec3(0.0, 0.0, stepV)).rgb, vec3(0.3333));
                    voxelGrad = vec3(lxP - lC, lyP - lC, lzP - lC) * (2.0 * edgeFade);
                }
            #endif
            if (vPeak > 0.002) {
                vec3 normCol = vRGB / vPeak;
                float blend = smoothstep(0.002, 0.04, vPeak) * edgeFade;
                return mix(defaultTint, normCol, blend);
            }
        }
        return defaultTint;
    #endif
}

vec3 evalGGXSpecular(vec3 N, vec3 V, vec3 L, float roughness, vec3 F0) {
    vec3 H = safeNormalize(L + V);
    float NdotL = max(dot(N, L), 0.0);
    float NdotV = max(dot(N, V), 0.001);
    float NdotH = max(dot(N, H), 0.0);
    float VdotH = clamp(dot(V, H), 0.0, 1.0);
    if (NdotL <= 0.0) return vec3(0.0);

    float a = roughness * roughness;
    float a2 = a * a;
    float denom = NdotH * NdotH * (a2 - 1.0) + 1.0;
    float D = a2 / max(3.14159 * denom * denom, 0.0005);

    float k = (roughness + 1.0);
    k = (k * k) * 0.125;
    float gV = NdotV / (NdotV * (1.0 - k) + k);
    float gL = NdotL / (NdotL * (1.0 - k) + k);
    float G = gV * gL;

    float omv = 1.0 - VdotH;
    float omv2 = omv * omv;
    vec3 F = F0 + (1.0 - F0) * (omv2 * omv2 * omv);
    return min((D * G * F) / max(4.0 * NdotV * NdotL, 0.001) * NdotL, vec3(4.0));
}

float getAuroraBiomeMask() {
    #if AURORA_MODE == 2
        return 1.0;
    #elif AURORA_MODE == 1
        if (biome_precipitation == 2) return 1.0;
        if (biome_precipitation == 1 && temperature > -5.0 && temperature < 0.32) {
            return (1.0 - smoothstep(0.12, 0.32, temperature)) * 0.85;
        }
        return 0.0;
    #else
        return 0.0;
    #endif
}

vec3 renderAurora(vec3 worldDir, float nightFactor, float rain, float ign) {
    #if AURORA_MODE == 0
        return vec3(0.0);
    #else
        if (worldDir.y <= 0.035 || nightFactor < 0.05 || rain > 0.85) return vec3(0.0);
        if (fogColor.r > fogColor.b * 1.8 + 0.08 && fogColor.g < 0.16) return vec3(0.0);

        float biomeMask = getAuroraBiomeMask();
        if (biomeMask < 0.01) return vec3(0.0);

        const int A_STEPS = 18;
        float baseY = 440.0;
        float topY = 820.0;
        float camY = min(cameraPosition.y, baseY - 20.0);
        float tStart = (baseY - camY) / worldDir.y;
        float tEnd = min((topY - camY) / worldDir.y, tStart + 2400.0);
        float dt = (tEnd - tStart) / float(A_STEPS);

        vec3 auroraSum = vec3(0.0);
        float t = frameTimeCounter;

        for (int i = 0; i < A_STEPS; i++) {
            float rayT = tStart + (float(i) + ign) * dt;
            vec3 p = vec3(cameraPosition.x, camY, cameraPosition.z) + worldDir * rayT;
            float h = clamp((p.y - baseY) / (topY - baseY), 0.0, 1.0);

            vec2 uv = p.xz * 0.00060;
            float slowWarp = fbm3(uv * 0.85 + vec2(t * 0.010, -t * 0.007));
            float rippleWarp = valueNoise(uv * 3.4 - vec2(t * 0.022, t * 0.014));

            float curve1 = sin(uv.x * 3.1 + slowWarp * 5.2 + rippleWarp * 0.55 + sin(uv.y * 1.8 - t * 0.035));
            float curve2 = sin(uv.x * 2.0 - uv.y * 2.4 + slowWarp * 4.4 - rippleWarp * 0.50 + t * 0.03);
            float sheet1 = exp(-abs(curve1) * 15.0);
            float sheet2 = exp(-abs(curve2) * 17.0);

            float pNoise1 = valueNoise(uv * 16.0 + vec2(t * 0.09, -t * 0.06));
            float pleats1 = 0.22 + 0.78 * pow(0.5 + 0.5 * sin(uv.x * 48.0 + slowWarp * 30.0 + t * 0.65), 2.2) * (0.35 + 0.65 * pNoise1);
            float pleats2 = 0.22 + 0.78 * pow(0.5 + 0.5 * sin((uv.x + uv.y) * 40.0 - slowWarp * 24.0 - t * 0.55), 2.2);

            float curtain = sheet1 * pleats1 + sheet2 * pleats2 * 0.72;

            float lowerEdge = smoothstep(0.0, 0.055, h);
            float dh = (h - 0.065) * 18.0;
            float lowerPeak = 1.0 + exp(-(dh * dh)) * 1.35;
            float verticalStreaks = lowerEdge * exp(-h * 2.85) * lowerPeak;

            vec3 colGreen = vec3(0.06, 1.00, 0.48);
            vec3 colCyan  = vec3(0.08, 0.84, 0.94);
            vec3 colPurp  = vec3(0.68, 0.14, 0.92);
            vec3 auCol = mix(colGreen, colCyan, smoothstep(0.18, 0.52, h));
            auCol = mix(auCol, colPurp, smoothstep(0.42, 0.88, h));

            float distFade = exp(-rayT * 0.00022);
            auroraSum += auCol * curtain * verticalStreaks * distFade;
        }

        auroraSum /= float(A_STEPS);
        float horizonFade = smoothstep(0.035, 0.20, worldDir.y);
        float clearWeather = 1.0 - smoothstep(0.15, 0.85, rain);
        return auroraSum * 4.8 * horizonFade * nightFactor * biomeMask * clearWeather;
    #endif
}

bool intersectCloudSlab(float camY, float dirY, float baseY, float topY, float maxDist, out float tStart, out float tEnd, out bool inside) {
    inside = false;
    if (camY < baseY) {
        if (dirY <= 0.006) return false;
        tStart = (baseY - camY) / dirY;
        tEnd = (topY - camY) / dirY;
    } else if (camY > topY) {
        if (dirY >= -0.006) return false;
        tStart = (topY - camY) / dirY;
        tEnd = (baseY - camY) / dirY;
    } else {
        inside = true;
        tStart = 0.0;
        float tTop = (dirY > 0.0005) ? (topY - camY) / dirY : 1900.0;
        float tBot = (dirY < -0.0005) ? (baseY - camY) / dirY : 1900.0;
        tEnd = min(tTop, tBot);
    }

    tEnd = min(tEnd, tStart + 1900.0);
    tEnd = min(tEnd, maxDist);
    return (tStart < 4200.0 && tEnd > tStart + 0.5);
}

float getGiantTowerMask(vec2 xz, float time, float thunder) {
    #if GIANT_CLOUDS == 0
        return 0.0;
    #else
        vec2 wind = vec2(time * 2.5, time * 0.9);
        float field = valueNoise((xz + wind) * 0.00062);
        #if GIANT_CLOUDS == 2
            float mask = smoothstep(0.45, 0.72, field);
        #else
            float mask = smoothstep(0.56, 0.80, field);
        #endif
        return clamp(max(mask, thunder * 0.70), 0.0, 1.0);
    #endif
}

float sampleLowCloud(vec3 pos, float time, float rain, float thunder, out float outTower, out float outLocalH) {
    outTower = getGiantTowerMask(pos.xz, time, thunder);
    float baseTop = mix(LOW_CLOUD_TOP, LOW_CLOUD_TOP + 38.0, thunder);
    float localTop = mix(baseTop, GIANT_CLOUD_TOP, outTower);

    outLocalH = (pos.y - LOW_CLOUD_BASE) / (localTop - LOW_CLOUD_BASE);
    if (outLocalH <= 0.0 || outLocalH >= 1.0) return 0.0;

    float h = outLocalH;
    vec2 wind = vec2(time * 2.5, time * 0.9);
    vec2 uv = (pos.xz + wind) * 0.0024;

    float base = fbm3(uv);
    float giantBoost = outTower * 0.22 * (1.0 - smoothstep(0.55, 1.0, h) * 0.55);
    float towerTaper = outTower * (0.16 * pow(h, 0.72) - 0.05 * smoothstep(0.65, 0.94, h));

    float coverage = mix(0.48, 0.25, rain);
    coverage = mix(coverage, 0.07, thunder);

    float coarse = base + giantBoost - towerTaper;
    if (coarse < coverage - 0.02) return 0.0;

    float erosion2D = valueNoise(uv * 5.8 + vec2(h * 2.0, -h * 1.1 - time * 0.03));

    float billow3D = 0.0;
    if (outTower > 0.06) {
        vec3 p3 = (pos + vec3(wind.x, 0.0, wind.y)) * 0.012;
        billow3D = (1.0 - valueNoise3D(p3)) * outTower * (0.13 + 0.26 * smoothstep(0.10, 0.85, h));
    }

    float shape = coarse
                - erosion2D * mix(0.15 + 0.16 * h, 0.08 + 0.07 * h, max(rain * 0.7, thunder))
                - billow3D;

    float heightShape = smoothstep(0.0, mix(0.14, 0.07, outTower), h)
                      * (1.0 - smoothstep(mix(0.26, 0.58, outTower), 1.0, h));

    float softness = mix(0.16, 0.24, max(rain, thunder));
    float dens = smoothstep(coverage, coverage + softness, shape) * heightShape;
    dens *= mix(1.05, 1.95, max(outTower * 0.85, max(rain * 0.40, thunder)));
    return dens;
}

float sampleLowCloudShadowFast(vec3 pos, float time, float rain, float thunder, float towerAmt) {
    float baseTop = mix(LOW_CLOUD_TOP, LOW_CLOUD_TOP + 38.0, thunder);
    float localTop = mix(baseTop, GIANT_CLOUD_TOP, towerAmt);
    float h = (pos.y - LOW_CLOUD_BASE) / (localTop - LOW_CLOUD_BASE);
    if (h <= 0.0 || h >= 1.0) return 0.0;

    vec2 wind = vec2(time * 2.5, time * 0.9);
    vec2 uv = (pos.xz + wind) * 0.0024;
    float base = valueNoise(uv) * 0.62 + valueNoise(uv * 2.15 + vec2(19.3, 37.1)) * 0.38;

    float giantBoost = towerAmt * 0.22 * (1.0 - smoothstep(0.55, 1.0, h) * 0.55);
    float towerTaper = towerAmt * (0.16 * pow(h, 0.72) - 0.05 * smoothstep(0.65, 0.94, h));
    float shape = base + giantBoost - towerTaper - 0.11;

    float heightShape = smoothstep(0.0, mix(0.14, 0.07, towerAmt), h)
                      * (1.0 - smoothstep(mix(0.26, 0.58, towerAmt), 1.0, h));
    float coverage = mix(mix(0.48, 0.25, rain), 0.07, thunder);
    return smoothstep(coverage, coverage + 0.20, shape) * heightShape
         * mix(1.05, 1.95, max(towerAmt * 0.85, max(rain * 0.40, thunder)));
}

float sampleMidCloud(vec3 pos, float time, float rain, float thunder) {
    float h = (pos.y - MID_CLOUD_BASE) / (MID_CLOUD_TOP - MID_CLOUD_BASE);
    if (h <= 0.0 || h >= 1.0) return 0.0;

    float heightShape = smoothstep(0.0, 0.35, h) * (1.0 - smoothstep(0.65, 1.0, h));
    vec2 wind = vec2(time * 4.2, -time * 1.6);
    vec2 uv = (pos.xz + wind) * 0.0046;

    float patchMask = valueNoise(uv * 0.40 + vec2(7.2, -3.4));
    float puffs = fbm3(uv * 1.45);
    float combined = puffs * 0.62 + patchMask * 0.38;

    float cov = mix(0.56, 0.32, rain);
    cov = mix(cov, 0.16, thunder);
    return smoothstep(cov, cov + 0.18, combined) * heightShape * mix(0.55, 1.05, max(rain * 0.7, thunder));
}

void marchLowClouds(vec3 worldDir, float maxDist, vec3 lightDir, float sunHeight, vec3 directCol, float dayFactor, float nightFactor, float sunsetFactor, float rain, float thunder, float ign, bool isFrontPass, inout vec3 accumLight, inout float totalTrans) {
    if (totalTrans < 0.02) return;

    #if GIANT_CLOUDS > 0
        float slabTop = GIANT_CLOUD_TOP;
        int steps = isFrontPass ? 10 : 16;
    #else
        float slabTop = mix(LOW_CLOUD_TOP, LOW_CLOUD_TOP + 38.0, thunder);
        int steps = isFrontPass ? 8 : 13;
    #endif

    float tStart, tEnd;
    bool inside;
    if (!intersectCloudSlab(cameraPosition.y, worldDir.y, LOW_CLOUD_BASE, slabTop, maxDist, tStart, tEnd, inside)) {
        return;
    }

    float span = tEnd - tStart;
    float curveBlend = (inside || span > 360.0) ? 0.48 : 0.18;

    float cosTheta = dot(worldDir, lightDir);
    float hgSharp = (1.0 - 0.76 * 0.76) / (4.0 * 3.14159 * pow(max(1.0 + 0.76 * 0.76 - 2.0 * 0.76 * cosTheta, 0.04), 1.5));
    float hgSoft  = (1.0 - 0.42 * 0.42) / (4.0 * 3.14159 * pow(max(1.0 + 0.42 * 0.42 - 2.0 * 0.42 * cosTheta, 0.08), 1.5));
    float phase = mix(hgSoft * 0.85 + 0.18, hgSharp * 1.35 + hgSoft * 0.55, 0.48);

    float sunDirectMask  = smoothstep(0.015, 0.14, sunHeight);
    float moonDirectMask = 1.0 - smoothstep(-0.14, -0.015, sunHeight);

    vec3 dayCloudLightCol  = directCol * mix(vec3(1.0), vec3(1.22, 0.64, 0.32), sunsetFactor) * sunDirectMask;
    vec3 nightMoonCloudCol = vec3(0.45, 0.60, 0.88) * 0.28 * moonDirectMask * (1.0 - rain * 0.78) * (1.0 - thunder * 0.65);
    vec3 cloudDirectCol = (dayCloudLightCol + nightMoonCloudCol) * mix(1.0, 0.45, rain * 0.7) * mix(1.0, 0.18, thunder);

    vec3 nightCloudAmb = vec3(0.0055, 0.0090, 0.0185);
    vec3 dayCloudAmb   = vec3(0.46, 0.60, 0.82);
    vec3 cloudAmbCol   = mix(nightCloudAmb, dayCloudAmb, dayFactor);
    cloudAmbCol = mix(cloudAmbCol, vec3(0.54, 0.34, 0.46), sunsetFactor * 0.78 * dayFactor);
    vec3 rainAmb = mix(vec3(0.008, 0.011, 0.018), vec3(0.18, 0.22, 0.28), dayFactor);
    vec3 thunderAmb = mix(vec3(0.004, 0.005, 0.009), vec3(0.055, 0.068, 0.095), dayFactor);
    cloudAmbCol = mix(cloudAmbCol, rainAmb, rain * 0.82);
    cloudAmbCol = mix(cloudAmbCol, thunderAmb, thunder * 0.88);

    vec3 boltWorld = lightningBoltPosition.xyz + cameraPosition;
    bool hasBolt = (lightningBoltPosition.w > 0.5);
    float boltFlick = hasBolt ? getSharpBoltFlicker(frameTimeCounter) : 0.0;

    float horizonSmooth = inside ? 1.0 : smoothstep(0.030, 0.135, abs(worldDir.y));
    float invSteps = 1.0 / float(steps);

    for (int i = 0; i < 16; i++) {
        if (i >= steps) break;
        float u = (float(i) + ign) * invSteps;
        float t = tStart + span * mix(u, u * u, curveBlend);
        float dt = (span * invSteps) * mix(1.0, 2.0 * u, curveBlend);

        vec3 p = cameraPosition + worldDir * t;
        float towerAmt, localH;
        float dens = sampleLowCloud(p, frameTimeCounter, rain, thunder, towerAmt, localH);

        if (dens > 0.004) {
            float d1 = sampleLowCloudShadowFast(p + lightDir * 28.0, frameTimeCounter, rain, thunder, towerAmt);
            float d2 = (dens > 0.025) ? sampleLowCloudShadowFast(p + lightDir * mix(72.0, 130.0, towerAmt), frameTimeCounter, rain, thunder, towerAmt) : d1;
            float lightDepth = (dens > 0.025 ? (d1 * 0.95 + d2 * 1.55) : (d1 * 2.20)) * (1.30 + rain * 0.65 + thunder * 1.0);

            float beerExp = mix(2.2, 3.8, moonDirectMask);
            float beer1 = exp(-lightDepth * beerExp);
            float beer2 = exp(-lightDepth * (beerExp * 0.35)) * 0.38;
            float beer  = max(beer1, beer2 * dayFactor);
            float powder = 1.0 - exp(-dens * 3.2);
            float lightEnergy = beer * mix(1.0, powder * 1.45, 0.40);

            float baseDark = mix(0.28, 0.13, towerAmt);
            float topBright = mix(1.12, 1.38, towerAmt);
            float ambGrad = mix(baseDark, topBright, smoothstep(0.0, 0.82, localH));

            vec3 localAmb = cloudAmbCol * ambGrad;
            if (towerAmt > 0.1) {
                vec3 heavyBaseTint = mix(vec3(0.68, 0.76, 0.90), vec3(1.0), smoothstep(0.05, 0.45, localH));
                localAmb *= mix(vec3(1.0), heavyBaseTint, towerAmt);
            }

            float directScale = mix(0.58 + phase * 1.50, 0.12 + phase * 2.65, moonDirectMask);
            vec3 localLight = cloudDirectCol * lightEnergy * directScale + localAmb;

            if (hasBolt) {
                float dBolt = length(p.xz - boltWorld.xz);
                float boltGlow = exp(-dBolt * 0.0048) * 1.35 * boltFlick * mix(0.45, 1.0, 1.0 - localH * 0.6);
                localLight += vec3(0.48, 0.68, 1.0) * boltGlow;
            }
            if (thunder > 0.2) {
                float sheet = getSheetLightning(p, frameTimeCounter, thunder);
                localLight += vec3(0.55, 0.74, 1.0) * sheet;
            }

            float stepFade = exp(-t * 0.00056) * horizonSmooth;
            float stepExtinct = dens * min(dt * 0.028, 1.45) * stepFade;
            float stepTrans = exp(-stepExtinct);
            accumLight += totalTrans * localLight * (1.0 - stepTrans);
            totalTrans *= stepTrans;

            if (totalTrans < 0.02) break;
        }
    }
}

void marchMidClouds(vec3 worldDir, float maxDist, vec3 lightDir, vec3 sunDir, vec3 directCol, float dayFactor, float nightFactor, float sunsetFactor, float rain, float thunder, float ign, inout vec3 accumLight, inout float totalTrans) {
    if (totalTrans < 0.04) return;

    float tStart, tEnd;
    bool inside;
    if (!intersectCloudSlab(cameraPosition.y, worldDir.y, MID_CLOUD_BASE, MID_CLOUD_TOP, maxDist, tStart, tEnd, inside)) {
        return;
    }

    const int STEPS = 4;
    float span = min(tEnd - tStart, 1600.0);
    float dt = span / float(STEPS);

    float sunDirectMask  = smoothstep(0.015, 0.14, sunDir.y);
    float moonDirectMask = 1.0 - smoothstep(-0.14, -0.015, sunDir.y);

    float highSunset = clamp(1.0 - abs(sunDir.y - 0.01) / 0.28, 0.0, 1.0) * (1.0 - rain * 0.8);
    vec3 nightMidLight = vec3(0.42, 0.58, 0.88) * 0.18 * moonDirectMask * (1.0 - rain * 0.8);
    vec3 dayMidLight   = directCol * mix(vec3(1.0), vec3(1.35, 0.52, 0.42), max(sunsetFactor, highSunset)) * sunDirectMask;
    vec3 midLight = (nightMidLight + dayMidLight) * mix(1.0, 0.35, max(rain * 0.7, thunder));

    vec3 midAmb = mix(vec3(0.0045, 0.0075, 0.016), vec3(0.45, 0.58, 0.80), dayFactor);
    midAmb = mix(midAmb, vec3(0.62, 0.34, 0.48), highSunset * 0.82 * dayFactor);
    midAmb = mix(midAmb, mix(vec3(0.007, 0.010, 0.016), vec3(0.16, 0.19, 0.25), dayFactor), rain * 0.85);
    midAmb = mix(midAmb, mix(vec3(0.004, 0.005, 0.009), vec3(0.05, 0.06, 0.085), dayFactor), thunder * 0.9);

    float cosTheta = dot(worldDir, lightDir);
    float forwardScatter = pow(max(cosTheta, 0.0), mix(4.0, 10.0, moonDirectMask)) * mix(0.75, 1.85, moonDirectMask);
    float horizonSmooth = inside ? 1.0 : smoothstep(0.028, 0.125, abs(worldDir.y));

    for (int i = 0; i < STEPS; i++) {
        float t = tStart + (float(i) + ign) * dt;
        vec3 p = cameraPosition + worldDir * t;
        float dens = sampleMidCloud(p, frameTimeCounter, rain, thunder);

        if (dens > 0.004) {
            float beer = exp(-dens * mix(1.8, 2.8, moonDirectMask));
            vec3 localLight = midLight * beer * (mix(0.65, 0.25, moonDirectMask) + forwardScatter) + midAmb * 0.85;

            float stepFade = exp(-t * 0.00038) * horizonSmooth;
            float stepExtinct = dens * min(dt * 0.022, 0.85) * stepFade;
            float stepTrans = exp(-stepExtinct);
            accumLight += totalTrans * localLight * (1.0 - stepTrans);
            totalTrans *= stepTrans;

            if (totalTrans < 0.04) break;
        }
    }
}

void renderHighCirrus(vec3 worldDir, float maxDist, vec3 lightDir, vec3 sunDir, vec3 directCol, float dayFactor, float nightFactor, float sunsetFactor, float rain, float thunder, inout vec3 accumLight, inout float totalTrans) {
    if (totalTrans < 0.04) return;
    float dy = HIGH_CLOUD_ALT - cameraPosition.y;
    if (dy * worldDir.y <= 0.0 || abs(worldDir.y) < 0.025) return;

    float t = dy / worldDir.y;
    if (t < 0.0 || t > maxDist || t > 7500.0) return;

    vec3 p = cameraPosition + worldDir * t;
    vec2 wind = vec2(frameTimeCounter * 6.5, frameTimeCounter * 2.2);
    vec2 uv = (p.xz + wind) * 0.00095;

    float warp1 = fbm3(uv * 1.4);
    vec2 streakUV = uv * vec2(0.55, 2.35) + vec2(warp1 * 0.90, -warp1 * 0.45);
    float wisps = fbm3(streakUV * 2.2) * valueNoise(uv * 1.1 + vec2(3.1, 8.7));

    float cirrus = smoothstep(0.24, 0.56, wisps) * (1.0 - thunder * 0.85) * (1.0 - rain * 0.45);
    float distFade = exp(-t * 0.00028) * smoothstep(0.025, 0.15, abs(worldDir.y));
    float alpha = clamp(cirrus * mix(0.48, 0.30, nightFactor) * distFade, 0.0, 0.65);

    if (alpha > 0.002) {
        float sunDirectMask  = smoothstep(0.015, 0.14, sunDir.y);
        float moonDirectMask = 1.0 - smoothstep(-0.14, -0.015, sunDir.y);

        float highSunset = clamp(1.0 - abs(sunDir.y + 0.02) / 0.28, 0.0, 1.0) * dayFactor;
        vec3 cirCol = mix(vec3(0.007, 0.011, 0.024), vec3(0.85, 0.92, 1.0), dayFactor);
        cirCol = mix(cirCol, vec3(1.35, 0.58, 0.38), highSunset * 0.85);
        float lightHalo = pow(max(dot(worldDir, lightDir), 0.0), mix(6.0, 14.0, moonDirectMask));
        cirCol += (directCol * 0.35 * sunDirectMask + vec3(0.32, 0.44, 0.68) * 0.22 * moonDirectMask) * lightHalo;

        accumLight += totalTrans * cirCol * alpha;
        totalTrans *= (1.0 - alpha);
    }
}

vec4 renderAllClouds(vec3 worldDir, float maxDist, vec3 lightDir, vec3 sunDir, vec3 directCol, float dayFactor, float nightFactor, float sunsetFactor, float rain, float thunder, float ign, bool isFrontPass) {
    #if CLOUD_LAYERS == 0
        return vec4(0.0);
    #else
        vec3 accumLight = vec3(0.0);
        float totalTrans = 1.0;

        if (worldDir.y >= 0.0) {
            marchLowClouds(worldDir, maxDist, lightDir, sunDir.y, directCol, dayFactor, nightFactor, sunsetFactor, rain, thunder, ign, isFrontPass, accumLight, totalTrans);
            #if CLOUD_LAYERS == 2
                if (!isFrontPass) {
                    marchMidClouds(worldDir, maxDist, lightDir, sunDir, directCol, dayFactor, nightFactor, sunsetFactor, rain, thunder, ign, accumLight, totalTrans);
                    renderHighCirrus(worldDir, maxDist, lightDir, sunDir, directCol, dayFactor, nightFactor, sunsetFactor, rain, thunder, accumLight, totalTrans);
                }
            #endif
        } else {
            #if CLOUD_LAYERS == 2
                if (!isFrontPass) {
                    renderHighCirrus(worldDir, maxDist, lightDir, sunDir, directCol, dayFactor, nightFactor, sunsetFactor, rain, thunder, accumLight, totalTrans);
                    marchMidClouds(worldDir, maxDist, lightDir, sunDir, directCol, dayFactor, nightFactor, sunsetFactor, rain, thunder, ign, accumLight, totalTrans);
                }
            #endif
            marchLowClouds(worldDir, maxDist, lightDir, sunDir.y, directCol, dayFactor, nightFactor, sunsetFactor, rain, thunder, ign, isFrontPass, accumLight, totalTrans);
        }

        return vec4(accumLight, clamp(1.0 - totalTrans, 0.0, 1.0));
    #endif
}

float getCloudShadow(vec3 worldPos, vec3 lightDir, float rain, float thunder, out float cloudCover) {
    cloudCover = 0.0;
    #if CLOUD_LAYERS == 0 || CLOUD_SHADOW_STRENGTH == 0
        return 1.0;
    #else
        if (lightDir.y < 0.06 || worldPos.y > GIANT_CLOUD_TOP) return 1.0;

        float t = max(0.0, (215.0 - worldPos.y) / max(lightDir.y, 0.14));
        vec3 hitPos = worldPos + lightDir * t;

        float towerAmt = getGiantTowerMask(hitPos.xz, frameTimeCounter, thunder);
        vec2 wind = vec2(frameTimeCounter * 2.5, frameTimeCounter * 0.9);
        vec2 uv = (hitPos.xz + wind) * 0.0024;
        float shape = fbm3(uv) + towerAmt * 0.18 - 0.10;

        float coverage = mix(0.45, 0.23, rain);
        coverage = mix(coverage, 0.07, thunder);

        float cloudMask = smoothstep(coverage - 0.02, coverage + 0.14, shape);
        float sunFade = smoothstep(0.06, 0.18, lightDir.y);
        cloudCover = cloudMask * sunFade * (1.0 - rain * 0.35);

        float minLit = 0.32;
        #if CLOUD_SHADOW_STRENGTH == 2
            minLit = 0.03;
        #endif
        return mix(1.0, minLit, cloudCover);
    #endif
}

vec3 distortShadowClipPos(vec3 clipPos, out float distortFactor) {
    float dist = length(clipPos.xy);
    distortFactor = dist * 0.85 + 0.15;
    clipPos.xy /= distortFactor;
    clipPos.z *= 0.5;
    return clipPos;
}

vec3 reconstructPlayerPos(vec2 uv, float d) {
    vec4 vp = gbufferProjectionInverse * vec4(vec3(uv, d) * 2.0 - 1.0, 1.0);
    return (gbufferModelViewInverse * vec4(vp.xyz / vp.w, 1.0)).xyz;
}

vec3 computeGeoNormal(vec2 uv, float depth, vec3 playerPos, vec3 viewDirWorld, vec3 fallbackNormal, float geomDist) {
    vec3 dPx = dFdx(playerPos);
    vec3 dPy = dFdy(playerPos);
    float edgeThresh = 0.14 + geomDist * 0.03;
    float lenX = length(dPx);
    float lenY = length(dPy);
    vec3 rawGeoN = vec3(0.0);
    if (lenX > 1e-7 && lenY > 1e-7 && max(lenX, lenY) < edgeThresh) {
        rawGeoN = cross(dPx / lenX, dPy / lenY);
    } else {
        vec2 texel = 1.0 / max(vec2(viewWidth, viewHeight), vec2(1.0));
        vec2 uvL = clamp(uv - vec2(texel.x, 0.0), vec2(0.0), vec2(1.0));
        vec2 uvR = clamp(uv + vec2(texel.x, 0.0), vec2(0.0), vec2(1.0));
        vec2 uvD = clamp(uv - vec2(0.0, texel.y), vec2(0.0), vec2(1.0));
        vec2 uvU = clamp(uv + vec2(0.0, texel.y), vec2(0.0), vec2(1.0));
        float dL = texture(depthtex0, uvL).r;
        float dR = texture(depthtex0, uvR).r;
        float dD = texture(depthtex0, uvD).r;
        float dU = texture(depthtex0, uvU).r;
        vec3 dx = (abs(dR - depth) < abs(dL - depth))
            ? (reconstructPlayerPos(uvR, dR) - playerPos)
            : (playerPos - reconstructPlayerPos(uvL, dL));
        vec3 dy = (abs(dU - depth) < abs(dD - depth))
            ? (reconstructPlayerPos(uvU, dU) - playerPos)
            : (playerPos - reconstructPlayerPos(uvD, dD));
        float ldx = length(dx);
        float ldy = length(dy);
        if (ldx > 1e-7 && ldy > 1e-7 && max(ldx, ldy) < edgeThresh * 1.6) {
            rawGeoN = cross(dx / ldx, dy / ldy);
        }
    }
    float geoLen = length(rawGeoN);
    if (geoLen > 1e-5) {
        vec3 gN = rawGeoN / geoLen;
        if (dot(gN, viewDirWorld) < 0.0) gN = -gN;
        return gN;
    }
    return fallbackNormal;
}

// ステンドグラス色付き透過シャドウ対応・最適化8タップ回転PCF！
vec3 getColoredSoftShadow(vec3 playerPos, vec3 geoNormal, float geoNdotL, bool isFoliage, float skyLight, float ign) {
    float skyFallback = smoothstep(0.05, 0.25, skyLight);
    float distXZ = length(playerPos.xz);
    float distFade = 1.0 - smoothstep(shadowDistance * 0.80, shadowDistance * 0.98, distXZ);
    if (distFade <= 0.001) return vec3(skyFallback);

    vec3 sView = (shadowModelView * vec4(playerPos, 1.0)).xyz;
    vec2 rawXY = (shadowProjection * vec4(sView, 1.0)).xy;
    float dfEstimate = length(rawXY) * 0.85 + 0.15;
    float biasScale = mix(0.65, 2.2, clamp(dfEstimate, 0.15, 1.2));

    float indoorBiasScale = mix(0.68, 1.0, skyFallback);
    float normalBias = (isFoliage ? 0.032 : (0.048 + 0.072 * (1.0 - max(geoNdotL, 0.0)))) * biasScale * indoorBiasScale;
    sView += mat3(shadowModelView) * geoNormal * normalBias;

    vec4 shadowClipPos = shadowProjection * vec4(sView, 1.0);
    shadowClipPos.z -= (isFoliage ? 0.0013 : 0.00085) * biasScale;
    float distortFactor;
    shadowClipPos.xyz = distortShadowClipPos(shadowClipPos.xyz, distortFactor);
    vec3 sc = shadowClipPos.xyz * 0.5 + 0.5;

    if (sc.x < 0.001 || sc.x > 0.999 || sc.y < 0.001 || sc.y > 0.999 || sc.z < 0.0 || sc.z > 1.0) {
        return vec3(skyFallback);
    }

    float angle = ign * 6.2831853;
    float s = sin(angle);
    float c = cos(angle);
    mat2 rot = mat2(c, -s, s, c);

    float radius = 1.85 / float(shadowMapResolution);
    vec3 litSum = vec3(0.0);

    for (int i = 0; i < 8; i++) {
        vec2 suv = clamp(sc.xy + rot * POISSON_8[i] * radius, 0.0, 1.0);
        float d0 = texture(shadowtex0, suv).r;
        if (d0 >= 0.9999) {
            litSum += vec3(skyFallback);
        } else if (sc.z <= d0) {
            // 直射日光！
            litSum += vec3(1.0);
        } else {
            // 不透明シャドウ(shadowtex1)でチェック：壁ではなく色付きガラスにだけ当たっていたらその色の光を通す！
            float d1 = texture(shadowtex1, suv).r;
            if (sc.z <= d1) {
                vec4 sc0 = texture(shadowcolor0, suv);
                if (sc0.a > 0.95) {
                    // 無色ガラスの白い枠や遮光ガラスはちゃんと影になる！
                    litSum += vec3(0.18);
                } else if (sc0.a > 0.05) {
                    // 色付きステンドグラスを通った鮮やかな透過光！
                    vec3 glassLin = pow(max(sc0.rgb, vec3(0.0)), vec3(1.85)) * 1.45;
                    litSum += mix(vec3(1.0), glassLin, clamp(sc0.a * 1.55, 0.45, 0.96));
                } else {
                    litSum += vec3(1.0);
                }
            }
        }
    }
    litSum *= 0.125;

    return mix(vec3(skyFallback), litSum, distFade);
}

float computeContactShadow(vec3 viewPos, vec3 viewNormal, vec3 viewLightDir, float geomDist, float ign) {
    #ifndef ENABLE_CONTACT_SHADOWS
        return 1.0;
    #else
        if (geomDist > 30.0) return 1.0;
        const int CS_STEPS = 6;
        float rayLen = clamp(0.18 + geomDist * 0.012, 0.18, 0.55);
        float stepLen = rayLen / float(CS_STEPS);
        float viewCos = max(dot(viewNormal, safeNormalize(-viewPos)), 0.15);
        float bias = (0.016 + geomDist * 0.0022) / max(viewCos, 0.35);
        vec3 rayOrigin = viewPos + viewNormal * bias;
        float thickness = 0.16 + geomDist * 0.010;

        float maxOcc = 0.0;
        for (int i = 0; i < CS_STEPS; i++) {
            float stepT = (float(i) + 0.35 + 0.65 * ign) / float(CS_STEPS);
            vec3 samplePos = rayOrigin + viewLightDir * (stepT * rayLen);
            vec4 proj = gbufferProjection * vec4(samplePos, 1.0);
            if (proj.w <= 0.001) break;
            vec2 sampleUV = (proj.xy / proj.w) * 0.5 + 0.5;
            if (sampleUV.x < 0.002 || sampleUV.x > 0.998 || sampleUV.y < 0.002 || sampleUV.y > 0.998) break;

            float sd = texture(depthtex0, sampleUV).r;
            if (sd >= 0.9999) continue;
            vec4 sView4 = gbufferProjectionInverse * vec4(vec3(sampleUV, sd) * 2.0 - 1.0, 1.0);
            if (abs(sView4.w) < 1e-5) continue;
            float actualZ = sView4.z / sView4.w;

            float diff = actualZ - samplePos.z;
            float minDiff = 0.016 + stepT * 0.025;
            if (diff > minDiff && diff < thickness) {
                float edge = smoothstep(minDiff, minDiff + 0.025, diff) * (1.0 - smoothstep(thickness * 0.65, thickness, diff));
                maxOcc = max(maxOcc, edge * (1.0 - stepT * 0.25));
            }
        }
        float distFade = 1.0 - smoothstep(18.0, 30.0, geomDist);
        return mix(1.0, 1.0 - clamp(maxOcc, 0.0, 1.0), distFade);
    #endif
}

vec3 rainbowSpectrum(float t) {
    float dr  = (t - 0.79) / 0.22;
    float drv = (t - 0.10) / 0.09;
    float dg  = (t - 0.53) / 0.24;
    float db  = (t - 0.23) / 0.20;

    float r = exp(-(dr * dr)) * 1.25 + exp(-(drv * drv)) * 0.52;
    float g = exp(-(dg * dg)) * 1.25;
    float b = exp(-(db * db)) * 1.25;

    vec3 srgb = clamp(vec3(r, g, b), 0.0, 1.0);
    // 物理光学スペクトルをリニア光へ変換（ACES＆ガンマ後に紫〜青〜水〜緑〜黄〜橙〜赤が自然に発色）
    vec3 lin = pow(srgb, vec3(1.85));
    // 太陽光スペクトルの自然な白散乱をわずかに混ぜてパステルな本物感にする
    float luma = dot(lin, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(luma), lin, 0.88);
}

vec3 renderRareRainbow(vec3 worldDir, vec3 sunDir, float wet, float rain, float thunder) {
    #if RAINBOW_MODE == 0
        return vec3(0.0);
    #else
        float rbVis = 0.0;
        #if RAINBOW_MODE == 2
            rbVis = (1.0 - thunder * 0.85)
                  * smoothstep(0.01, 0.08, sunDir.y)
                  * (1.0 - smoothstep(0.68, 0.86, sunDir.y))
                  * smoothstep(0.005, 0.10, worldDir.y);
        #else
            float rbSeed = hash21(vec2(float(worldDay) * 0.73 + 5.1, floor(frameTimeCounter / 600.0) * 1.37));
            if (rbSeed < 0.55) return vec3(0.0);

            rbVis = smoothstep(0.12, 0.45, wet)
                  * (1.0 - smoothstep(0.15, 0.62, rain))
                  * (1.0 - thunder)
                  * smoothstep(0.01, 0.10, sunDir.y)
                  * (1.0 - smoothstep(0.55, 0.72, sunDir.y))
                  * smoothstep(0.01, 0.12, worldDir.y);
        #endif
        if (rbVis < 0.005) return vec3(0.0);

        float deg = degrees(acos(clamp(dot(worldDir, -sunDir), -0.9999, 0.9999)));

        float t1 = (deg - 39.8) / 3.6;
        float env1 = (t1 > 0.0 && t1 < 1.0) ? pow(max(sin(t1 * 3.14159265), 0.0), 1.15) : 0.0;
        vec3 arc1 = (env1 > 0.0) ? rainbowSpectrum(t1) * env1 * 0.44 : vec3(0.0);

        float t2 = (54.0 - deg) / 4.2;
        float env2 = (t2 > 0.0 && t2 < 1.0) ? pow(max(sin(t2 * 3.14159265), 0.0), 1.25) : 0.0;
        vec3 arc2 = (env2 > 0.0) ? rainbowSpectrum(t2) * env2 * 0.16 : vec3(0.0);

        // 実際の虹と同じく、主虹の内側(40°未満)がほんのり明るく霞む物理散乱
        float innerGlow = smoothstep(41.0, 36.5, deg) * 0.038;
        vec3 innerScatter = vec3(0.96, 0.98, 1.04) * innerGlow;

        return (arc1 + arc2 + innerScatter) * rbVis;
    #endif
}

void main() {
    float depth = texture(depthtex0, texcoord).r;
    float depthNoHand = texture(depthtex2, texcoord).r;
    vec4 rawColor = texture(colortex0, texcoord);
    vec4 data = texture(colortex2, texcoord);
    float matFlag = data.b;

    float ign = getIGN(gl_FragCoord.xy);

    vec3 sunDir = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 lightDir = safeNormalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    float sunHeight = sunDir.y;

    float dayFactor = smoothstep(-0.08, 0.24, sunHeight);
    float nightFactor = 1.0 - smoothstep(-0.14, 0.05, sunHeight);
    float sunsetFactor = clamp(1.0 - abs(sunHeight - 0.05) / 0.22, 0.0, 1.0);
    float sunHorizonFade  = smoothstep(0.018, 0.14, sunHeight)  * smoothstep(0.018, 0.075, lightDir.y) * step(0.0, dot(lightDir, sunDir));
    float moonHorizonFade = smoothstep(0.018, 0.14, -sunHeight) * smoothstep(0.018, 0.075, lightDir.y) * step(0.0, -dot(lightDir, sunDir));
    float weatherAtten = clamp(1.0 - rainStrength * 0.80 - thunderStrength * 0.35, 0.015, 1.0);

    vec3 daySunCol = vec3(1.0, 0.94, 0.84) * 2.45;
    vec3 sunsetCol = vec3(1.0, 0.42, 0.12) * 2.35;
    vec3 nightMoonCol = vec3(0.32, 0.50, 0.92) * 0.38;
    vec3 directColor = (mix(daySunCol, sunsetCol, sunsetFactor) * sunHorizonFade + nightMoonCol * moonHorizonFade) * weatherAtten;

    if (depth >= 1.0 || matFlag < 0.25) {
        vec3 lin = pow(max(rawColor.rgb, vec3(0.0)), vec3(2.2));
        if (depth >= 1.0) {
            vec4 viewPos4 = gbufferProjectionInverse * vec4(texcoord * 2.0 - 1.0, 1.0, 1.0);
            vec3 worldDir = safeNormalize(mat3(gbufferModelViewInverse) * normalize(viewPos4.xyz / viewPos4.w));

            float luma = dot(lin, vec3(0.2126, 0.7152, 0.0722));
            lin *= 1.0 + smoothstep(0.68, 0.98, luma) * 3.8 * (1.0 - thunderStrength * 0.8);

            lin += renderAurora(worldDir, nightFactor, rainStrength, ign);

            vec4 clouds = renderAllClouds(worldDir, 8000.0, lightDir, sunDir, directColor, dayFactor, nightFactor, sunsetFactor, rainStrength, thunderStrength, ign, false);
            lin = lin * (1.0 - clouds.a) + clouds.rgb;
            lin += renderRareRainbow(worldDir, sunDir, wetness, rainStrength, thunderStrength);
        }
        if (any(isnan(lin)) || any(isinf(lin))) lin = vec3(0.0);
        lin = clamp(lin, vec3(0.0), vec3(64.0));
        color = vec4(lin, 1.0);
        sceneCopy = vec4(lin, 0.0);
        return;
    }

    vec3 albedo = pow(max(rawColor.rgb, vec3(0.0)), vec3(2.2));
    vec3 worldNormal = safeNormalize(texture(colortex1, texcoord).rgb * 2.0 - 1.0);
    float blockLight = clamp(data.r, 0.0, 1.0);
    float skyLight = clamp(data.g, 0.0, 1.0);

    vec4 pbrData = texture(colortex5, texcoord);
    float pbrSmooth   = clamp(pbrData.r, 0.0, 1.0);
    float pbrF0Raw    = clamp(pbrData.g, 0.0, 1.0);
    float microAO     = (pbrData.b > 0.01) ? clamp(pbrData.b, 0.25, 1.0) : 1.0;
    float pbrEmissive = clamp(pbrData.a, 0.0, 1.0);
    bool  isMetal     = (pbrF0Raw >= 229.5 / 255.0);

    bool isHand = (depth < depthNoHand - 0.0001);
    bool isFoliage = (!isHand && matFlag > 0.65 && matFlag < 0.88);
    bool isSparkle = (!isHand && abs(matFlag - 0.60) < 0.04);
    bool isEmissive = (!isHand && matFlag >= 0.88);
    bool isLava = (!isHand && abs(matFlag - 0.94) < 0.025);

    vec3 ndcPos = vec3(texcoord, depth) * 2.0 - 1.0;
    vec4 viewPos4 = gbufferProjectionInverse * vec4(ndcPos, 1.0);
    vec3 viewPos = viewPos4.xyz / viewPos4.w;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 worldPos = playerPos + cameraPosition;
    float geomDist = length(playerPos);
    float worldFootprint = clamp(geomDist * (1.8 / max(viewHeight, 1.0)), 0.001, 1.0);
    vec3 viewDirWorld = safeNormalize(-playerPos);

    vec3 geoNormalRaw = computeGeoNormal(texcoord, depth, playerPos, viewDirWorld, worldNormal, geomDist);
    vec3 geoNormal = isHand ? worldNormal : geoNormalRaw;
    float geoNdotL = dot(geoNormal, lightDir);
    float geoLitMask = isFoliage ? 1.0 : smoothstep(0.0, 0.05, geoNdotL);

    float NdotL = dot(worldNormal, lightDir);
    float diffuse = max(NdotL, 0.0) * geoLitMask;

    vec3 shadow = vec3(0.0);
    if (isHand) {
        if (skyLight > 0.04) {
            shadow = vec3(smoothstep(0.4, 0.95, skyLight));
        }
    } else if (diffuse > 0.0 || isFoliage) {
        shadow = getColoredSoftShadow(playerPos, geoNormal, geoNdotL, isFoliage, skyLight, ign);
    }

    float cloudCover = 0.0;
    float cloudShad = 1.0;
    if (skyLight > 0.04 || max(shadow.r, max(shadow.g, shadow.b)) > 0.005) {
        cloudShad = getCloudShadow(isHand ? cameraPosition : worldPos, lightDir, rainStrength, thunderStrength, cloudCover);
        shadow *= cloudShad;
    }

    vec3 geoViewNormal = safeNormalize(mat3(gbufferModelView) * geoNormal);
    #ifdef ENABLE_CONTACT_SHADOWS
        if (!isHand && !isFoliage && diffuse > 0.03 && geomDist < 30.0 && max(shadow.r, max(shadow.g, shadow.b)) > 0.01) {
            vec3 viewLightDir = safeNormalize(mat3(gbufferModelView) * lightDir);
            float cShad = computeContactShadow(viewPos, geoViewNormal, viewLightDir, geomDist, ign);
            float cWeight = mix(0.95, 0.78, smoothstep(0.05, 0.25, skyLight));
            shadow *= mix(1.0, cShad, cWeight);
        }
    #endif

    #if AO_QUALITY > 0
        float rawAO = texture(aoOutTex, texcoord).r;
        if (isnan(rawAO) || isinf(rawAO)) rawAO = 1.0;
        float gtao = mix(1.0, clamp(pow(clamp(rawAO, 0.0, 1.0), 1.25), 0.28, 1.0), 1.0 - smoothstep(38.0, 56.0, geomDist));
    #else
        float gtao = 1.0;
    #endif
    float ao = ((isHand || isFoliage) ? 1.0 : gtao) * microAO;

    float puddle = 0.0;
    float wetSurface = 0.0;
    #ifdef ENABLE_PUDDLES
        if (wetness > 0.01 && !isHand && !isFoliage && !isEmissive) {
            float openSky = smoothstep(0.80, 0.95, skyLight);
            float upward = smoothstep(0.70, 0.94, worldNormal.y);
            wetSurface = wetness * openSky;
            if (upward > 0.01) {
                float pNoise = valueNoise(worldPos.xz * 0.16) * 0.68 + valueNoise(worldPos.xz * 0.48) * 0.32;
                puddle = smoothstep(0.41, 0.54, pNoise) * wetSurface * upward;
            }
            albedo *= mix(1.0, 0.62, wetSurface * 0.40 + puddle * 0.45);
        }
    #endif

    float hemi = mix(0.68, 1.0, worldNormal.y * 0.5 + 0.5);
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

    #if AURORA_MODE > 0
        float auGroundMask = getAuroraBiomeMask();
        skyAmbient += vec3(0.03, 0.12, 0.09) * nightFactor * auGroundMask * (1.0 - rainStrength);
    #endif

    vec3 boltAmbient = vec3(0.0);
    if (lightningBoltPosition.w > 0.5) {
        float bDist = length(playerPos - lightningBoltPosition.xyz);
        float flick = getSharpBoltFlicker(frameTimeCounter);
        boltAmbient = vec3(0.42, 0.58, 0.88) * (0.65 / (1.0 + bDist * bDist * 0.0008)) * flick * skyLight;
    } else if (thunderStrength > 0.2) {
        boltAmbient = vec3(0.48, 0.66, 0.96) * getSheetLightning(worldPos, frameTimeCounter, thunderStrength) * 0.22 * skyLight;
    }

    bool isNether = (fogColor.r > fogColor.b * 1.8 + 0.08 && fogColor.g < 0.16);
    vec3 baseCaveCol = vec3(0.011, 0.014, 0.020);
    #if CAVE_DARKNESS == 0
        baseCaveCol = vec3(0.028, 0.032, 0.042);
    #elif CAVE_DARKNESS == 2
        baseCaveCol = vec3(0.0035, 0.0045, 0.0070);
    #endif
    vec3 fogAmbBoost = pow(max(fogColor, vec3(0.0)), vec3(2.2)) * (isNether ? 0.095 : 0.012);
    vec3 caveAmbient = baseCaveCol + fogAmbBoost;
    vec3 ambientLight = ((skyAmbient + boltAmbient) * pow(skyLight, 1.35) + caveAmbient) * hemi * ao;

    vec3 voxelGrad = vec3(0.0);
    float blockGradFade = 1.0 - smoothstep(26.0, 42.0, geomDist);
    bool needBlockGrad = (!isHand && !isFoliage && !isEmissive && blockLight > 0.02 && blockGradFade > 0.005);
    vec3 placedLightTint = isHand
        ? getVoxelBlockLightTint(cameraPosition, vec3(0.0, 1.0, 0.0), false, voxelGrad)
        : getVoxelBlockLightTint(worldPos, geoNormal, needBlockGrad, voxelGrad);

    vec3 blockLightDir = geoNormal;
    float blockDirConf = 0.0;
    float blockDiff = 1.0;
    #ifdef ENABLE_BLOCKLIGHT_PBR
        if (needBlockGrad) {
            float voxLen = length(voxelGrad);
            float voxStrength = smoothstep(0.004, 0.045, voxLen) * blockGradFade;
            if (voxStrength > 0.001) {
                vec3 voxDir = safeNormalize(voxelGrad);
                blockLightDir = safeNormalize(voxDir * 0.90 + geoNormal * 0.18);
                blockDirConf = voxStrength;
                float NdotBL = max(dot(worldNormal, blockLightDir), 0.0);
                blockDiff = mix(1.0, 0.42 + 0.78 * NdotBL, voxStrength);
            }
        }
    #endif

    vec3 placedBaseLight = placedLightTint * pow(blockLight, 2.0) * 2.55;
    vec3 placedTorchLight = placedBaseLight * blockDiff * mix(1.0, ao, 0.62);

    vec3 handRawLight = computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, geomDist, 1.0);
    vec3 handLightDir = viewDirWorld;
    float handFacing = isHand ? 0.78 : (0.35 + 0.65 * max(dot(worldNormal, viewDirWorld), 0.0));
    #ifdef ENABLE_BLOCKLIGHT_PBR
        if (!isHand && (handRawLight.r + handRawLight.g + handRawLight.b) > 0.001) {
            vec3 viewRight = safeNormalize(mat3(gbufferModelViewInverse)[0]);
            vec3 viewUp    = safeNormalize(mat3(gbufferModelViewInverse)[1]);
            vec3 handOffset = viewRight * 0.26 - viewUp * 0.20;
            handLightDir = safeNormalize(handOffset - playerPos);
            handFacing = 0.20 + 0.80 * max(dot(worldNormal, handLightDir), 0.0);
        }
    #endif
    vec3 handTorchLight = handRawLight * handFacing;
    vec3 torchLight = placedTorchLight + handTorchLight;

    vec3 directLight = directColor * diffuse * shadow;
    if (isFoliage) {
        float backLight = max(-NdotL, 0.0) * 0.55 + 0.28;
        float sunForward = pow(max(dot(-viewDirWorld, lightDir), 0.0), 3.0) * 0.5;
        directLight += directColor * shadow * (backLight + sunForward) * 0.58;
    }

    float effSmooth = clamp(max(pbrSmooth, wetSurface * 0.45), 0.0, 1.0);
    float invSmooth = 1.0 - effSmooth;
    float roughness = max(invSmooth * invSmooth, 0.05);
    float glossCurve = pow(max(effSmooth, 0.0), 2.8);

    vec3 F0 = isMetal ? albedo : vec3(clamp(pbrF0Raw, 0.02, 0.16));
    float NdotV = clamp(dot(worldNormal, viewDirWorld), 0.0, 1.0);
    float omvEnv = 1.0 - NdotV;
    float omvEnv2 = omvEnv * omvEnv;
    vec3 Fenv = F0 + (max(vec3(1.0 - roughness), F0) - F0) * (omvEnv2 * omvEnv2 * omvEnv);

    vec3 kD = isMetal ? vec3(0.16) : (1.0 - Fenv * glossCurve * 0.65);
    vec3 finalColor = albedo * kD * (ambientLight + directLight + torchLight);

    if (!isFoliage) {
        if (pbrSmooth > 0.05 || isMetal) {
            float directSpecWeight = isMetal ? 0.85 : (0.12 + 0.78 * glossCurve);
            vec3 ggxSpec = evalGGXSpecular(worldNormal, viewDirWorld, lightDir, roughness, F0);
            finalColor += directColor * ggxSpec * shadow * directSpecWeight * geoLitMask;

            #ifdef ENABLE_BLOCKLIGHT_PBR
                if (!isEmissive && blockLight > 0.03 && blockDirConf > 0.005) {
                    float blockGeoMask = smoothstep(-0.08, 0.15, dot(geoNormal, blockLightDir));
                    vec3 blockGGX = evalGGXSpecular(worldNormal, viewDirWorld, blockLightDir, roughness, F0);
                    finalColor += placedBaseLight * blockGGX * directSpecWeight * smoothstep(0.0, 0.35, blockDirConf) * blockGeoMask * 0.65;
                }
                if (!isHand && (handRawLight.r + handRawLight.g + handRawLight.b) > 0.001) {
                    vec3 handGGX = evalGGXSpecular(worldNormal, viewDirWorld, handLightDir, roughness, F0);
                    finalColor += handRawLight * handGGX * directSpecWeight * 0.85;
                }
            #endif

            float envWeight = isMetal ? (0.35 + 0.55 * effSmooth) : (glossCurve * 0.62);
            if (envWeight > 0.005) {
                vec3 reflDir = reflect(-viewDirWorld, worldNormal);
                float rHoriz = pow(clamp(1.0 - max(reflDir.y, 0.0), 0.0, 1.0), 2.5);
                vec3 linSky = pow(max(skyColor, vec3(0.0)), vec3(2.2));
                vec3 linFog = pow(max(fogColor, vec3(0.0)), vec3(2.2));
                vec3 envCol = mix(linSky * 0.65, linFog * 0.72, rHoriz) * (0.18 + 0.82 * dayFactor) * pow(skyLight, 1.25)
                            + torchLight * 0.22 + caveAmbient * 1.1;
                finalColor += envCol * Fenv * envWeight * ao;
            }
        } else if (!isHand && wetSurface > 0.01) {
            vec3 halfVec = safeNormalize(lightDir + viewDirWorld);
            float shininess = mix(48.0, 260.0, wetSurface * 0.5);
            float spec = pow(max(dot(worldNormal, halfVec), 0.0), shininess) * skyLight;
            finalColor += directColor * shadow * spec * wetSurface * 0.22 * mix(0.35, 1.0, dayFactor) * geoLitMask;

            #ifdef ENABLE_BLOCKLIGHT_PBR
                if (!isEmissive && blockLight > 0.03) {
                    vec3 bHalf = safeNormalize(blockLightDir + viewDirWorld);
                    float bSpec = pow(max(dot(worldNormal, bHalf), 0.0), shininess);
                    finalColor += placedBaseLight * bSpec * wetSurface * 0.16;
                }
                if ((handRawLight.r + handRawLight.g + handRawLight.b) > 0.001) {
                    vec3 hHalf = safeNormalize(handLightDir + viewDirWorld);
                    float hSpec = pow(max(dot(worldNormal, hHalf), 0.0), shininess);
                    finalColor += handRawLight * hSpec * wetSurface * 0.22;
                }
            #endif
        }
    }

    #if CRYSTAL_SPARKLE > 0
        if (isSparkle && !isHand && geomDist < 26.0) {
            float spFade = smoothstep(0.6, 2.0, geomDist) * (1.0 - smoothstep(10.0, 24.0, geomDist));
            float aaCoarse = smoothstep(0.095, 0.022, worldFootprint);
            float aaFine   = smoothstep(0.055, 0.014, worldFootprint);
            if (spFade * aaCoarse > 0.01) {
                vec3 spLight = vec3(0.0);
                vec3 p1 = worldPos * 8.5;
                vec3 c1 = floor(p1);
                vec3 f1 = fract(p1) - 0.5;
                vec3 r1 = hash33(c1);
                if (r1.x > 0.72) {
                    vec3 d1 = f1 - (r1 - 0.5) * 0.55;
                    float bead1 = exp(-dot(d1, d1) * 20.0) * aaCoarse;
                    if (bead1 > 0.01) {
                        vec3 cN = safeNormalize(worldNormal + (r1 * 2.0 - 1.0) * 0.55);
                        vec3 hSun = safeNormalize(lightDir + viewDirWorld);
                        spLight += directColor * shadow * pow(max(dot(cN, hSun), 0.0), 32.0) * bead1 * 1.45 * geoLitMask;
                        if (blockLight > 0.04) {
                            vec3 hBlk = safeNormalize(blockLightDir + viewDirWorld);
                            spLight += placedBaseLight * pow(max(dot(cN, hBlk), 0.0), 28.0) * bead1 * 0.85;
                        }
                        if ((handRawLight.r + handRawLight.g + handRawLight.b) > 0.005) {
                            vec3 hHnd = safeNormalize(handLightDir + viewDirWorld);
                            spLight += handRawLight * pow(max(dot(cN, hHnd), 0.0), 28.0) * bead1 * 1.05;
                        }
                    }
                }

                if (aaFine > 0.02) {
                    vec3 p2 = worldPos * 13.5 + vec3(11.3, 5.7, 19.1);
                    vec3 c2 = floor(p2);
                    vec3 f2 = fract(p2) - 0.5;
                    vec3 r2 = hash33(c2);
                    if (r2.y > 0.76) {
                        vec3 d2 = f2 - (r2 - 0.5) * 0.55;
                        float bead2 = exp(-dot(d2, d2) * 22.0) * aaFine;
                        if (bead2 > 0.01) {
                            vec3 cN2 = safeNormalize(worldNormal + (r2 * 2.0 - 1.0) * 0.60);
                            vec3 hSun2 = safeNormalize(lightDir + viewDirWorld);
                            spLight += directColor * shadow * pow(max(dot(cN2, hSun2), 0.0), 36.0) * bead2 * 1.25 * geoLitMask;
                        }
                    }
                }

                float warmTint = smoothstep(0.05, 0.25, albedo.r - albedo.b);
                vec3 grainCol = mix(vec3(0.88, 0.96, 1.08), vec3(1.08, 0.95, 0.72), warmTint);
                float spGain = (CRYSTAL_SPARKLE == 2) ? 1.25 : 0.62;
                finalColor += spLight * grainCol * spFade * spGain;
            }
        }
    #endif

    if (isLava) {
        vec3 emitAlbedo = pow(max(albedo, vec3(0.0)), vec3(1.10));
        #ifdef ENABLE_PROCEDURAL_LAVA
            finalColor = finalColor * 0.14 + emitAlbedo * mix(0.40, 2.65, pbrEmissive * pbrEmissive);
        #else
            finalColor = finalColor * 0.28 + emitAlbedo * 2.15;
        #endif
    } else if (isEmissive) {
        vec3 emitAlbedo = pow(max(albedo, vec3(0.0)), vec3(1.12));
        finalColor = finalColor * 0.28 + emitAlbedo * 2.15;
    } else if (pbrEmissive > 0.005) {
        vec3 emitAlbedo = pow(max(albedo, vec3(0.0)), vec3(1.10));
        finalColor += emitAlbedo * pbrEmissive * 2.65;
    }

    if (!isHand && (cameraPosition.y > LOW_CLOUD_BASE - 8.0 || worldPos.y > LOW_CLOUD_BASE)) {
        vec4 frontClouds = renderAllClouds(-viewDirWorld, geomDist, lightDir, sunDir, directColor, dayFactor, nightFactor, sunsetFactor, rainStrength, thunderStrength, ign, true);
        finalColor = finalColor * (1.0 - frontClouds.a) + frontClouds.rgb;
    }

    if (any(isnan(finalColor)) || any(isinf(finalColor))) finalColor = vec3(0.0);
    finalColor = clamp(finalColor, vec3(0.0), vec3(64.0));
    color = vec4(finalColor, 1.0);
    sceneCopy = vec4(finalColor, puddle);
}