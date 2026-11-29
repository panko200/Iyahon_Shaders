#version 330 compatibility
#include "/settings.glsl"

/*
const int colortex0Format = RGB16F;
const int colortex1Format = RGB16;
const int colortex3Format = RGB16F;
const int colortex4Format = RGBA16F;
const int colortex5Format = RGBA8;
*/

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex5;
uniform sampler2D depthtex0;
uniform sampler2D depthtex2;
uniform sampler3D voxelLightBTex;
uniform sampler2D aoOutTex;

uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;

uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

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

const vec3 BH_DIR = vec3(0.42124, 0.44130, -0.79234);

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

float hash31(vec3 p) {
    p = fract(p * vec3(443.897, 441.423, 437.195));
    p += dot(p, p.yzx + 19.19);
    return fract((p.x + p.y) * p.z);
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
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm3D(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * valueNoise3D(p);
        p = p * 2.04 + vec3(13.7, 29.1, 17.3);
        a *= 0.5;
    }
    return v;
}

float fbm4(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * valueNoise(p);
        p = rot * p * 2.05 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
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
                return mix(defaultTint, normCol, smoothstep(0.002, 0.04, vPeak) * edgeFade);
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
    float G = (NdotV / (NdotV * (1.0 - k) + k)) * (NdotL / (NdotL * (1.0 - k) + k));
    float omv = 1.0 - VdotH;
    float omv2 = omv * omv;
    vec3 F = F0 + (1.0 - F0) * (omv2 * omv2 * omv);
    return min((D * G * F) / max(4.0 * NdotV * NdotL, 0.001) * NdotL, vec3(4.0));
}

