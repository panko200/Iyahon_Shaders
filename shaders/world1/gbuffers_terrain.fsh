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
in vec3 playerPosOut;
in vec3 worldPosOut;
in vec4 spriteBounds;
in float matFlag;
flat in int blockGroup;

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

vec2 lavaHash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float lavaNoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = lavaHash22(i).x;
    float b = lavaHash22(i + vec2(1.0, 0.0)).x;
    float c = lavaHash22(i + vec2(0.0, 1.0)).x;
    float d = lavaHash22(i + vec2(1.0, 1.0)).x;
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void main() {
    vec3 N = safeNormalize(worldNormal);
    vec3 T = safeNormalize(worldTangent);
    vec3 B = safeNormalize(worldBitangent);

    vec2 uv = texcoord;
    vec2 dUVdx = dFdx(texcoord);
    vec2 dUVdy = dFdy(texcoord);
    vec3 dPdx = dFdx(playerPosOut);
    vec3 dPdy = dFdy(playerPosOut);
    float viewDist = length(playerPosOut);

    // 1. 画面空間ヤコビアンに基づく厳密 2D DDA (テクセル格子レイトレース) POM！
    bool pomHitWall = false;
    vec3 pomWallWorldN = vec3(0.0);
    float pomCavity = 1.0;
    #if PBR_FORMAT > 0 && defined(ENABLE_POM)
        if (blockGroup != 1 && matFlag < 0.70 && viewDist < 26.0 && spriteBounds.z > 0.0005 && spriteBounds.w > 0.0005) {
            float h0 = textureGrad(normals, uv, dUVdx, dUVdy).a;
            float d0 = 1.0 - h0;
            vec3 viewDirW = safeNormalize(-playerPosOut);
            float viewZ = dot(viewDirW, N);
            if (d0 > 0.004 && h0 > 0.001 && viewZ > 0.10) {
                float distFade = 1.0 - smoothstep(14.0, 26.0, viewDist);
                float pomDepth = getPomDepth() * distFade;
                float scaleP = max(max(length(dPdx), length(dPdy)), 1e-7);
                vec3 sPx = dPdx / scaleP;
                vec3 sPy = dPdy / scaleP;
                float g00 = dot(sPx, sPx);
                float g01 = dot(sPx, sPy);
                float g11 = dot(sPy, sPy);
                float gDet = g00 * g11 - g01 * g01;

                if (gDet > 1e-4) {
                    vec3 inDir = -viewDirW;
                    vec3 deltaP = (inDir + N * viewZ) * (pomDepth / max(viewZ, 0.45));
                    float rhs0 = dot(deltaP, sPx);
                    float rhs1 = dot(deltaP, sPy);
                    float invDet = 1.0 / gDet;
                    float alpha = (g11 * rhs0 - g01 * rhs1) * invDet;
                    float beta  = (g00 * rhs1 - g01 * rhs0) * invDet;
                    vec2 maxDelta = (alpha * dUVdx + beta * dUVdy) / scaleP;

                    float deltaMag = length(maxDelta / max(spriteBounds.zw, vec2(0.00001)));
                    if (deltaMag > 0.48) {
                        maxDelta *= (0.48 / deltaMag);
                    }

                    vec2 atlasRes = vec2(textureSize(normals, 0));
                    vec2 sMin = spriteBounds.xy;
                    vec2 sSize = spriteBounds.zw;
                    vec2 sMinTex = floor(sMin * atlasRes + 0.01);
                    vec2 sMaxTex = max(floor((sMin + sSize) * atlasRes - 0.5), sMinTex);

                    vec2 texPos = uv * atlasRes;
                    vec2 cell = clamp(floor(texPos), sMinTex, sMaxTex);
                    vec2 rayTex = maxDelta * atlasRes;
                    float cellDepth = 1.0 - texelFetch(normals, ivec2(cell), 0).a;

                    if (cellDepth > 0.004 && length(rayTex) > 1e-4) {
                        vec2 stepDir = vec2(rayTex.x >= 0.0 ? 1.0 : -1.0, rayTex.y >= 0.0 ? 1.0 : -1.0);
                        vec2 invRay = vec2(
                            abs(rayTex.x) > 1e-6 ? 1.0 / abs(rayTex.x) : 1e8,
                            abs(rayTex.y) > 1e-6 ? 1.0 / abs(rayTex.y) : 1e8
                        );
                        vec2 nextBound = cell + max(stepDir, vec2(0.0));
                        vec2 tMax = abs(nextBound - texPos) * invRay;

                        float tCurr = 0.0;
                        bool hit = false;

                        for (int i = 0; i < 32; i++) {
                            bool stepX = tMax.x < tMax.y;
                            float tNext = stepX ? tMax.x : tMax.y;
                            float tLimit = min(tNext, 1.0);

                            // 現在テクセルの水平床面にヒットするか判定
                            if (cellDepth <= tLimit) {
                                float tHit = clamp(cellDepth, tCurr, 1.0);
                                uv = clampSpriteUV((texPos + rayTex * tHit) / atlasRes, sMin, sSize);
                                pomCavity = mix(1.0, 0.86, clamp(cellDepth, 0.0, 1.0));
                                hit = true;
                                break;
                            }

                            if (tNext >= 1.0) {
                                uv = clampSpriteUV((texPos + rayTex) / atlasRes, sMin, sSize);
                                pomCavity = 0.86;
                                hit = true;
                                break;
                            }

                            // 隣接テクセルの垂直境界面へステップ
                            if (stepX) {
                                cell.x += stepDir.x;
                                tMax.x += invRay.x;
                            } else {
                                cell.y += stepDir.y;
                                tMax.y += invRay.y;
                            }

                            if (cell.x < sMinTex.x || cell.x > sMaxTex.x || cell.y < sMinTex.y || cell.y > sMaxTex.y) {
                                uv = clampSpriteUV((texPos + rayTex * tNext) / atlasRes, sMin, sSize);
                                hit = true;
                                break;
                            }

                            float nextDepth = 1.0 - texelFetch(normals, ivec2(cell), 0).a;
                            if (nextDepth <= tNext) {
                                // 隣接テクセルの垂直押し出し側面にヒット！
                                vec2 wallTex = clamp(
                                    texPos + rayTex * tNext + (stepX ? vec2(stepDir.x * 0.05, 0.0) : vec2(0.0, stepDir.y * 0.05)),
                                    cell + vec2(0.05),
                                    cell + vec2(0.95)
                                );
                                uv = clampSpriteUV(wallTex / atlasRes, sMin, sSize);
                                pomCavity = mix(0.84, 0.68, clamp(tNext, 0.0, 1.0));

                                float scaleUV = max(max(length(dUVdx), length(dUVdy)), 1e-9);
                                vec2 sUx = dUVdx / scaleUV;
                                vec2 sUy = dUVdy / scaleUV;
                                float uvDet = sUx.x * sUy.y - sUx.y * sUy.x;
                                if (abs(uvDet) > 1e-4) {
                                    float invUvDet = 1.0 / uvDet;
                                    vec3 worldU = safeNormalize((sPx * sUy.y - sPy * sUx.y) * invUvDet);
                                    vec3 worldV = safeNormalize((sPy * sUx.x - sPx * sUy.x) * invUvDet);
                                    vec3 rawWallN = stepX ? (-stepDir.x * worldU) : (-stepDir.y * worldV);
                                    pomHitWall = true;
                                    pomWallWorldN = safeNormalize(rawWallN + N * 0.15);
                                }
                                hit = true;
                                break;
                            }

                            tCurr = tNext;
                            cellDepth = nextDepth;
                        }

                        if (!hit) {
                            uv = clampSpriteUV((texPos + rayTex * min(tCurr, 1.0)) / atlasRes, sMin, sSize);
                        }
                    }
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

        if (pomHitWall) {
            finalNormal = safeNormalize(mix(finalNormal, pomWallWorldN, 0.82));
        }
        microAO *= pomCavity;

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

    // 3. Lava 専用テクスチャ主体の黒体発光・穏やか熱対流シェーダー & 鉱石/スカルク発光
    #ifdef ENABLE_PROCEDURAL_LAVA
        if (blockGroup == 1) {
            vec3 rawLava = texCol.rgb;
            bool isSide = (abs(N.y) < 0.5);
            float tLava = frameTimeCounter * 0.35;
            vec2 flowCoord = isSide
                ? vec2(((abs(N.x) > 0.5) ? worldPosOut.z : worldPosOut.x) * 1.10, worldPosOut.y * 0.55 + tLava * 1.10)
                : (worldPosOut.xz * 0.65 + vec2(tLava * 0.18, tLava * 0.13));

            // 元の溶岩テクスチャ自体の明暗から温度を抽出し、穏やかな対流脈動だけを重ねる
            float texHeat = clamp((rawLava.r * 0.45 + rawLava.g * 0.85 + rawLava.b * 0.35 - 0.22) * 1.45, 0.0, 1.0);
            float swell1 = lavaNoise2(flowCoord);
            float swell2 = lavaNoise2(flowCoord * 2.10 + vec2(3.7, tLava * (isSide ? 0.55 : 0.10)));
            float thermalWave = (swell1 * 0.65 + swell2 * 0.35) * 2.0 - 1.0;
            float heat = clamp(texHeat + thermalWave * 0.16, 0.0, 1.0);

            vec3 deepCrust  = vec3(0.24, 0.035, 0.012);
            vec3 moltenRed  = vec3(0.86, 0.16, 0.018);
            vec3 brightOrng = vec3(1.00, 0.48, 0.06);
            vec3 hotYellow  = vec3(1.00, 0.86, 0.38);

            vec3 graded = mix(deepCrust, moltenRed, smoothstep(0.05, 0.38, heat));
            graded = mix(graded, brightOrng, smoothstep(0.32, 0.72, heat));
            graded = mix(graded, hotYellow, smoothstep(0.68, 0.98, heat));

            texCol.rgb = mix(rawLava * mix(0.62, 1.22, heat), graded, 0.42);
            vec2 bumpW = vec2(swell1 - 0.5, swell2 - 0.5);
            finalNormal = safeNormalize(N + (T * bumpW.x + B * bumpW.y) * 0.12);
            smoothness = mix(0.22, 0.06, heat);
            microAO = 1.0;
            pbrEmissive = clamp(smoothstep(0.10, 0.96, heat), 0.18, 1.0);
        }
    #endif
    #ifdef ENABLE_GLOWING_ORES
        if (blockGroup == 2) {
            float maxC = max(texCol.r, max(texCol.g, texCol.b));
            float minC = min(texCol.r, min(texCol.g, texCol.b));
            float sat = (maxC > 0.001) ? ((maxC - minC) / maxC) : 0.0;
            // ネザーラックの地肌（暗〜中明度の赤茶色）を除外し、クォーツ結晶・レッドストーン・金は正しく抽出
            float netherrackMask = smoothstep(0.16, 0.28, texCol.r)
                                 * (1.0 - smoothstep(0.54, 0.66, texCol.r))
                                 * smoothstep(1.32, 1.72, texCol.r / max(texCol.g, 0.01))
                                 * (1.0 - smoothstep(0.08, 0.18, abs(texCol.g - texCol.b)));
            float colorMask = smoothstep(0.22, 0.44, sat) * smoothstep(0.20, 0.56, maxC) * (1.0 - netherrackMask);
            float metalMask = smoothstep(0.62, 0.84, maxC) * smoothstep(0.06, 0.18, sat) * 0.50;
            float quartzMask = smoothstep(0.62, 0.82, minC) * (1.0 - smoothstep(0.18, 0.32, sat)) * 0.65;
            float oreMask = max(colorMask, max(metalMask, quartzMask));
            pbrEmissive = max(pbrEmissive, clamp(oreMask * 0.20, 0.0, 0.26));
        }
    #endif
    #ifdef ENABLE_GLOWING_SCULK
        if (blockGroup == 3) {
            float cyanDiff = max(texCol.g, texCol.b) - texCol.r * 1.15;
            float sculkMask = smoothstep(0.05, 0.22, cyanDiff) * smoothstep(0.18, 0.48, max(texCol.g, texCol.b));
            float sculkPulse = 0.78 + 0.22 * sin(frameTimeCounter * 1.8 + worldPosOut.x * 0.6 + worldPosOut.z * 0.6);
            pbrEmissive = max(pbrEmissive, sculkMask * 0.58 * sculkPulse);
            smoothness = max(smoothness, sculkMask * 0.45);
        }
    #endif

    color = texCol;
    normalOut = vec4(finalNormal * 0.5 + 0.5, 1.0);
    float outFlag = (blockGroup == 1) ? 0.94 : ((matFlag > 0.30 && matFlag < 0.42) ? 0.5 : matFlag);
    dataOut = vec4(clamp(lmcoord, 0.0, 1.0), outFlag, 1.0);
    pbrOut = vec4(smoothness, f0Raw, microAO, pbrEmissive);
}