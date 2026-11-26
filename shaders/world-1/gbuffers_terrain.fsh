#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D gtexture;
uniform sampler2D normals;
uniform sampler2D specular;
uniform float alphaTestRef;

in vec2 texcoord;
in vec2 lmcoord;
in vec4 glcolor;
in vec3 worldNormal;
in vec3 worldTangent;
in vec3 worldBitangent;
in vec3 playerPosOut;
in vec3 worldPosOut;
in vec4 spriteBounds;
in float matFlag;

/* RENDERTARGETS: 0,1,2,5 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 normalOut;
layout(location = 2) out vec4 dataOut;
layout(location = 3) out vec4 pbrOut;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

// 反対側の枠がワープして二重にならないよう、スプライト境界内に安全クランプ！
vec2 clampSpriteUV(vec2 uv, vec2 sMin, vec2 sSize) {
    vec2 pad = sSize * 0.002;
    return clamp(uv, sMin + pad, sMin + sSize - pad);
}

void main() {
    vec3 N = safeNormalize(worldNormal);
    vec3 T = safeNormalize(worldTangent);
    vec3 B = safeNormalize(worldBitangent);

    vec2 uv = texcoord;
    vec2 dUVdx = dFdx(texcoord);
    vec2 dUVdy = dFdy(texcoord);
    float viewDist = length(playerPosOut);

    // 1. 正しい奥行き方向の POM（LabPBR: 1.0=表面、0.0=深い溝 → depth = 1.0 - height！）
    #if PBR_FORMAT > 0 && defined(ENABLE_POM)
        if (matFlag < 0.70 && viewDist < 22.0 && spriteBounds.z > 0.0005 && spriteBounds.w > 0.0005) {
            float h0 = textureGrad(normals, uv, dUVdx, dUVdy).a;
            float d0 = 1.0 - h0;
            // バニラ(h0=1.0→d0=0.0)や一番手前の出っ張った枠(d0=0.0)は一切ズレない！
            if (d0 > 0.004 && h0 > 0.004) {
                vec3 viewDirW = safeNormalize(-playerPosOut);
                vec3 viewDirTS = vec3(dot(viewDirW, T), dot(viewDirW, B), dot(viewDirW, N));
                if (viewDirTS.z > 0.16) {
                    const int POM_STEPS = 12;
                    float distFade = 1.0 - smoothstep(12.0, 22.0, viewDist);
                    float pomDepth = 0.030 * distFade;

                    vec2 maxDelta = (viewDirTS.xy / max(viewDirTS.z, 0.35)) * pomDepth * spriteBounds.zw;
                    vec2 stepUV = maxDelta / float(POM_STEPS);
                    float layerStep = 1.0 / float(POM_STEPS);

                    float currLayerDepth = 0.0;
                    vec2 currUV = uv;
                    float currDepthMap = d0;
                    vec2 prevUV = currUV;
                    float prevDepthMap = currDepthMap;

                    for (int i = 0; i < POM_STEPS; i++) {
                        if (currLayerDepth >= currDepthMap) break;
                        prevUV = currUV;
                        prevDepthMap = currDepthMap;
                        currUV -= stepUV;
                        currLayerDepth += layerStep;
                        vec2 cUV = clampSpriteUV(currUV, spriteBounds.xy, spriteBounds.zw);
                        currDepthMap = 1.0 - textureGrad(normals, cUV, dUVdx, dUVdy).a;
                    }

                    // 正しい符号の線形補間で滑らかな立体視差！
                    float afterD  = currLayerDepth - currDepthMap;
                    float beforeD = prevDepthMap - (currLayerDepth - layerStep);
                    float weight  = clamp(afterD / max(afterD + beforeD, 0.0001), 0.0, 1.0);
                    uv = clampSpriteUV(mix(currUV, prevUV, weight), spriteBounds.xy, spriteBounds.zw);
                }
            }
        }
    #endif

    vec4 texCol = textureGrad(gtexture, uv, dUVdx, dUVdy) * glcolor;
    if (texCol.a < alphaTestRef) {
        discard;
    }

    vec3 finalNormal = N;
    float smoothness = 0.0;
    float f0Raw = 0.0;
    float microAO = 1.0;
    float pbrEmissive = 0.0;

    // 2. ノーマルマップ＆スペキュラマップのデコード
    #if PBR_FORMAT > 0
        vec4 normalTex = textureGrad(normals, uv, dUVdx, dUVdy);
        vec4 specTex   = textureGrad(specular, uv, dUVdx, dUVdy);

        if (length(normalTex.xy) > 0.001) {
            float nScale = getNormalMapScale() * (1.0 - smoothstep(48.0, 96.0, viewDist) * 0.45);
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
                microAO = 1.0;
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

    color = texCol;
    normalOut = vec4(finalNormal * 0.5 + 0.5, 1.0);
    float outFlag = (matFlag > 0.30 && matFlag < 0.42) ? 0.5 : matFlag;
    dataOut = vec4(clamp(lmcoord, 0.0, 1.0), outFlag, 1.0);
    pbrOut = vec4(smoothness, f0Raw, microAO, pbrEmissive);
}