vec3 renderEndUniverse(vec3 worldDir, float t) {
    vec3 bhRight = normalize(cross(vec3(0.0, 1.0, 0.0), BH_DIR));
    vec3 bhUp    = normalize(cross(BH_DIR, bhRight));

    float cosA = dot(worldDir, BH_DIR);
    vec2 bhXY  = vec2(dot(worldDir, bhRight), dot(worldDir, bhUp));
    float r = length(bhXY);

    vec3 lensedDir = worldDir;
    if (cosA > 0.0 && r > 0.001) {
        float bend = 0.011 / (r * r + 0.009);
        lensedDir = normalize(worldDir - (bhRight * bhXY.x + bhUp * bhXY.y) * (bend / r));
    }

    vec3 nCoord = lensedDir * 2.6 + vec3(t * 0.005, -t * 0.003, t * 0.004);
    float w1 = fbm3D(nCoord);
    float w2 = fbm3D(nCoord * 1.75 + vec3(w1 * 1.6, -w1 * 1.3, w1 * 1.1));
    float w3 = fbm3D(nCoord * 2.35 - vec3(w2 * 1.2, w1 * 1.4, -w2 * 0.9));
    float band = exp(-pow(abs(lensedDir.y * 1.15 - lensedDir.x * 0.45 + (w1 - 0.5) * 0.65), 1.4) * 3.6);

    vec3 deepSpace = vec3(0.004, 0.002, 0.012);
    vec3 nebPurple = vec3(0.28, 0.06, 0.50) * smoothstep(0.30, 0.80, w2) * (0.32 + 0.95 * band);
    vec3 nebCyan   = vec3(0.04, 0.25, 0.44) * smoothstep(0.44, 0.84, w3) * band;
    vec3 nebPink   = vec3(0.46, 0.09, 0.35) * pow(smoothstep(0.42, 0.86, w1 * w2 * 2.0), 1.5) * band;
    vec3 skyCol = deepSpace + (nebPurple + nebCyan + nebPink) * 0.72;

    // バラバラ独立位相 × 宝石箱みたいに活発にキラキラ瞬く星々！
    vec3 starCell1 = floor(lensedDir * 290.0);
    float s1 = hash31(starCell1);
    if (s1 > 0.9945) {
        float ph1 = hash31(starCell1 + vec3(37.1, 91.7, 53.3));
        float sp1 = hash31(starCell1 + vec3(11.3, 19.9, 83.7));
        float cl1 = hash31(starCell1 + vec3(71.9, 13.1, 29.7));
        float tw = 0.22 + 0.78 * pow(0.5 + 0.5 * sin(t * (2.6 + sp1 * 7.4) + ph1 * 6.2831853), 1.5);
        vec3 sTint = mix(vec3(0.68, 0.80, 1.0), vec3(1.0, 0.76, 0.96), cl1);
        skyCol += sTint * smoothstep(0.9945, 1.0, s1) * tw * 2.7;
    }
    vec3 starCell2 = floor(lensedDir * 150.0);
    float s2 = hash31(starCell2 + 19.7);
    if (s2 > 0.9968) {
        float ph2 = hash31(starCell2 + vec3(61.3, 27.9, 43.1));
        float sp2 = hash31(starCell2 + vec3(89.1, 41.7, 17.3));
        float tw2 = 0.28 + 0.72 * pow(0.5 + 0.5 * sin(t * (2.2 + sp2 * 6.4) + ph2 * 6.2831853), 1.5);
        skyCol += vec3(0.92, 0.88, 1.0) * smoothstep(0.9968, 1.0, s2) * tw2 * 3.8;
    }

    if (cosA > 0.15 && r < 0.75) {
        float tilt = 0.42;
        mat2 rotTilt = mat2(cos(tilt), -sin(tilt), sin(tilt), cos(tilt));
        vec2 p = rotTilt * bhXY;

        float eventHorizonR = 0.092;
        float holeMask = 1.0 - smoothstep(eventHorizonR - 0.006, eventHorizonR + 0.005, r);
        skyCol *= (1.0 - holeMask);

        skyCol += vec3(0.55, 0.30, 0.95) * exp(-max(r - eventHorizonR, 0.0) * 9.5) * 0.55 * (1.0 - holeMask);

        float photonRing = exp(-pow((r - (eventHorizonR + 0.007)) * 120.0, 2.0));
        skyCol += vec3(1.6, 1.25, 2.2) * photonRing * 2.4;

        float spin1 = -t * 0.35;
        mat2 mSpin1 = mat2(cos(spin1), -sin(spin1), sin(spin1), cos(spin1));
        float lensedRing = exp(-pow((r - (eventHorizonR + 0.036)) * 22.0, 2.0)) * smoothstep(0.05, 0.35, abs(p.y) / max(r, 0.001));
        float lSwirl = fbm4(mSpin1 * p * 16.0);
        vec3 diskHot  = vec3(2.4, 1.75, 1.25);
        vec3 diskPurp = vec3(1.15, 0.28, 1.95);
        skyCol += mix(diskPurp, diskHot, smoothstep(0.35, 0.85, lSwirl)) * lensedRing * (0.45 + 0.95 * lSwirl) * (1.0 - holeMask) * 1.45;

        vec2 diskP = vec2(p.x, p.y * 5.2);
        float diskR = length(diskP);
        float inBand = smoothstep(eventHorizonR * 0.88, eventHorizonR * 1.18, diskR) * (1.0 - smoothstep(0.18, 0.44, diskR));
        if (inBand > 0.002) {
            float swirlAng = -t * 0.55 + diskR * 9.5;
            mat2 mSwirl = mat2(cos(swirlAng), -sin(swirlAng), sin(swirlAng), cos(swirlAng));
            vec2 sp = mSwirl * diskP;
            float swirl1 = fbm4(sp * 14.0);
            float swirl2 = valueNoise(sp * 28.0 + vec2(3.7, -5.2));
            float bands = 0.45 + 0.85 * swirl1 * (0.65 + 0.35 * swirl2);
            float doppler = mix(0.72, 1.38, smoothstep(-0.32, 0.32, -p.x));
            vec3 dCol = mix(diskHot, diskPurp, smoothstep(eventHorizonR * 1.15, 0.36, diskR));
            float frontMask = smoothstep(0.025, -0.018, p.y);
            float vis = max(frontMask, 1.0 - holeMask);
            skyCol += dCol * inBand * bands * doppler * vis * 2.1;
        }
    }

    return skyCol;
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
        vec2 texel = 1.0 / max(vec2(textureSize(depthtex0, 0)), vec2(1.0));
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

void main() {
    float depth = texture(depthtex0, texcoord).r;
    float depthNoHand = texture(depthtex2, texcoord).r;
    vec4 rawColor = texture(colortex0, texcoord);
    vec4 data = texture(colortex2, texcoord);
    float matFlag = data.b;

    float ign = getIGN(gl_FragCoord.xy);

    if (depth >= 1.0 || matFlag < 0.25) {
        vec4 viewPos4 = gbufferProjectionInverse * vec4(texcoord * 2.0 - 1.0, 1.0, 1.0);
        vec3 worldDir = safeNormalize(mat3(gbufferModelViewInverse) * normalize(viewPos4.xyz / viewPos4.w));
        vec3 skyLin = (depth >= 1.0) ? renderEndUniverse(worldDir, frameTimeCounter) : pow(max(rawColor.rgb, vec3(0.0)), vec3(2.2));
        if (any(isnan(skyLin)) || any(isinf(skyLin))) skyLin = vec3(0.0);
        skyLin = clamp(skyLin, vec3(0.0), vec3(64.0));
        color = vec4(skyLin, 1.0);
        sceneCopy = vec4(skyLin, 0.0);
        return;
    }

    vec3 albedo = pow(max(rawColor.rgb, vec3(0.0)), vec3(2.2));
    vec3 worldNormal = safeNormalize(texture(colortex1, texcoord).rgb * 2.0 - 1.0);
    float blockLight = clamp(data.r, 0.0, 1.0);

    vec4 pbrData = texture(colortex5, texcoord);
    float pbrSmooth   = clamp(pbrData.r, 0.0, 1.0);
    float pbrF0Raw    = clamp(pbrData.g, 0.0, 1.0);
    float microAO     = (pbrData.b > 0.01) ? clamp(pbrData.b, 0.25, 1.0) : 1.0;
    float pbrEmissive = clamp(pbrData.a, 0.0, 1.0);
    bool  isMetal     = (pbrF0Raw >= 229.5 / 255.0);

    bool isHand = (depth < depthNoHand - 0.0001);
    bool isEmissive = (!isHand && matFlag >= 0.88);
    bool isLava = (!isHand && abs(matFlag - 0.94) < 0.025);

    vec3 ndcPos = vec3(texcoord, depth) * 2.0 - 1.0;
    vec4 viewPos4 = gbufferProjectionInverse * vec4(ndcPos, 1.0);
    vec3 viewPos = viewPos4.xyz / viewPos4.w;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    vec3 worldPos = playerPos + cameraPosition;
    float geomDist = length(playerPos);
    vec3 viewDirWorld = safeNormalize(-playerPos);
    vec3 geoNormalRaw = computeGeoNormal(texcoord, depth, playerPos, viewDirWorld, worldNormal, geomDist);
    vec3 geoNormal = isHand ? worldNormal : geoNormalRaw;

    #if AO_QUALITY > 0
        float rawAO = texture(aoOutTex, texcoord).r;
        if (isnan(rawAO) || isinf(rawAO)) rawAO = 1.0;
        float gtao = mix(1.0, clamp(pow(clamp(rawAO, 0.0, 1.0), 1.25), 0.28, 1.0), 1.0 - smoothstep(38.0, 56.0, geomDist));
    #else
        float gtao = 1.0;
    #endif
    float ao = (isHand ? 1.0 : gtao) * microAO;

    float bhDiffuse = max(dot(worldNormal, BH_DIR), 0.0);
    float rimWrap   = max(dot(worldNormal, -BH_DIR), 0.0) * 0.14;
    vec3 bhDirectCol = vec3(0.72, 0.56, 1.05) * 0.72;
    float hemi = mix(0.58, 1.0, worldNormal.y * 0.5 + 0.5);
    vec3 endAmbient = vec3(0.11, 0.075, 0.21) * hemi * ao;

    vec3 voxelGrad = vec3(0.0);
    float blockGradFade = 1.0 - smoothstep(26.0, 42.0, geomDist);
    bool needBlockGrad = (!isHand && !isEmissive && blockLight > 0.02 && blockGradFade > 0.005);
    vec3 placedTint = isHand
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

    vec3 placedBaseLight = placedTint * pow(blockLight, 2.0) * 2.65;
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

    float invSmooth = 1.0 - pbrSmooth;
    float roughness = max(invSmooth * invSmooth, 0.05);
    float glossCurve = pow(max(pbrSmooth, 0.0), 2.8);
    vec3 F0 = isMetal ? albedo : vec3(clamp(pbrF0Raw, 0.02, 0.16));
    float NdotV = clamp(dot(worldNormal, viewDirWorld), 0.0, 1.0);
    float omvEnv = 1.0 - NdotV;
    float omvEnv2 = omvEnv * omvEnv;
    vec3 Fenv = F0 + (max(vec3(1.0 - roughness), F0) - F0) * (omvEnv2 * omvEnv2 * omvEnv);
    vec3 kD = isMetal ? vec3(0.16) : (1.0 - Fenv * glossCurve * 0.65);

    vec3 finalColor = albedo * kD * (endAmbient + bhDirectCol * (bhDiffuse + rimWrap) * ao + torchLight);

    if (pbrSmooth > 0.05 || isMetal) {
        float directSpecWeight = isMetal ? 0.95 : (0.15 + 0.80 * glossCurve);
        vec3 ggxSpec = evalGGXSpecular(worldNormal, viewDirWorld, BH_DIR, roughness, F0);
        finalColor += bhDirectCol * ggxSpec * directSpecWeight;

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

        float envW = isMetal ? (0.35 + 0.55 * pbrSmooth) : (glossCurve * 0.55);
        finalColor += (vec3(0.14, 0.08, 0.26) + torchLight * 0.25) * Fenv * envW * ao;
    }

    if (isLava) {
        vec3 emitAlbedo = pow(max(albedo, vec3(0.0)), vec3(1.10));
        #ifdef ENABLE_PROCEDURAL_LAVA
            finalColor = finalColor * 0.14 + emitAlbedo * mix(0.40, 2.65, pbrEmissive * pbrEmissive);
        #else
            finalColor = finalColor * 0.28 + emitAlbedo * 2.25;
        #endif
    } else if (isEmissive) {
        vec3 emitAlbedo = pow(max(albedo, vec3(0.0)), vec3(1.12));
        finalColor = finalColor * 0.28 + emitAlbedo * 2.25;
    } else if (pbrEmissive > 0.005) {
        vec3 emitAlbedo = pow(max(albedo, vec3(0.0)), vec3(1.10));
        finalColor += emitAlbedo * pbrEmissive * 2.65;
    }

    if (any(isnan(finalColor)) || any(isinf(finalColor))) finalColor = vec3(0.0);
    finalColor = clamp(finalColor, vec3(0.0), vec3(64.0));
    color = vec4(finalColor, 1.0);
    sceneCopy = vec4(finalColor, 0.0);
}