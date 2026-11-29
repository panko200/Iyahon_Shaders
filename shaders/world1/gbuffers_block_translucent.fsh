#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform sampler3D voxelLightBTex;

uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float alphaTestRef;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 worldNormal;
in vec3 worldTangent;
in vec3 worldBitangent;
in vec3 playerPosOut;
in vec3 worldPosOut;
in float isEnderChest;

/* RENDERTARGETS: 0,4 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 sceneCopyOut;

const vec3 BH_DIR = vec3(0.42124, 0.44130, -0.79234);

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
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

void main() {
    vec4 texCol = texture(gtexture, texcoord) * glcolor;
    if (texCol.a < max(alphaTestRef, 0.01)) {
        discard;
    }

    vec3 geomN = safeNormalize(worldNormal);
    vec3 T = safeNormalize(worldTangent);
    vec3 B = safeNormalize(worldBitangent);
    vec3 n = geomN;

    float smoothness = 0.0;
    float f0Raw = 0.0;
    float microAO = 1.0;
    float pbrEmissive = 0.0;

    #if PBR_FORMAT > 0
        vec4 normalTex = texture(normals, texcoord);
        vec4 specTex   = texture(specular, texcoord);
        if (length(normalTex.xy) > 0.001) {
            float nScale = getNormalMapScale();
            #if PBR_FORMAT == 1
                vec2 nXY = normalTex.xy * 2.0 - 1.0;
                if (length(nXY) < 0.015) nXY = vec2(0.0);
                nXY *= nScale;
                float nZ = sqrt(max(1.0 - dot(nXY, nXY), 0.04));
                vec3 tN = safeNormalize(vec3(nXY, nZ));
                n = safeNormalize(T * tN.x + B * tN.y + geomN * tN.z);
                microAO = clamp(normalTex.b, 0.25, 1.0);
            #else
                vec3 tN = normalTex.rgb * 2.0 - 1.0;
                if (length(tN.xy) < 0.015) tN = vec3(0.0, 0.0, 1.0);
                tN.xy *= nScale;
                tN = safeNormalize(tN);
                n = safeNormalize(T * tN.x + B * tN.y + geomN * tN.z);
            #endif
        }
        #if PBR_FORMAT == 1
            smoothness = clamp(specTex.r, 0.0, 1.0);
            f0Raw = clamp(specTex.g, 0.0, 1.0);
            pbrEmissive = (specTex.a < 0.995 && specTex.a > 0.005) ? specTex.a : 0.0;
        #else
            smoothness = clamp(specTex.r, 0.0, 1.0);
            f0Raw = (specTex.g > 0.5) ? 0.92 : (specTex.g * 0.16);
            pbrEmissive = clamp(specTex.b, 0.0, 1.0);
        #endif
    #endif

    if (isEnderChest > 0.5) {
        vec3 ecViewDir = safeNormalize(-playerPosOut);
        float bodyMask = 1.0 - smoothstep(0.18, 0.42, texCol.r - texCol.b);
        vec3 cp = worldPosOut * 2.2 - ecViewDir * 0.9 + vec3(frameTimeCounter * 0.28, -frameTimeCounter * 0.18, frameTimeCounter * 0.22);
        float w1 = sin(cp.x * 3.1 + sin(cp.y * 2.7 + cp.z * 2.3)) * 0.5 + 0.5;
        float w2 = cos(cp.z * 3.7 - cos(cp.x * 2.9 - cp.y * 3.3 + frameTimeCounter * 0.5)) * 0.5 + 0.5;
        float nebula = smoothstep(0.30, 0.88, w1 * 0.58 + w2 * 0.42);
        float rim = pow(1.0 - clamp(dot(ecViewDir, geomN), 0.0, 1.0), 2.6);

        vec3 iridCol = mix(vec3(0.06, 0.52, 0.56), vec3(0.58, 0.18, 0.95), w2);
        vec3 voidCol = iridCol * (nebula * 0.26 + rim * 0.48);
        float cosmicGlow = clamp(nebula * 0.35 + rim * 0.42, 0.0, 1.0);

        texCol.rgb = mix(texCol.rgb, clamp(texCol.rgb + voidCol, 0.0, 1.0), bodyMask);
        smoothness = max(smoothness, 0.72 * bodyMask);
        pbrEmissive = max(pbrEmissive, cosmicGlow * bodyMask * 0.42);
    }

    vec3 albedo = pow(max(texCol.rgb, vec3(0.0)), vec3(2.2));
    vec3 viewDirWorld = safeNormalize(-playerPosOut);
    float blockLight = clamp(lmcoord.x, 0.0, 1.0);

    float bhDiffuse = max(dot(n, BH_DIR), 0.0);
    float rimWrap   = max(dot(n, -BH_DIR), 0.0) * 0.14;
    vec3 bhDirectCol = vec3(0.72, 0.56, 1.05) * 0.72;
    float hemi = mix(0.58, 1.0, n.y * 0.5 + 0.5);
    vec3 endAmbient = vec3(0.11, 0.075, 0.21) * hemi * microAO;

    vec3 placedTint = getVoxelBlockLightTint(worldPosOut, n);
    vec3 torchLight = placedTint * pow(blockLight, 2.0) * 2.65;
    float handFacing = 0.35 + 0.65 * max(dot(n, viewDirWorld), 0.0);
    torchLight += computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, length(playerPosOut), handFacing);

    bool isMetal = (f0Raw >= 229.5 / 255.0);
    vec3 F0 = isMetal ? albedo : vec3(clamp(f0Raw, 0.02, 0.16));
    float glossCurve = pow(max(smoothness, 0.0), 2.8);
    float invSmooth = 1.0 - smoothness;
    float roughness = max(invSmooth * invSmooth, 0.05);
    float NdotV = clamp(dot(n, viewDirWorld), 0.0, 1.0);
    float omvEnv = 1.0 - NdotV;
    float omvEnv2 = omvEnv * omvEnv;
    vec3 Fenv = F0 + (max(vec3(1.0 - roughness), F0) - F0) * (omvEnv2 * omvEnv2 * omvEnv);
    vec3 kD = isMetal ? vec3(0.16) : (1.0 - Fenv * glossCurve * 0.65);

    vec3 finalColor = albedo * kD * (endAmbient + bhDirectCol * (bhDiffuse + rimWrap) * microAO + torchLight);

    if (smoothness > 0.05 || isMetal) {
        vec3 halfVec = safeNormalize(BH_DIR + viewDirWorld);
        float NdotH = max(dot(n, halfVec), 0.0);
        float a2 = roughness * roughness;
        float denom = NdotH * NdotH * (a2 - 1.0) + 1.0;
        float D = a2 / max(3.14159 * denom * denom, 0.0005);
        vec3 F = F0 + (1.0 - F0) * pow(1.0 - max(dot(halfVec, viewDirWorld), 0.0), 5.0);
        float directSpecWeight = isMetal ? 0.95 : (0.15 + 0.80 * glossCurve);
        finalColor += bhDirectCol * D * F * (bhDiffuse * directSpecWeight * 0.45);
        float envW = isMetal ? (0.35 + 0.55 * smoothness) : (glossCurve * 0.55);
        finalColor += (vec3(0.14, 0.08, 0.26) + torchLight * 0.25) * Fenv * envW * microAO;
    }

    if (pbrEmissive > 0.005) {
        finalColor += albedo * pbrEmissive * 2.65;
    }

    color = vec4(finalColor, texCol.a);
    sceneCopyOut = vec4(finalColor, texCol.a);
}
