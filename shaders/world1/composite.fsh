#version 330 compatibility
#include "/settings.glsl"

const bool colortex4MipmapEnabled = true;

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D colortex2;
uniform sampler2D colortex4;
uniform sampler2D colortex5;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler2D depthtex2;
uniform sampler3D voxelLightBTex;

uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;

uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float far;
uniform float viewWidth;
uniform float viewHeight;
uniform int isEyeInWater;
uniform float blindness;
uniform float darknessFactor;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;

in vec2 texcoord;

/* RENDERTARGETS: 0,3 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 bloomOut;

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
    float iy = floor(p.y);
    float fy = fract(p.y);
    fy = fy * fy * (3.0 - 2.0 * fy);
    vec2 off0 = vec2(iy * 17.3, iy * 31.7);
    vec2 off1 = vec2((iy + 1.0) * 17.3, (iy + 1.0) * 31.7);
    return mix(valueNoise(p.xz + off0), valueNoise(p.xz + off1), fy);
}

vec3 computeSSGI(vec2 uv, vec3 viewPos, vec3 worldNormal, vec3 baseCol, float ign) {
    #if SSGI_STRENGTH == 0
        return vec3(0.0);
    #else
        vec3 dVx = dFdx(viewPos);
        vec3 dVy = dFdy(viewPos);
        float dist = length(viewPos);
        if (dist < 0.08 || dist > 64.0) return vec3(0.0);

        mat3 mv3 = mat3(gbufferModelView);
        vec3 viewNormal = safeNormalize(mv3 * worldNormal);
        vec3 ssgiN = viewNormal;
        float lenVx = length(dVx);
        float lenVy = length(dVy);
        if (lenVx > 1e-7 && lenVy > 1e-7 && max(lenVx, lenVy) < 0.12 + dist * 0.03) {
            vec3 rawGeomN = cross(dVx / lenVx, dVy / lenVy);
            float gLen = length(rawGeomN);
            if (gLen > 1e-5) {
                vec3 geomN = rawGeomN / gLen;
                if (dot(geomN, -viewPos) < 0.0) geomN = -geomN;
                if (dot(geomN, viewNormal) > 0.2) {
                    ssgiN = safeNormalize(mix(geomN, viewNormal, 0.25));
                }
            }
        }

        float ssgiStrength = 0.62;
        #if SSGI_STRENGTH == 1
            ssgiStrength = 0.32;
        #elif SSGI_STRENGTH == 3
            ssgiStrength = 1.00;
        #endif

        float invProjX = 1.0 / gbufferProjection[0][0];
        float invProjY = 1.0 / gbufferProjection[1][1];
        float proj20 = gbufferProjection[2][0];
        float proj21 = gbufferProjection[2][1];
        float proj22 = gbufferProjection[2][2];
        float proj32 = gbufferProjection[3][2];

        float distFade = smoothstep(0.12, 0.55, dist) * (1.0 - smoothstep(42.0, 64.0, dist));
        float aspect = viewWidth / max(viewHeight, 1.0);
        float maxRadiusUV = clamp(0.24 / (1.0 + dist * 0.035), 0.055, 0.24);

        vec3 giSum = vec3(0.0);
        float wSum = 0.0;
        #if SSGI_STRENGTH == 3
            const int GI_TAPS = 12;
        #else
            const int GI_TAPS = 8;
        #endif
        float startAng = ign * 6.2831853;

        for (int i = 0; i < GI_TAPS; i++) {
            float fi = (float(i) + 0.5) / float(GI_TAPS);
            float r = mix(sqrt(fi), fi * fi, 0.35) * maxRadiusUV;
            float ang = startAng + float(i) * 2.3999632;
            vec2 off = vec2(cos(ang) / aspect, sin(ang)) * r;
            vec2 sUV = uv + off;
            if (sUV.x < 0.01 || sUV.x > 0.99 || sUV.y < 0.01 || sUV.y > 0.99) continue;

            float sd = texture(depthtex1, sUV).r;
            if (sd >= 0.9999) continue;

            float ndcZ = sd * 2.0 - 1.0;
            float denomZ = ndcZ + proj22;
            if (abs(denomZ) < 1e-5) continue;
            float sz = -proj32 / denomZ;
            vec2 sNdcXY = sUV * 2.0 - 1.0;
            vec3 sView = vec3(-(sNdcXY.x + proj20) * invProjX * sz, -(sNdcXY.y + proj21) * invProjY * sz, sz);
            vec3 diff = sView - viewPos;
            float dLen = length(diff);
            if (dLen < 0.15 || dLen > 14.0) continue;

            vec3 dir = diff / dLen;
            float nd = dot(ssgiN, dir);
            if (nd < -0.25) continue;
            float recvCos = clamp((nd + 0.25) / 1.25, 0.0, 1.0);

            vec3 sNorm = safeNormalize(mv3 * (texture(colortex1, sUV).rgb * 2.0 - 1.0));
            float emitCos = clamp(dot(sNorm, -dir) * 0.70 + 0.35, 0.05, 1.0);

            float mip = clamp(log2(max(r * viewHeight * 0.65, 1.0)), 4.2, 6.8);
            vec3 sRad = textureLod(colortex4, sUV, mip).rgb;
            if (any(isnan(sRad)) || any(isinf(sRad))) continue;
            sRad = clamp(sRad, vec3(0.0), vec3(4.5));
            float sLuma = max(dot(sRad, vec3(0.2126, 0.7152, 0.0722)), 0.0);
            sRad = max(mix(vec3(sLuma), sRad, 1.20), vec3(0.0)) / (1.0 + sLuma * 1.15);

            float nearRamp = smoothstep(0.35, 1.25, dLen);
            float falloff = nearRamp * (1.0 - smoothstep(2.0, 14.0, dLen)) / (1.0 + dLen * dLen * 0.06);
            float w = recvCos * emitCos * falloff;
            giSum += sRad * w;
            wSum += w;
        }

        if (wSum < 0.001) return vec3(0.0);
        #if GI_TAPS >= 12
            float wFloor = 1.05;
        #else
            float wFloor = 0.72;
        #endif
        vec3 indirect = giSum / max(wSum, wFloor);
        float baseLuma = dot(baseCol, vec3(0.2126, 0.7152, 0.0722));
        vec3 surfHue = mix(vec3(1.0), clamp(baseCol / max(baseLuma, 0.015), vec3(0.35), vec3(1.60)), 0.60);
        vec3 giOut = indirect * surfHue * 0.78 * ssgiStrength * distFade;
        if (any(isnan(giOut)) || any(isinf(giOut))) return vec3(0.0);
        return max(giOut, vec3(0.0));
    #endif
}

void main() {
    vec3 col = texture(colortex0, texcoord).rgb;
    float depth = texture(depthtex0, texcoord).r;
    float depthSolid = texture(depthtex1, texcoord).r;
    float depthNoHand = texture(depthtex2, texcoord).r;
    bool isHand = (depthSolid < depthNoHand - 0.0001);
    vec4 meta5 = texture(colortex5, texcoord);

    bool isGlassThrough = (!isHand && depth < depthSolid - 0.0001 && meta5.b > 0.5 && meta5.g > 0.05);
    float fogDepth = isGlassThrough ? depthSolid : depth;
    float fogWeight = isGlassThrough ? clamp(meta5.g, 0.0, 1.0) : 1.0;

    vec3 ndcPos = vec3(texcoord, fogDepth) * 2.0 - 1.0;
    vec4 viewPos4 = gbufferProjectionInverse * vec4(ndcPos, 1.0);
    vec3 viewPos = viewPos4.xyz / viewPos4.w;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    float dist = length(playerPos);
    vec3 worldDir = safeNormalize(playerPos);
    float ign = getIGN(gl_FragCoord.xy);

    #if SSGI_STRENGTH > 0
        if (!isHand && isEyeInWater == 0 && depth < 1.0 && abs(depth - depthSolid) < 0.0001 && dist < 64.0 && texture(colortex2, texcoord).b < 0.88) {
            vec3 ssgiWorldN = safeNormalize(texture(colortex1, texcoord).rgb * 2.0 - 1.0);
            col += computeSSGI(texcoord, viewPos, ssgiWorldN, col, ign);
        }
    #endif

    // 遠くのエンドの浮島を神秘的に包む深紫のボイド霧
    vec3 voidMistCol = vec3(0.035, 0.016, 0.078);
    float bhDot = max(dot(worldDir, BH_DIR), 0.0);
    voidMistCol += vec3(0.28, 0.14, 0.48) * pow(bhDot, 4.0) * 0.45;

    if (isEyeInWater == 2) {
        float lavaWave = 0.88 + 0.12 * sin(frameTimeCounter * 3.2 + worldDir.y * 5.0 + worldDir.x * 3.5);
        vec3 lavaFogCol = vec3(0.95, 0.22, 0.025) * lavaWave;
        if (isHand) {
            col = mix(col, vec3(0.95, 0.24, 0.03), 0.24);
        } else {
            float lavaFog = (depth >= 1.0) ? 0.98 : clamp(1.0 - exp(-dist * 0.78), 0.0, 0.98);
            col = mix(col, lavaFogCol, lavaFog);
        }
    } else if (isEyeInWater == 3) {
        vec3 snowFogCol = vec3(0.55, 0.70, 0.86);
        if (isHand) {
            col = mix(col, snowFogCol, 0.22);
        } else {
            float snowFog = (depth >= 1.0) ? 0.97 : clamp(1.0 - exp(-dist * 0.72), 0.0, 0.97);
            col = mix(col, snowFogCol, snowFog);
        }
    } else if (isEyeInWater == 1) {
        vec3 uwCol = vec3(0.018, 0.17, 0.28);
        if (isHand) {
            col = mix(col, uwCol, 0.16);
        } else {
            float uwFog = (depth >= 1.0) ? 0.90 : clamp(1.0 - exp(-dist * 0.05), 0.0, 0.90);
            col = mix(col, uwCol, uwFog);
        }
    } else if (!isHand) {
        if (fogDepth < 1.0) {
            float fogStart = max(far * 0.45, 32.0);
            float fogFactor = smoothstep(fogStart, max(far * 1.05, fogStart + 20.0), dist);
            col = mix(col, voidMistCol, pow(fogFactor, 1.35) * 0.85 * fogWeight);
        }

        // 浮島の周囲を漂う幻想的な3Dボイド星霧＆エンドロッド・手持ち光源の散乱！
        #if VOLUMETRIC_FOG > 0
            float vfSetting = 1.0;
            #if VOLUMETRIC_FOG == 1
                vfSetting = 0.55;
            #elif VOLUMETRIC_FOG == 3
                vfSetting = 1.90;
            #endif

            float marchMax = (fogDepth >= 1.0) ? 110.0 : min(dist, 110.0);
            if (marchMax > 1.5) {
                #if VOLUMETRIC_FOG == 1
                    const int STEPS = 10;
                #elif VOLUMETRIC_FOG == 3
                    const int STEPS = 16;
                #else
                    const int STEPS = 12;
                #endif
                const float INV_S = 1.0 / float(STEPS);
                vec3 drift = vec3(frameTimeCounter * 0.35, frameTimeCounter * 0.12, -frameTimeCounter * 0.25);

                vec3 inScatter = vec3(0.0);
                float transmittance = 1.0;

                for (int i = 0; i < STEPS; i++) {
                    float u0 = (float(i) + ign) * INV_S;
                    if (u0 >= 1.0) break;
                    float u1 = min((float(i + 1) + ign) * INV_S, 1.0);
                    float d0 = marchMax * mix(u0, u0 * u0, 0.55);
                    float d1 = marchMax * mix(u1, u1 * u1, 0.55);
                    float stepLen = d1 - d0;
                    if (stepLen <= 0.001) break;
                    float dMid = 0.5 * (d0 + d1);

                    vec3 worldP = cameraPosition + worldDir * dMid;
                    float n3 = valueNoise3D(worldP * 0.032 + drift);
                    // 浮島の高度(Y=45〜75付近)にふんわりとボイド星霧が漂う！
                    float islandBand = exp(-abs(worldP.y - 56.0) * 0.035);
                    float sigma = 0.0032 * vfSetting * (0.25 + 0.95 * islandBand) * mix(0.4, 1.7, n3);

                    vec3 voxelGlow = vec3(0.0);
                    if (dMid < getVoxelMaxRangeBlocks()) {
                        #ifdef ENABLE_VOXEL_LIGHT
                            vec3 vPos = worldToVoxelPosF(worldP, cameraPosition);
                            if (all(greaterThan(vPos, vec3(1.0))) && all(lessThan(vPos, vec3(VOXEL_SIZE_F - 1.0)))) {
                                vec3 vRGB = texture(voxelLightBTex, vPos / VOXEL_SIZE_F).rgb;
                                voxelGlow = pow(max(vRGB, vec3(0.0)), vec3(2.0)) * (0.45 + 0.9 * n3) * smoothstep(0.6, 2.5, dMid) * 0.80;
                            }
                        #endif
                        if (dMid < 12.0) {
                            voxelGlow += computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, dMid, 0.16) * (0.35 + 0.5 * n3) * smoothstep(0.5, 1.8, dMid);
                        }
                    }

                    float ext = sigma * stepLen;
                    float stepTrans = exp(-ext);
                    inScatter += transmittance * (voidMistCol * (1.0 - stepTrans) + voxelGlow * (0.009 * vfSetting * stepLen));
                    transmittance *= stepTrans;
                    if (transmittance < 0.08) break;
                }

                if (fogDepth >= 1.0) {
                    float spaceKeep = smoothstep(0.08, 0.35, abs(worldDir.y));
                    transmittance = mix(transmittance, 1.0, spaceKeep * 0.78);
                }

                vec3 fogged = col * transmittance + min(inScatter, vec3(1.8));
                col = mix(col, fogged, fogWeight);
            }
        #endif

        // ブラックホールの柔らかいボイドグレア
        if (fogDepth >= 0.9999) {
            col += vec3(0.42, 0.22, 0.78) * pow(bhDot, 18.0) * 0.32 * fogWeight;
        }
    }

    if (blindness > 0.001) {
        if (isHand) {
            col *= mix(1.0, 0.55, blindness);
        } else {
            float blindFog = (depth >= 1.0) ? blindness : (smoothstep(2.4, 9.5, dist) * blindness);
            float srcLuma = dot(col, vec3(0.2126, 0.7152, 0.0722));
            float brightKeep = smoothstep(0.85, 2.6, srcLuma) * (1.0 - smoothstep(8.0, 26.0, dist)) * 0.42;
            col *= clamp(1.0 - blindFog * (1.0 - brightKeep), 0.0, 1.0);
        }
    }
    if (darknessFactor > 0.001) {
        if (isHand) {
            col *= mix(1.0, 0.65, darknessFactor);
        } else {
            float darkFog = (depth >= 1.0) ? (darknessFactor * 0.96) : (smoothstep(3.5, 16.0, dist) * darknessFactor * 0.96);
            col = mix(col, vec3(0.002, 0.003, 0.006), darkFog);
        }
    }

    if (any(isnan(col)) || any(isinf(col))) col = vec3(0.0);
    col = max(col, vec3(0.0));
    color = vec4(col, 1.0);

    #ifdef ENABLE_BLOOM
        float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
        float threshold = 0.78;
        float knee = 0.45;
        float soft = clamp(luma - threshold + knee, 0.0, 2.0 * knee);
        soft = (soft * soft) / (4.0 * knee + 0.0001);
        float contrib = max(soft, luma - threshold) / max(luma, 0.0001);
        vec3 bright = col * clamp(contrib, 0.0, 1.0);
        float statusBloomAtten = clamp(1.0 - max(blindness * 0.45, darknessFactor * 0.65), 0.0, 1.0)
                               * (isEyeInWater == 3 ? 0.15 : (isEyeInWater == 2 ? 0.35 : 1.0));
        bright = min(bright * statusBloomAtten, vec3(6.0));
        bloomOut = vec4(bright, 1.0);
    #else
        bloomOut = vec4(0.0);
    #endif
}