#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform mat4 gbufferModelViewInverse;
uniform vec3 sunPosition;
uniform float alphaTestRef;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;
uniform vec4 lightningBoltPosition;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 playerPosOut;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 color;

float getSharpBoltFlicker(float t) {
    float f = fract(sin(floor(t * 36.0) * 127.1) * 43758.5453);
    return step(0.40, f) * 0.85 + 0.15;
}

void main() {
    vec2 uv = texcoord;
    uv.y = fract(uv.y - frameTimeCounter * thunderStrength * 0.65);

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

    vec3 torchTint = vec3(1.0, 0.56, 0.22) * pow(blockLight, 2.0) * 0.85;
    torchTint += computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, length(playerPosOut), 0.32);

    vec3 boltTint = vec3(0.0);
    if (lightningBoltPosition.w > 0.5) {
        float bDist = length(playerPosOut - lightningBoltPosition.xyz);
        float flick = getSharpBoltFlicker(frameTimeCounter);
        boltTint = vec3(0.45, 0.64, 0.92) * (0.55 / (1.0 + bDist * bDist * 0.0007)) * flick * skyLight;
    }

    vec3 finalCol = albedo * (skyTint + torchTint + boltTint);
    float alphaScale = mix(0.34, 0.48, thunderStrength);
    float finalAlpha = clamp(texCol.a * alphaScale, 0.0, 0.56);

    color = vec4(finalCol, finalAlpha);
}