#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform sampler3D voxelLightBTex;

uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;
uniform vec3 skyColor;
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

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 color;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

float getSharpBoltFlicker(float t) {
    float f = fract(sin(floor(t * 36.0) * 127.1) * 43758.5453);
    return step(0.40, f) * 0.85 + 0.15;
}

vec3 getVoxelBlockLightTint(vec3 wPos) {
    vec3 defaultTint = vec3(1.0, 0.54, 0.18);
    #ifndef ENABLE_VOXEL_LIGHT
        return defaultTint;
    #else
        vec3 vPosF = worldToVoxelPosF(wPos, cameraPosition);
        if (all(greaterThan(vPosF, vec3(1.0))) && all(lessThan(vPosF, vec3(VOXEL_SIZE_F - 1.0)))) {
            vec3 vRGB = texture(voxelLightBTex, vPosF / VOXEL_SIZE_F).rgb;
            float vPeak = max(vRGB.r, max(vRGB.g, vRGB.b));
            if (vPeak > 0.002) {
                vec3 normCol = vRGB / vPeak;
                return mix(defaultTint, normCol, smoothstep(0.002, 0.04, vPeak));
            }
        }
        return defaultTint;
    #endif
}

void main() {
    vec4 texCol = texture(gtexture, texcoord) * glcolor;
    if (texCol.a < max(alphaTestRef, 0.02)) {
        discard;
    }

    vec3 albedo = pow(max(texCol.rgb, vec3(0.0)), vec3(2.2));
    vec3 n = safeNormalize(worldNormal);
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
    vec3 directCol = (mix(daySunCol, sunsetCol, sunsetFactor) * sunHorizonFade + nightMoonCol * moonHorizonFade) * weatherAtten;

    float blockLight = clamp(lmcoord.x, 0.0, 1.0);
    float skyLight = clamp(lmcoord.y, 0.0, 1.0);

    float hemi = mix(0.68, 1.0, n.y * 0.5 + 0.5);
    vec3 dayAmbient = vec3(0.32, 0.48, 0.74) * 0.58;
    vec3 sunsetAmbient = vec3(0.42, 0.30, 0.48) * 0.50;
    vec3 nightAmbient = vec3(0.06, 0.10, 0.20) * 0.52;
    vec3 skyAmbient = mix(nightAmbient, mix(dayAmbient, sunsetAmbient, sunsetFactor), dayFactor);
    skyAmbient = mix(skyAmbient, vec3(0.20, 0.24, 0.31) * (0.34 + 0.34 * dayFactor), rainStrength * 0.78);
    skyAmbient = mix(skyAmbient, vec3(0.07, 0.09, 0.13) * (0.45 + 0.55 * dayFactor), thunderStrength * 0.80);

    vec3 boltAmbient = vec3(0.0);
    if (lightningBoltPosition.w > 0.5) {
        float flick = getSharpBoltFlicker(frameTimeCounter);
        boltAmbient = vec3(0.42, 0.58, 0.88) * 0.55 * flick * skyLight;
    }

    bool isNether = (fogColor.r > fogColor.b * 1.8 + 0.08 && fogColor.g < 0.16);
    vec3 baseCaveCol = vec3(0.011, 0.014, 0.020);
    #if CAVE_DARKNESS == 0
        baseCaveCol = vec3(0.028, 0.032, 0.042);
    #elif CAVE_DARKNESS == 2
        baseCaveCol = vec3(0.0035, 0.0045, 0.0070);
    #endif
    vec3 caveAmbient = baseCaveCol + pow(max(fogColor, vec3(0.0)), vec3(2.2)) * (isNether ? 0.095 : 0.012);
    vec3 ambientLight = ((skyAmbient + boltAmbient) * pow(skyLight, 1.35) + caveAmbient) * hemi;

    vec3 placedTint = getVoxelBlockLightTint(cameraPosition);
    vec3 torchLight = placedTint * pow(blockLight, 2.0) * 2.55;
    torchLight += computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, 0.5, 0.78);

    float diffuse = max(dot(n, lightDir), 0.0);
    float shadow = smoothstep(0.4, 0.95, skyLight) * smoothstep(0.05, 0.25, skyLight);

    vec3 lit = albedo * (ambientLight + directCol * diffuse * shadow + torchLight);
    color = vec4(lit, texCol.a);
}