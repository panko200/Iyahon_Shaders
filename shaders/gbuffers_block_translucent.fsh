#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform sampler2D shadowtex0;
uniform sampler3D voxelLightBTex;

uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;
uniform vec3 fogColor;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
uniform vec4 lightningBoltPosition;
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

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

float getSharpBoltFlicker(float t) {
    float f = fract(sin(floor(t * 36.0) * 127.1) * 43758.5453);
    return step(0.40, f) * 0.85 + 0.15;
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

vec3 distortShadowClipPos(vec3 clipPos) {
    float dist = length(clipPos.xy);
    float distortFactor = dist * 0.85 + 0.15;
    clipPos.xy /= distortFactor;
    clipPos.z *= 0.5;
    return clipPos;
}

float getBlockEntityShadow(vec3 pPos, vec3 wNormal, float NdotL) {
    float distXZ = length(pPos.xz);
    float distFade = 1.0 - smoothstep(150.0, 188.0, distXZ);
    if (distFade <= 0.001) return 1.0;

    float normalBias = 0.06 + 0.07 * (1.0 - max(NdotL, 0.0));
    vec4 shadowClipPos = shadowProjection * (shadowModelView * vec4(pPos + wNormal * normalBias, 1.0));
    shadowClipPos.z -= 0.0012;
    shadowClipPos.xyz = distortShadowClipPos(shadowClipPos.xyz);
    vec3 sc = shadowClipPos.xyz * 0.5 + 0.5;

    if (sc.x < 0.001 || sc.x > 0.999 || sc.y < 0.001 || sc.y > 0.999 || sc.z < 0.0 || sc.z > 1.0) {
        return 1.0;
    }

    float r = 1.6 / 2048.0;
    float lit = 0.0;
    lit += (sc.z <= texture(shadowtex0, clamp(sc.xy + vec2( r,  r), 0.0, 1.0)).r) ? 1.0 : 0.0;
    lit += (sc.z <= texture(shadowtex0, clamp(sc.xy + vec2(-r,  r), 0.0, 1.0)).r) ? 1.0 : 0.0;
    lit += (sc.z <= texture(shadowtex0, clamp(sc.xy + vec2( r, -r), 0.0, 1.0)).r) ? 1.0 : 0.0;
    lit += (sc.z <= texture(shadowtex0, clamp(sc.xy + vec2(-r, -r), 0.0, 1.0)).r) ? 1.0 : 0.0;
    lit *= 0.25;

    return mix(1.0, lit, distFade);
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
    float skyLight = clamp(lmcoord.y, 0.0, 1.0);

    vec3 sunDir = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 lightDir = safeNormalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    float sunHeight = sunDir.y;

    float dayFactor = smoothstep(-0.08, 0.24, sunHeight);
    float sunsetFactor = clamp(1.0 - abs(sunHeight - 0.05) / 0.22, 0.0, 1.0);
    float sunHorizonFade  = smoothstep(0.018, 0.14, sunHeight)  * smoothstep(0.018, 0.075, lightDir.y) * step(0.0, dot(lightDir, sunDir));
    float moonHorizonFade = smoothstep(0.018, 0.14, -sunHeight) * smoothstep(0.018, 0.075, lightDir.y) * step(0.0, -dot(lightDir, sunDir));
    float weatherAtten = clamp(1.0 - rainStrength * 0.80 - thunderStrength * 0.35, 0.015, 1.0);

    vec3 daySunCol = vec3(1.0, 0.94, 0.84) * 2.45;
    vec3 sunsetCol = vec3(1.0, 0.42, 0.12) * 2.35;
    vec3 nightMoonCol = vec3(0.32, 0.50, 0.92) * 0.38;
    vec3 directColor = (mix(daySunCol, sunsetCol, sunsetFactor) * sunHorizonFade + nightMoonCol * moonHorizonFade) * weatherAtten;

    float NdotL = dot(n, lightDir);
    float diffuse = max(NdotL, 0.0);
    float shadow = (dot(geomN, lightDir) > 0.0) ? getBlockEntityShadow(playerPosOut, geomN, dot(geomN, lightDir)) : 0.0;
    shadow *= smoothstep(0.05, 0.25, skyLight);

    float hemi = mix(0.68, 1.0, n.y * 0.5 + 0.5);
    vec3 dayAmbient = vec3(0.32, 0.48, 0.74) * 0.58;
    vec3 sunsetAmbient = vec3(0.42, 0.30, 0.48) * 0.50;
    vec3 nightAmbient = vec3(0.06, 0.10, 0.20) * 0.52;
    vec3 skyAmbient = mix(nightAmbient, mix(dayAmbient, sunsetAmbient, sunsetFactor), dayFactor);
    skyAmbient = mix(skyAmbient, vec3(0.20, 0.24, 0.31) * (0.34 + 0.34 * dayFactor), rainStrength * 0.78);
    skyAmbient = mix(skyAmbient, vec3(0.07, 0.09, 0.13) * (0.45 + 0.55 * dayFactor), thunderStrength * 0.80);

    vec3 boltAmbient = vec3(0.0);
    if (lightningBoltPosition.w > 0.5) {
        float bDist = length(playerPosOut - lightningBoltPosition.xyz);
        float flick = getSharpBoltFlicker(frameTimeCounter);
        boltAmbient = vec3(0.42, 0.58, 0.88) * (0.65 / (1.0 + bDist * bDist * 0.0008)) * flick * skyLight;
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
    vec3 ambientLight = ((skyAmbient + boltAmbient) * pow(skyLight, 1.35) + caveAmbient) * hemi * microAO;

    vec3 placedTint = getVoxelBlockLightTint(worldPosOut, n);
    vec3 torchLight = placedTint * pow(blockLight, 2.0) * 2.55;
    float handFacing = 0.35 + 0.65 * max(dot(n, viewDirWorld), 0.0);
    torchLight += computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, length(playerPosOut), handFacing);

    bool isMetal = (f0Raw >= 229.5 / 255.0);
    vec3 F0 = isMetal ? albedo : vec3(max(f0Raw, 0.04));
    vec3 diffuseAlbedo = isMetal ? (albedo * 0.22) : albedo;
    vec3 finalColor = diffuseAlbedo * (ambientLight + directColor * diffuse * shadow + torchLight);

    if (smoothness > 0.02 || isMetal) {
        float rough = max(pow(1.0 - smoothness, 2.0), 0.05);
        vec3 halfVec = safeNormalize(lightDir + viewDirWorld);
        float NdotH = max(dot(n, halfVec), 0.0);
        float a2 = rough * rough;
        float denom = NdotH * NdotH * (a2 - 1.0) + 1.0;
        float D = a2 / max(3.14159 * denom * denom, 0.0005);
        vec3 F = F0 + (1.0 - F0) * pow(1.0 - max(dot(halfVec, viewDirWorld), 0.0), 5.0);
        finalColor += directColor * D * F * (diffuse * shadow * 0.45);
        if (isMetal) {
            finalColor += F0 * (ambientLight * 1.4 + torchLight * 0.55) * (0.35 + 0.65 * smoothness);
        }
    }

    if (pbrEmissive > 0.005) {
        finalColor += albedo * pbrEmissive * 2.65;
    }

    color = vec4(finalColor, texCol.a);
    sceneCopyOut = vec4(finalColor, texCol.a);
}
