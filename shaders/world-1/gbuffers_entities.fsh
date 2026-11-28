#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform float alphaTestRef;
uniform vec4 entityColor;
uniform int entityId;
uniform float frameTimeCounter;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 worldNormal;
in vec3 worldTangent;
in vec3 worldBitangent;

/* RENDERTARGETS: 0,1,2,5 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 normalOut;
layout(location = 2) out vec4 dataOut;
layout(location = 3) out vec4 pbrOut;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

void main() {
    color = texture(gtexture, texcoord) * glcolor;
    color.rgb = mix(color.rgb, entityColor.rgb, entityColor.a);
    if (color.a < max(alphaTestRef, 0.01)) {
        discard;
    }

    vec3 N = safeNormalize(worldNormal);
    vec3 T = safeNormalize(worldTangent);
    vec3 B = safeNormalize(worldBitangent);
    vec3 finalNormal = N;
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
                finalNormal = safeNormalize(T * tN.x + B * tN.y + N * tN.z);
                microAO = clamp(normalTex.b, 0.25, 1.0);
            #else
                vec3 tN = normalTex.rgb * 2.0 - 1.0;
                if (length(tN.xy) < 0.015) tN = vec3(0.0, 0.0, 1.0);
                tN.xy *= nScale;
                tN = safeNormalize(tN);
                finalNormal = safeNormalize(T * tN.x + B * tN.y + N * tN.z);
            #endif
        }
        #if PBR_FORMAT == 1
            smoothness = clamp(specTex.r, 0.0, 1.0);
            f0Raw = clamp(specTex.g, 0.0, 1.0);
            pbrEmissive = (specTex.a < 0.995) ? specTex.a : 0.0;
        #else
            smoothness = clamp(specTex.r, 0.0, 1.0);
            f0Raw = (specTex.g > 0.5) ? 0.92 : (specTex.g * 0.16);
            pbrEmissive = clamp(specTex.b, 0.0, 1.0);
        #endif
    #endif

    float mobGlow = 0.0;
    if (entityId == 10100) {
        float cyanMask = smoothstep(0.16, 0.52, max(color.g, color.b) - color.r * 0.45);
        mobGlow = cyanMask * (0.78 + 0.22 * sin(frameTimeCounter * 2.6)) * 0.95;
    } else if (entityId == 10101) {
        mobGlow = smoothstep(0.28, 0.72, color.r * 0.7 + color.g * 0.45);
    } else if (entityId == 10102) {
        mobGlow = smoothstep(0.25, 0.70, max(color.r, max(color.g, color.b))) * 0.68;
    } else if (entityId == 10103) {
        if (lmcoord.x > 0.94 && lmcoord.y > 0.94) {
            mobGlow = 0.95;
        } else {
            float mMax = max(color.r, max(color.g, color.b));
            float mMin = min(color.r, min(color.g, color.b));
            float mSat = (mMax > 0.001) ? ((mMax - mMin) / mMax) : 0.0;
            if (mSat > 0.42 && mMax > 0.38) mobGlow = 0.52;
        }
    } else if (entityId == 10104) {
        mobGlow = 0.38;
    } else if (entityId == 10105) {
        mobGlow = 0.95;
    }
    pbrEmissive = max(pbrEmissive, mobGlow);

    normalOut = vec4(finalNormal * 0.5 + 0.5, 1.0);
    dataOut = vec4(clamp(lmcoord, 0.0, 1.0), 0.5, 1.0);
    pbrOut = vec4(smoothness, f0Raw, microAO, pbrEmissive);
}