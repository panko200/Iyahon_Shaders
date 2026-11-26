#version 330 compatibility
#include "/settings.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex5;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;
uniform sampler3D voxelLightBTex;

uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;

uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float far;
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

void main() {
    vec3 col = texture(colortex0, texcoord).rgb;
    float depth = texture(depthtex0, texcoord).r;
    float depthSolid = texture(depthtex1, texcoord).r;
    vec4 meta5 = texture(colortex5, texcoord);

    bool isGlassThrough = (depth < depthSolid - 0.0001 && meta5.b > 0.5 && meta5.g > 0.05);
    float fogDepth = isGlassThrough ? depthSolid : depth;
    float fogWeight = isGlassThrough ? clamp(meta5.g, 0.0, 1.0) : 1.0;

    vec3 ndcPos = vec3(texcoord, fogDepth) * 2.0 - 1.0;
    vec4 viewPos4 = gbufferProjectionInverse * vec4(ndcPos, 1.0);
    vec3 viewPos = viewPos4.xyz / viewPos4.w;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    float dist = length(playerPos);
    vec3 worldDir = safeNormalize(playerPos);

    // 遠くのエンドの浮島を神秘的に包む深紫のボイド霧
    vec3 voidMistCol = vec3(0.035, 0.016, 0.078);
    float bhDot = max(dot(worldDir, BH_DIR), 0.0);
    voidMistCol += vec3(0.28, 0.14, 0.48) * pow(bhDot, 4.0) * 0.45;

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
            const int STEPS = 12;
            const float INV_S = 1.0 / 12.0;
            float ign = getIGN(gl_FragCoord.xy);
            vec3 drift = vec3(frameTimeCounter * 0.35, frameTimeCounter * 0.12, -frameTimeCounter * 0.25);
            vec3 camBlockFloor = floor(cameraPosition);

            vec3 inScatter = vec3(0.0);
            float transmittance = 1.0;

            for (int i = 0; i < STEPS; i++) {
                float u0 = (float(i) + ign) * INV_S;
                float u1 = (float(i + 1) + ign) * INV_S;
                float d0 = marchMax * mix(u0, u0 * u0, 0.55);
                float d1 = marchMax * mix(u1, u1 * u1, 0.55);
                float stepLen = max(d1 - d0, 0.05);
                float dMid = 0.5 * (d0 + d1);

                vec3 worldP = cameraPosition + worldDir * dMid;
                float n3 = valueNoise3D(worldP * 0.032 + drift);
                // 浮島の高度(Y=45〜75付近)にふんわりとボイド星霧が漂う！
                float islandBand = exp(-abs(worldP.y - 56.0) * 0.035);
                float sigma = 0.0032 * vfSetting * (0.25 + 0.95 * islandBand) * mix(0.4, 1.7, n3);

                vec3 voxelGlow = vec3(0.0);
                if (dMid < 31.0) {
                    #ifdef ENABLE_VOXEL_LIGHT
                        vec3 vPosF = worldP - camBlockFloor + vec3(32.0);
                        if (all(greaterThan(vPosF, vec3(1.0))) && all(lessThan(vPosF, vec3(63.0)))) {
                            vec3 vRGB = texture(voxelLightBTex, vPosF / 64.0).rgb;
                            voxelGlow = pow(max(vRGB, vec3(0.0)), vec3(2.4)) * (0.45 + 0.9 * n3) * smoothstep(0.6, 2.5, dMid) * 0.95;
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

    color = vec4(col, 1.0);

    #ifdef ENABLE_BLOOM
        float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
        float threshold = 0.78;
        float knee = 0.45;
        float soft = clamp(luma - threshold + knee, 0.0, 2.0 * knee);
        soft = (soft * soft) / (4.0 * knee + 0.0001);
        float contrib = max(soft, luma - threshold) / max(luma, 0.0001);
        vec3 bright = col * clamp(contrib, 0.0, 1.0);
        bright = min(bright, vec3(6.0));
        bloomOut = vec4(bright, 1.0);
    #else
        bloomOut = vec4(0.0);
    #endif
}