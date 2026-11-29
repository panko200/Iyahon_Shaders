#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform sampler3D voxelLightBTex;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform vec3 sunPosition;
uniform float alphaTestRef;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
uniform int biome_precipitation;
uniform vec4 lightningBoltPosition;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 playerPosOut;
in vec3 worldPosOut;
in vec3 stableWorldPos;
flat in float isSnowVert;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 color;

float getSharpBoltFlicker(float t) {
    float f = fract(sin(floor(t * 36.0) * 127.1) * 43758.5453);
    return step(0.40, f) * 0.85 + 0.15;
}

vec3 getWeatherVoxelTint(vec3 wPos) {
    vec3 defaultTint = vec3(1.0, 0.56, 0.22);
    #ifndef ENABLE_VOXEL_LIGHT
        return defaultTint;
    #else
        vec3 vPosF = worldToVoxelPosF(wPos, cameraPosition);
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

bool detectSnowTexture() {
    float blueSum = 0.0;
    float whiteSum = 0.0;
    for (int i = 0; i < 16; i++) {
        float fi = float(i) + 0.5;
        vec2 p = vec2(fract(fi * 0.6180339), fi / 16.0);
        vec4 s = texture(gtexture, p);
        if (s.a > 0.15) {
            if (s.b > s.r * 1.35 + 0.08) blueSum += s.a;
            else whiteSum += s.a;
        }
    }
    if (whiteSum + blueSum > 0.01) return whiteSum > blueSum;
    return (biome_precipitation == 2);
}

void main() {
    bool isSnowTex = (isSnowVert > 0.5) || detectSnowTexture();
    vec2 colId = floor(stableWorldPos.xz);
    float colRand = fract(sin(dot(colId, vec2(127.1, 311.7))) * 43758.5453);
    float colRand2 = fract(sin(dot(colId, vec2(269.5, 183.3))) * 43758.5453);

    vec2 uv;
    if (isSnowTex) {
        float fallSpeed = 0.07 + colRand2 * 0.15 + thunderStrength * 0.45;
        float sway = sin(frameTimeCounter * 1.1 + colRand * 6.2831853 + stableWorldPos.y * 0.45) * 0.06;
        uv.x = fract(texcoord.x + sway);
        uv.y = fract(-stableWorldPos.y * 0.25 - frameTimeCounter * fallSpeed + colRand);
    } else {
        float fallSpeed = 1.8 + colRand2 * 0.95 + thunderStrength * 0.55;
        uv.x = texcoord.x;
        uv.y = fract(-stableWorldPos.y * 0.25 - frameTimeCounter * fallSpeed + colRand);
    }

    vec4 texCol = texture(gtexture, uv) * glcolor;
    if (texCol.a < max(alphaTestRef, 0.08)) {
        discard;
    }

    vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    float dayFactor = smoothstep(-0.10, 0.25, sunDir.y);

    float blockLight = clamp(lmcoord.x, 0.0, 1.0);
    float skyLight = clamp(lmcoord.y, 0.0, 1.0);

    vec3 albedo = pow(max(texCol.rgb, vec3(0.0)), vec3(2.2));
    vec3 skyTint = mix(vec3(0.045, 0.075, 0.14), vec3(0.28, 0.34, 0.42), dayFactor) * (0.25 + 0.75 * skyLight);
    skyTint *= mix(1.0, 1.25, thunderStrength);

    float isRain = smoothstep(0.06, 0.24, texCol.b - texCol.r);
    float lightFalloff = mix(pow(blockLight, 2.0), pow(blockLight, 3.4), isRain);
    vec3 torchTint = getWeatherVoxelTint(worldPosOut) * lightFalloff * 1.35;
    torchTint += computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, length(playerPosOut), 0.32) * mix(1.0, 0.78, isRain);

    vec3 boltTint = vec3(0.0);
    if (lightningBoltPosition.w > 0.5) {
        float bDist = length(playerPosOut - lightningBoltPosition.xyz);
        float flick = getSharpBoltFlicker(frameTimeCounter);
        boltTint = vec3(0.45, 0.64, 0.92) * (0.55 / (1.0 + bDist * bDist * 0.0007)) * flick * skyLight;
    }

    float rainDropLuma = max(texCol.b, dot(texCol.rgb, vec3(0.299, 0.587, 0.114)));
    vec3 litAlbedo = mix(albedo, vec3(pow(clamp(rainDropLuma, 0.0, 1.0), 1.35) * 0.92), isRain * 0.88);
    vec3 finalCol = albedo * skyTint + litAlbedo * (torchTint * mix(1.0, 1.30, isRain) + boltTint);
    float torchEnergy = max(torchTint.r, max(torchTint.g, torchTint.b));
    float alphaScale = mix(0.34, 0.48, thunderStrength) + clamp(torchEnergy * 0.11, 0.0, 0.15) * isRain;
    float finalAlpha = clamp(texCol.a * alphaScale, 0.0, 0.60);

    color = vec4(finalCol, finalAlpha);
}