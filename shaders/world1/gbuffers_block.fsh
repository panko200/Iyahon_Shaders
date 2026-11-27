#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform float alphaTestRef;
uniform float frameTimeCounter;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 worldNormal;
in vec3 worldTangent;
in vec3 worldBitangent;
in vec3 worldPosOut;
in vec3 playerPosOut;
in float isEnderChest;

/* RENDERTARGETS: 0,1,2,5 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 normalOut;
layout(location = 2) out vec4 dataOut;
layout(location = 3) out vec4 pbrOut;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

void main() {
    vec4 texCol = texture(gtexture, texcoord) * glcolor;
    if (texCol.a < max(alphaTestRef, 0.01)) {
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

    if (isEnderChest > 0.5) {
        vec3 viewDirW = safeNormalize(-playerPosOut);
        float bodyMask = 1.0 - smoothstep(0.18, 0.42, texCol.r - texCol.b);
        vec3 cp = worldPosOut * 2.2 - viewDirW * 0.9 + vec3(frameTimeCounter * 0.28, -frameTimeCounter * 0.18, frameTimeCounter * 0.22);
        float w1 = sin(cp.x * 3.1 + sin(cp.y * 2.7 + cp.z * 2.3)) * 0.5 + 0.5;
        float w2 = cos(cp.z * 3.7 - cos(cp.x * 2.9 - cp.y * 3.3 + frameTimeCounter * 0.5)) * 0.5 + 0.5;
        float nebula = smoothstep(0.30, 0.88, w1 * 0.58 + w2 * 0.42);
        float rim = pow(1.0 - clamp(dot(viewDirW, N), 0.0, 1.0), 2.6);

        vec3 iridCol = mix(vec3(0.06, 0.52, 0.56), vec3(0.58, 0.18, 0.95), w2);
        vec3 voidCol = iridCol * (nebula * 0.26 + rim * 0.48);
        float cosmicGlow = clamp(nebula * 0.35 + rim * 0.42, 0.0, 1.0);

        texCol.rgb = mix(texCol.rgb, clamp(texCol.rgb + voidCol, 0.0, 1.0), bodyMask);
        smoothness = max(smoothness, 0.72 * bodyMask);
        pbrEmissive = max(pbrEmissive, cosmicGlow * bodyMask * 0.42);
    }

    color = texCol;
    normalOut = vec4(finalNormal * 0.5 + 0.5, 1.0);
    dataOut = vec4(clamp(lmcoord, 0.0, 1.0), 0.5, 1.0);
    pbrOut = vec4(smoothness, f0Raw, microAO, pbrEmissive);
}
