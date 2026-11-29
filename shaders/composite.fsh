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
uniform sampler2D shadowtex0;
uniform sampler2D shadowtex1;
uniform sampler2D shadowcolor0;
uniform sampler3D voxelLightBTex;

uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowProjection;

uniform vec3 cameraPosition;
uniform vec3 shadowLightPosition;
uniform vec3 sunPosition;
uniform vec3 skyColor;
uniform vec3 fogColor;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float wetness;
uniform float thunderStrength;
uniform vec4 lightningBoltPosition;
uniform float far;
uniform float viewWidth;
uniform float viewHeight;
uniform int isEyeInWater;
uniform float blindness;
uniform float darknessFactor;
uniform ivec2 eyeBrightnessSmooth;
uniform int heldItemId;
uniform int heldItemId2;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
uniform int biome;

in vec2 texcoord;

/* RENDERTARGETS: 0,3 */
layout(location = 0) out vec4 color;
layout(location = 1) out vec4 bloomOut;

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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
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

float getFogCloudShadow(vec3 wPos, vec3 lightDir, float rain, float thunder) {
    #if CLOUD_LAYERS == 0 || CLOUD_SHADOW_STRENGTH == 0
        return 1.0;
    #else
        if (lightDir.y < 0.08 || wPos.y > 240.0) return 1.0;
        float t = max(0.0, (208.0 - wPos.y) / max(lightDir.y, 0.16));
        vec3 hitPos = wPos + lightDir * t;
        vec2 wind = vec2(frameTimeCounter * 2.5, frameTimeCounter * 0.9);
        float n = valueNoise((hitPos.xz + wind) * 0.0024);
        float cov = mix(mix(0.47, 0.25, rain), 0.08, thunder);
        float cMask = smoothstep(cov - 0.04, cov + 0.18, n);
        return mix(1.0, 0.20, cMask * smoothstep(0.08, 0.20, lightDir.y));
    #endif
}

float getSharpBoltFlicker(float t) {
    float f = fract(sin(floor(t * 36.0) * 127.1) * 43758.5453);
    return step(0.40, f) * 0.85 + 0.15;
}

// gbuffers_skybasic.fsh と1文字も違わず完全一致する大気フォグ色（チャンク端＆水平線の境目ゼロ！）
vec3 computeMatchingSkyFogLin(vec3 worldDir, vec3 sunDir) {
    float sunHeight = sunDir.y;
    float dayFactor = smoothstep(-0.12, 0.22, sunHeight);
    float sunsetFactor = clamp(1.0 - abs(sunHeight - 0.04) / 0.24, 0.0, 1.0) * (1.0 - rainStrength * 0.85);

    float up = clamp(worldDir.y, 0.0, 1.0);
    float horizonFactor = pow(1.0 - up, 3.2);
    float midFactor = pow(1.0 - up, 1.35);

    vec3 daySky = mix(mix(vec3(0.11, 0.38, 0.88), vec3(0.32, 0.61, 0.94), midFactor), vec3(0.58, 0.78, 0.96), horizonFactor);
    vec3 sunsetSky = mix(mix(vec3(0.15, 0.21, 0.52), vec3(0.76, 0.36, 0.42), midFactor), vec3(1.00, 0.52, 0.22), horizonFactor);
    vec3 nightSky = mix(vec3(0.015, 0.025, 0.065), vec3(0.05, 0.08, 0.16), horizonFactor);

    vec3 finalSky = mix(nightSky, mix(daySky, sunsetSky, sunsetFactor), dayFactor);
    finalSky = mix(finalSky, mix(skyColor, fogColor, horizonFactor), 0.16);

    vec3 rainSky = mix(vec3(0.22, 0.26, 0.33), vec3(0.38, 0.43, 0.50), horizonFactor) * (0.22 + 0.78 * dayFactor);
    vec3 thunderSky = mix(vec3(0.06, 0.075, 0.105), vec3(0.14, 0.16, 0.20), horizonFactor) * (0.30 + 0.70 * dayFactor);
    finalSky = mix(finalSky, rainSky, rainStrength * 0.86);
    finalSky = mix(finalSky, thunderSky, thunderStrength * 0.92);

    if (lightningBoltPosition.w > 0.5) {
        float flick = getSharpBoltFlicker(frameTimeCounter);
        vec3 boltDir = normalize(lightningBoltPosition.xyz + vec3(0.0, 20.0, 0.0));
        float dirGlow = 0.45 + 0.55 * pow(max(dot(worldDir, boltDir), 0.0), 2.0);
        finalSky += vec3(0.16, 0.22, 0.34) * dirGlow * flick;
    }

    float sunDot = max(dot(worldDir, sunDir), 0.0);
    float weatherClear = clamp(1.0 - rainStrength * 0.88 - thunderStrength * 0.5, 0.0, 1.0);
    float sunAbove = smoothstep(-0.12, 0.15, sunHeight) * weatherClear;
    vec3 mieSunset = vec3(1.0, 0.40, 0.12) * pow(sunDot, 3.0) * (0.35 + 0.65 * horizonFactor) * sunsetFactor * weatherClear * 0.85;
    vec3 mieDay = vec3(1.0, 0.90, 0.72) * pow(sunDot, 16.0) * sunAbove * 0.35;
    finalSky += mieSunset + mieDay;

    float belowDepth = smoothstep(0.0, 0.65, max(-worldDir.y, 0.0));
    finalSky *= mix(vec3(1.0), vec3(0.68, 0.76, 0.88), belowDepth);

    return pow(clamp(finalSky, 0.0, 1.0), vec3(2.2));
}

vec3 computePuddleRipples(vec2 xz, float t, float strength, float thunder) {
    if (strength < 0.02) return vec3(0.0);
    vec2 grad = vec2(0.0);
    float thinRingSum = 0.0;
    float duty = mix(0.46, 0.62, thunder);

    for (int layer = 0; layer < 2; layer++) {
        vec2 p = xz * (layer == 0 ? 1.15 : 1.95) + vec2(float(layer) * 19.3);
        vec2 cell = floor(p);
        vec2 f = fract(p);

        vec2 cellRnd = hash22(cell + float(layer) * 47.1);
        float speed = 0.85 + cellRnd.x * 0.45 + thunder * 0.25;
        float timeVal = t * speed + cellRnd.y * 10.0;
        float cycleId = floor(timeVal);
        float cycle = fract(timeVal);

        if (cycle < duty) {
            float phase = cycle / duty;
            vec2 dropRnd = hash22(cell + vec2(cycleId * 13.7, float(layer) * 31.1));
            vec2 center = 0.22 + 0.56 * dropRnd;
            vec2 diff = f - center;
            float dist = length(diff);

            float radius = phase * 0.44;
            float ring = dist - radius;
            float fade = (1.0 - phase) * (1.0 - phase) * smoothstep(0.0, 0.08, phase);

            float slopeEnv = exp(-ring * ring * 380.0) * fade;
            float waveSlope = -sin(ring * 52.0) * slopeEnv;

            if (dist > 0.001) {
                grad += (diff / dist) * waveSlope * (layer == 0 ? 0.22 : 0.14);
            }
            float thinRing = exp(-ring * ring * 1250.0) * fade;
            thinRingSum += thinRing * (layer == 0 ? 0.85 : 0.55);
        }
    }
    return vec3(grad * strength, thinRingSum * strength);
}

vec4 traceSurfaceSSR(vec3 viewPos, vec3 viewNormal) {
    vec3 viewDir = normalize(viewPos);
    vec3 reflDir = reflect(viewDir, viewNormal);
    if (reflDir.z > 0.25) return vec4(0.0);

    vec3 rayPos = viewPos + viewNormal * 0.06;
    vec3 prevPos = rayPos;
    float stepSize = 0.52;

    for (int i = 0; i < 14; i++) {
        prevPos = rayPos;
        rayPos += reflDir * stepSize;
        stepSize *= 1.28;

        vec4 proj = gbufferProjection * vec4(rayPos, 1.0);
        if (proj.w <= 0.0) break;
        vec3 ndc = proj.xyz / proj.w;
        vec2 uv = ndc.xy * 0.5 + 0.5;
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) break;

        float sceneDepth = texture(depthtex0, uv).r;
        if (sceneDepth >= 0.999) continue;
        float rayDepth = ndc.z * 0.5 + 0.5;

        if (rayDepth > sceneDepth && rayDepth < 0.999) {
            vec3 lo = prevPos;
            vec3 hi = rayPos;
            vec2 hitUV = uv;
            float hitDepth = sceneDepth;
            for (int r = 0; r < 2; r++) {
                vec3 mid = (lo + hi) * 0.5;
                vec4 mp = gbufferProjection * vec4(mid, 1.0);
                vec3 mndc = mp.xyz / mp.w;
                vec2 muv = mndc.xy * 0.5 + 0.5;
                float md = texture(depthtex0, clamp(muv, 0.0, 1.0)).r;
                if (md < 0.999 && mndc.z * 0.5 + 0.5 > md) {
                    hi = mid;
                    hitUV = muv;
                    hitDepth = md;
                } else {
                    lo = mid;
                }
            }

            if (hitDepth >= 0.999) continue;
            vec4 sView = gbufferProjectionInverse * vec4(vec3(hitUV, hitDepth) * 2.0 - 1.0, 1.0);
            float actualZ = sView.z / sView.w;
            float thickness = max(1.1, stepSize * 1.65);

            if (actualZ - hi.z < thickness && actualZ - hi.z > -0.35) {
                vec2 edge = smoothstep(0.0, 0.14, hitUV) * (1.0 - smoothstep(0.86, 1.0, hitUV));
                float edgeFade = edge.x * edge.y;
                vec3 reflCol = texture(colortex0, clamp(hitUV, 0.0, 1.0)).rgb;
                return vec4(reflCol, edgeFade);
            }
        }
    }
    return vec4(0.0);
}

vec3 distortShadowClipPos(vec3 clipPos) {
    float dist = length(clipPos.xy);
    float distortFactor = dist * 0.85 + 0.15;
    clipPos.xy /= distortFactor;
    clipPos.z *= 0.5;
    return clipPos;
}

vec3 sampleColoredShadowClip(vec3 rawClip) {
    vec3 clipPos = distortShadowClipPos(rawClip);
    vec3 sc = clipPos * 0.5 + 0.5;
    if (sc.x < 0.0 || sc.x > 1.0 || sc.y < 0.0 || sc.y > 1.0 || sc.z < 0.0 || sc.z > 1.0) {
        return vec3(0.0);
    }
    float d0 = texture(shadowtex0, sc.xy).r;
    if (sc.z <= d0) {
        return vec3(1.0);
    }
    float d1 = texture(shadowtex1, sc.xy).r;
    if (sc.z <= d1) {
        vec4 sc0 = texture(shadowcolor0, sc.xy);
        if (sc0.a > 0.05 && sc0.a < 0.95) {
            vec3 glassLin = pow(max(sc0.rgb, vec3(0.0)), vec3(1.8)) * 1.55;
            return mix(vec3(1.0), glassLin, clamp(sc0.a * 1.6, 0.5, 0.96));
        }
    }
    return vec3(0.0);
}

vec3 sampleColoredShadowPoint(vec3 playerPos) {
    vec4 shadowClipPos = shadowProjection * (shadowModelView * vec4(playerPos, 1.0));
    return sampleColoredShadowClip(shadowClipPos.xyz);
}

float hgPhase(float cosTheta, float g) {
    float g2 = g * g;
    return (1.0 - g2) / (4.0 * 3.14159 * pow(max(1.0 + g2 - 2.0 * g * cosTheta, 0.04), 1.5));
}

float causticsCell(vec2 p, float t) {
    vec2 n = floor(p);
    vec2 f = fract(p);
    float d1 = 2.0;
    float d2 = 2.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 g = vec2(float(x), float(y));
            vec2 o = hash22(n + g);
            o = 0.5 + 0.40 * sin(t * 1.15 + 6.2831 * o);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < d1) {
                d2 = d1;
                d1 = d;
            } else if (d < d2) {
                d2 = d;
            }
        }
    }
    float edge = sqrt(d2) - sqrt(d1);
    return exp(-edge * 11.5);
}

vec3 computePrismCaustics(vec2 xz, float t) {
    vec2 p1 = xz * 0.82 + vec2(t * 0.14, t * 0.09);
    vec2 p2 = mat2(0.8, -0.6, 0.6, 0.8) * xz * 1.18 - vec2(t * 0.16, -t * 0.10);
    float c1 = causticsCell(p1, t);
    float c2 = causticsCell(p2, t * 1.15 + 1.7);
    vec3 prism = vec3(
        c1 * 0.72 + c2 * 0.36,
        (c1 + c2) * 0.56,
        c1 * 0.36 + c2 * 0.72
    );
    return pow(clamp(prism, 0.0, 1.2), vec3(1.5)) * 0.55;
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

    vec3 ndcPos = vec3(texcoord, depth) * 2.0 - 1.0;
    vec4 viewPos4 = gbufferProjectionInverse * vec4(ndcPos, 1.0);
    vec3 viewPos = viewPos4.xyz / viewPos4.w;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    float dist = length(playerPos);
    vec3 worldDir = safeNormalize(playerPos);

    bool isGlassThrough = (!isHand && isEyeInWater == 0 && depth < depthSolid - 0.0001 && meta5.b > 0.5 && meta5.g > 0.05);
    float fogDepth = isGlassThrough ? depthSolid : depth;
    vec3 fogPlayerPos = playerPos;
    float fogDist = dist;
    float fogApplyWeight = isGlassThrough ? clamp(meta5.g, 0.0, 1.0) : 1.0;
    if (isGlassThrough) {
        vec4 solidView4 = gbufferProjectionInverse * vec4(vec3(texcoord, depthSolid) * 2.0 - 1.0, 1.0);
        vec3 solidView = solidView4.xyz / solidView4.w;
        vec3 solidPlayerPos = (gbufferModelViewInverse * vec4(solidView, 1.0)).xyz;
        fogPlayerPos = solidPlayerPos;
        fogDist = length(solidPlayerPos);
    }

    vec3 sunDir = safeNormalize(mat3(gbufferModelViewInverse) * sunPosition);
    vec3 lightDir = safeNormalize(mat3(gbufferModelViewInverse) * shadowLightPosition);
    float sunHeight = sunDir.y;
    float dayFactor = smoothstep(-0.08, 0.24, sunHeight);
    float sunsetFactor = clamp(1.0 - abs(sunHeight - 0.05) / 0.24, 0.0, 1.0);
    float sunHorizonFade  = smoothstep(0.018, 0.14, sunHeight)  * smoothstep(0.018, 0.075, lightDir.y) * step(0.0, dot(lightDir, sunDir));
    float moonHorizonFade = smoothstep(0.018, 0.14, -sunHeight) * smoothstep(0.018, 0.075, lightDir.y) * step(0.0, -dot(lightDir, sunDir));
    float weatherAtten = clamp(1.0 - rainStrength * 0.76 - thunderStrength * 0.35, 0.02, 1.0);

    vec3 dayRayCol = vec3(1.0, 0.92, 0.76);
    vec3 sunsetRayCol = vec3(1.0, 0.45, 0.15);
    vec3 nightRayCol = vec3(0.28, 0.46, 0.88) * 0.35;
    vec3 rayColor = (mix(dayRayCol, sunsetRayCol, sunsetFactor) * sunHorizonFade + nightRayCol * moonHorizonFade) * weatherAtten;

    bool isNether = (fogColor.r > fogColor.b * 1.8 + 0.08 && fogColor.g < 0.16);
    float playerOutdoor = isNether ? 1.0 : smoothstep(14.0, 165.0, float(eyeBrightnessSmooth.y));

    bool isSolidSurface = (!isHand && isEyeInWater == 0 && depth < 1.0 && abs(depth - depthSolid) < 0.0001 && dist < 40.0);
    bool didPuddleSSR = false;
    float ign = getIGN(gl_FragCoord.xy);

    #if SSGI_STRENGTH > 0
        if (!isHand && isEyeInWater == 0 && depth < 1.0 && abs(depth - depthSolid) < 0.0001 && dist < 64.0 && texture(colortex2, texcoord).b < 0.88) {
            vec3 ssgiWorldN = safeNormalize(texture(colortex1, texcoord).rgb * 2.0 - 1.0);
            col += computeSSGI(texcoord, viewPos, ssgiWorldN, col, ign);
        }
    #endif

    #ifdef ENABLE_PUDDLES
        float puddle = texture(colortex4, texcoord).a;
        if (isSolidSurface && puddle > 0.02) {
            didPuddleSSR = true;
            vec3 wPos = playerPos + cameraPosition;
            float distFade = 1.0 - smoothstep(22.0, 40.0, dist);
            float rippleFade = 1.0 - smoothstep(10.0, 24.0, dist);

            vec3 rip = computePuddleRipples(wPos.xz, frameTimeCounter, rainStrength * rippleFade * smoothstep(0.15, 0.55, puddle), thunderStrength);
            vec3 puddleWorldN = normalize(vec3(-rip.x, 1.0, -rip.y));
            vec3 puddleViewN = safeNormalize(mat3(gbufferModelView) * puddleWorldN);

            vec3 linSky = pow(max(skyColor, vec3(0.0)), vec3(2.2));
            vec3 linFogBg = pow(max(fogColor, vec3(0.0)), vec3(2.2));
            vec3 fallbackRefl = mix(linSky, linFogBg, 0.55) * (0.28 + 0.72 * dayFactor);
            fallbackRefl = max(fallbackRefl, vec3(0.028, 0.042, 0.072));
            fallbackRefl = mix(fallbackRefl, vec3(0.032, 0.042, 0.068) * (0.55 + 0.45 * dayFactor), thunderStrength * 0.75);

            vec4 ssr = traceSurfaceSSR(viewPos, puddleViewN);
            vec3 reflCol = mix(fallbackRefl, ssr.rgb, ssr.a * 0.92);

            vec3 viewDirW = safeNormalize(-playerPos);
            float fresnel = clamp(0.18 + 0.82 * pow(1.0 - clamp(dot(viewDirW, puddleWorldN), 0.0, 1.0), 3.2), 0.0, 1.0);

            vec2 lm = texture(colortex2, texcoord).rg;
            vec3 ringGlow = vec3(0.07, 0.10, 0.16) * (0.45 + 0.55 * dayFactor)
                          + vec3(1.0, 0.58, 0.24) * pow(lm.x, 2.0) * 0.45
                          + computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, dist, 0.28);

            if (lightningBoltPosition.w > 0.5) {
                float flick = getSharpBoltFlicker(frameTimeCounter);
                ringGlow += vec3(0.45, 0.62, 0.88) * 0.30 * flick;
                reflCol += vec3(0.10, 0.14, 0.24) * flick;
            }

            float blend = puddle * fresnel * distFade * 0.88;
            col = mix(col, reflCol, blend) + ringGlow * rip.z * puddle * distFade * 0.12;
        }
    #endif

    #if PBR_FORMAT > 0
        if (isSolidSurface && !didPuddleSSR && dist > 0.5) {
            float smoothVal = meta5.r;
            bool isMetal = (meta5.g >= 229.5 / 255.0);
            if (smoothVal > 0.64) {
                float reflStrength = smoothstep(0.64, 0.96, smoothVal) * (1.0 - smoothstep(22.0, 40.0, dist));
                vec3 wNormal = safeNormalize(texture(colortex1, texcoord).rgb * 2.0 - 1.0);
                vec3 vNormal = safeNormalize(mat3(gbufferModelView) * wNormal);
                vec4 ssr = traceSurfaceSSR(viewPos, vNormal);
                if (ssr.a > 0.01) {
                    vec3 viewDirW = safeNormalize(-playerPos);
                    float f0 = isMetal ? 0.55 : clamp(meta5.g, 0.04, 0.16);
                    float fresnel = clamp(f0 + (1.0 - f0) * pow(1.0 - clamp(dot(viewDirW, wNormal), 0.0, 1.0), 4.5), 0.0, 0.82);
                    float mixAmt = reflStrength * fresnel * ssr.a * (isMetal ? 0.65 : 0.42);
                    col = mix(col, ssr.rgb, mixAmt);
                }
            }
        }
    #endif

    vec3 caveDarkFog = vec3(0.008, 0.012, 0.022);
    #if CAVE_DARKNESS == 0
        caveDarkFog = vec3(0.016, 0.022, 0.036);
    #elif CAVE_DARKNESS == 2
        caveDarkFog = vec3(0.003, 0.005, 0.010);
    #endif

    // 背景の空(gbuffers_skybasic.fsh)と100%完全一致する遠景フォグ色！
    vec3 linFog = isNether ? pow(max(fogColor, vec3(0.0)), vec3(2.2)) : computeMatchingSkyFogLin(worldDir, sunDir);
    if (!isNether) {
        linFog = mix(caveDarkFog, linFog, playerOutdoor);
    }

    float sunDot = max(dot(worldDir, sunDir), 0.0);

    if (isEyeInWater == 1) {
        vec3 uwColor = vec3(0.018, 0.17, 0.28) * (0.28 + 0.72 * dayFactor);
        if (isHand) {
            col = mix(col, uwColor, 0.16);
            col *= vec3(0.86, 0.98, 1.03);
        } else {
            if (depth < 1.0 && abs(depth - depthSolid) < 0.0001 && dist < 34.0) {
                vec3 wPos = playerPos + cameraPosition;
                vec3 lit = sampleColoredShadowPoint(playerPos + vec3(0.0, 0.15, 0.0));
                vec3 caustics = computePrismCaustics(wPos.xz, frameTimeCounter);
                float cFade = exp(-dist * 0.085) * (1.0 - smoothstep(20.0, 34.0, dist));
                col += rayColor * caustics * lit * cFade * 0.22;
            }
            float uwFog = (depth >= 1.0) ? 0.90 : clamp(1.0 - exp(-dist * 0.045), 0.0, 0.90);
            col = mix(col, uwColor, uwFog);
            col *= vec3(0.76, 0.97, 1.05);
        }
    } else if (isEyeInWater == 2) {
        float lavaWave = 0.88 + 0.12 * sin(frameTimeCounter * 3.2 + worldDir.y * 5.0 + worldDir.x * 3.5);
        vec3 lavaFogCol = vec3(0.95, 0.22, 0.025) * lavaWave;
        if (isHand) {
            col = mix(col, vec3(0.95, 0.24, 0.03), 0.24);
        } else {
            float lavaFog = (depth >= 1.0) ? 0.98 : clamp(1.0 - exp(-dist * 0.78), 0.0, 0.98);
            col = mix(col, lavaFogCol, lavaFog);
        }
    } else if (isEyeInWater == 3) {
        vec3 snowFogCol = vec3(0.76, 0.86, 0.96) * (0.28 + 0.72 * dayFactor);
        if (isHand) {
            col = mix(col, snowFogCol, 0.22);
        } else {
            float snowFog = (depth >= 1.0) ? 0.97 : clamp(1.0 - exp(-dist * 0.72), 0.0, 0.97);
            col = mix(col, snowFogCol, snowFog);
        }
    } else if (!isHand && fogDepth < 1.0) {
        vec3 surfaceWorldPos = fogPlayerPos + cameraPosition;
        float horizDist = length(fogPlayerPos.xz);
        float effFogDist = max(horizDist, fogDist * 0.86);

        // 1. 滑らかな空気遠近法（距離と高度に応じた繊細な大気霞み＋太陽方向の柔らかな散乱）
        float weatherFogBoost = max(rainStrength * 0.85, thunderStrength);
        float aerialRange = max(far * mix(1.05, 0.42, weatherFogBoost), 48.0);
        float elevMod = mix(1.18, 0.72, smoothstep(62.0, 140.0, surfaceWorldPos.y));
        float aerialRaw = 1.0 - exp(-pow(max(fogDist - 16.0, 0.0) / aerialRange, 1.22) * elevMod * 1.15);
        float aerialAmt = clamp(aerialRaw * mix(0.68, 0.88, weatherFogBoost), 0.0, 0.85) * fogApplyWeight;

        vec3 aerialCol = mix(linFog * vec3(0.84, 0.91, 1.02), linFog, smoothstep(0.25, 0.85, aerialRaw));
        if (!isNether) {
            float sunScatter = pow(sunDot, 5.0) * (1.0 - rainStrength * 0.85) * (1.0 - thunderStrength);
            vec3 scatterTint = mix(vec3(0.32, 0.28, 0.20), vec3(0.85, 0.34, 0.10), sunsetFactor);
            aerialCol += scatterTint * sunScatter * dayFactor * playerOutdoor * 0.28;
        }
        col = mix(col, aerialCol, aerialAmt);

        // 2. チャンク端（farの98%）へ段差ゼロで溶け切るC2連続 quintic グラデーション
        float borderStart = max(far * mix(0.54, 0.24, weatherFogBoost), 24.0);
        float borderEnd   = max(far * 0.98, borderStart + 20.0);
        float bu = clamp((effFogDist - borderStart) / max(borderEnd - borderStart, 1.0), 0.0, 1.0);
        float borderFade = bu * bu * bu * (bu * (bu * 6.0 - 15.0) + 10.0);
        col = mix(col, linFog, borderFade * fogApplyWeight);
    }

    if (!isHand && isEyeInWater <= 1) {
    #if VOLUMETRIC_FOG > 0
        float vfSetting = 1.0;
        #if VOLUMETRIC_FOG == 1
            vfSetting = 0.52;
        #elif VOLUMETRIC_FOG == 3
            vfSetting = 2.05;
        #endif

        float weatherHumidity = 0.35 + sunsetFactor * 0.38 + wetness * 0.42 + rainStrength * 0.85 + thunderStrength * 0.72;

        float vfMaxDist = (isEyeInWater == 1) ? 44.0 : 120.0;
        float marchMax = (fogDepth >= 1.0) ? vfMaxDist : min(fogDist, vfMaxDist);

        if (marchMax > 1.2) {
            #if VOLUMETRIC_FOG == 1
                const int VF_STEPS = 10;
            #elif VOLUMETRIC_FOG == 3
                const int VF_STEPS = 18;
            #else
                const int VF_STEPS = 14;
            #endif
            const float INV_VF = 1.0 / float(VF_STEPS);
            float cosTheta = dot(worldDir, lightDir);
            float phase = mix(hgPhase(cosTheta, 0.65), hgPhase(cosTheta, 0.15), 0.38);

            vec3 outdoorAmbFog = mix(
                vec3(0.014, 0.022, 0.048),
                mix(vec3(0.24, 0.36, 0.54), vec3(0.42, 0.24, 0.32), sunsetFactor),
                dayFactor
            );
            vec3 rainMistCol = vec3(0.14, 0.17, 0.22) * (0.24 + 0.76 * dayFactor);
            vec3 thunderMistCol = vec3(0.042, 0.052, 0.075) * (0.34 + 0.66 * dayFactor);
            outdoorAmbFog = mix(outdoorAmbFog, rainMistCol, clamp(rainStrength * 0.82 + wetness * 0.25, 0.0, 0.88));
            outdoorAmbFog = mix(outdoorAmbFog, thunderMistCol, thunderStrength * 0.85);
            if (lightningBoltPosition.w > 0.5) {
                outdoorAmbFog += vec3(0.16, 0.24, 0.38) * getSharpBoltFlicker(frameTimeCounter);
            }

            float effOutdoor = isGlassThrough ? max(playerOutdoor, 0.85) : playerOutdoor;
            vec3 ambFogBase = isNether ? (linFog * 0.85) : mix(caveDarkFog, outdoorAmbFog, effOutdoor);

            float baseDensity = isNether
                ? 0.0085
                : (0.0020 + sunsetFactor * 0.0032 * effOutdoor + (wetness * 0.0024 + rainStrength * 0.0068 + thunderStrength * 0.0062) * effOutdoor + (1.0 - effOutdoor) * 0.0034);
            if (isEyeInWater == 1) baseDensity = 0.010;
            baseDensity *= vfSetting;

            vec3 windDrift = vec3(frameTimeCounter * (0.45 + thunderStrength * 0.9), frameTimeCounter * 0.06, frameTimeCounter * (0.22 + thunderStrength * 0.35));
            bool doCloudRay = (!isNether && isEyeInWater == 0 && effOutdoor > 0.08 && thunderStrength < 0.85);
            bool doDirectRay = (!isNether && thunderStrength < 0.85 && max(rayColor.r, max(rayColor.g, rayColor.b)) > 0.002);
            vec3 shClipOrigin = (shadowProjection * (shadowModelView * vec4(0.0, 0.0, 0.0, 1.0))).xyz;
            vec3 shClipDir = mat3(shadowProjection) * (mat3(shadowModelView) * worldDir);

            float inDeepDarkBiome = 0.0;
            #ifdef BIOME_DEEP_DARK
                inDeepDarkBiome = (biome == BIOME_DEEP_DARK) ? 1.0 : 0.0;
            #endif

            vec3 inScatter = vec3(0.0);
            float transmittance = 1.0;

            for (int i = 0; i < VF_STEPS; i++) {
                float u0 = (float(i) + ign) * INV_VF;
                if (u0 >= 1.0) break;
                float u1 = min((float(i + 1) + ign) * INV_VF, 1.0);
                float d0 = marchMax * mix(u0, u0 * u0, 0.55);
                float d1 = marchMax * mix(u1, u1 * u1, 0.55);
                float stepLen = d1 - d0;
                if (stepLen <= 0.001) break;
                float dMid = 0.5 * (d0 + d1);

                vec3 sampleP = worldDir * dMid;
                vec3 worldP = sampleP + cameraPosition;

                float heightRate = mix(0.030, 0.009, clamp(rainStrength * 0.75 + thunderStrength * 0.5 + wetness * 0.25, 0.0, 1.0));
                float heightFalloff = isNether ? 1.0 : exp(-max(worldP.y - 64.0, 0.0) * heightRate);
                float fogN = valueNoise3D(worldP * 0.035 + windDrift);
                float noiseMod = mix(0.48, 1.62, fogN);

                float sigma = baseDensity * heightFalloff * noiseMod;
                if (isEyeInWater == 1) sigma = baseDensity * (0.75 + 0.5 * fogN);
                float deepMask = (!isNether && isEyeInWater == 0 && inDeepDarkBiome > 0.5)
                    ? (1.0 - smoothstep(-16.0, 12.0, worldP.y)) * (1.0 - effOutdoor)
                    : 0.0;
                sigma += 0.0011 * vfSetting * deepMask * (0.55 + 0.85 * fogN);

                vec3 directScatter = vec3(0.0);
                #ifdef ENABLE_GODRAYS
                    if (doDirectRay) {
                        vec3 litCol = sampleColoredShadowClip(shClipOrigin + shClipDir * dMid);
                        if (max(litCol.r, max(litCol.g, litCol.b)) > 0.01 && doCloudRay) {
                            litCol *= getFogCloudShadow(worldP, lightDir, rainStrength, thunderStrength);
                        }
                        vec3 sunCol = (isEyeInWater == 1) ? (rayColor * vec3(0.45, 0.95, 1.05)) : rayColor;
                        directScatter = sunCol * litCol * phase * (isEyeInWater == 1 ? 1.15 : (2.35 + sunsetFactor * 1.4));
                    }
                #endif

                vec3 voxelGlow = vec3(0.0);
                if (dMid < getVoxelMaxRangeBlocks()) {
                    float localCaveHumidity = isNether ? 1.2 : (1.0 - smoothstep(35.0, 62.0, worldP.y)) * 0.75;
                    float localHumidity = clamp(weatherHumidity * effOutdoor + localCaveHumidity + 0.25, 0.35, 2.2);
                    float nearSoft = smoothstep(0.6, 2.8, dMid);
                    float fogCarrier = (0.32 + 0.92 * fogN) * localHumidity * nearSoft;

                    #ifdef ENABLE_VOXEL_LIGHT
                        vec3 vPos = worldToVoxelPosF(worldP, cameraPosition);
                        if (all(greaterThan(vPos, vec3(1.0))) && all(lessThan(vPos, vec3(VOXEL_SIZE_F - 1.0)))) {
                            vec3 vRGB = texture(voxelLightBTex, vPos / VOXEL_SIZE_F).rgb;
                            voxelGlow = pow(max(vRGB, vec3(0.0)), vec3(2.1)) * fogCarrier * (isNether ? 0.80 : 0.58);
                        }
                    #endif

                    if (dMid < 12.0) {
                        vec3 handGlow = computeDynamicHandLight(heldItemId, heldBlockLightValue, heldItemId2, heldBlockLightValue2, dMid, 0.16);
                        voxelGlow += handGlow * (0.28 + 0.45 * fogN) * clamp(localHumidity * 0.65, 0.25, 1.35) * smoothstep(0.5, 1.8, dMid);
                    }
                }

                float ext = sigma * stepLen;
                float stepTrans = exp(-ext);
                vec3 stepLight = ambFogBase + directScatter;
                if (deepMask > 0.01) {
                    stepLight = mix(stepLight, vec3(0.006, 0.017, 0.026) + directScatter, deepMask * 0.55);
                    voxelGlow += vec3(0.018, 0.095, 0.115) * pow(fogN, 5.0) * deepMask * 0.22;
                }
                inScatter += transmittance * (stepLight * (1.0 - stepTrans) + voxelGlow * (0.0085 * vfSetting * stepLen));
                transmittance *= stepTrans;

                if (transmittance < 0.05) break;
            }

            if (fogDepth >= 1.0 && isEyeInWater == 0) {
                float clearSkyKeep = smoothstep(0.05, 0.35, worldDir.y) * mix(0.75, 0.25, max(rainStrength, thunderStrength));
                transmittance = mix(transmittance, 1.0, clearSkyKeep);
            }

            vec3 foggedCol = col * transmittance + min(inScatter, vec3(2.2));
            col = mix(col, foggedCol, fogApplyWeight);
        }
    #else
        #ifdef ENABLE_GODRAYS
            const int VL_STEPS = 12;
            float maxDist = (isEyeInWater == 1) ? min(dist, 42.0) : min(fogDist, 92.0);
            if (fogDepth >= 1.0) maxDist = (isEyeInWater == 1) ? 42.0 : 92.0;
            if (maxDist > 1.5 && thunderStrength < 0.85 && !isNether) {
                float stepLen = maxDist / float(VL_STEPS);
                float cosTheta = dot(worldDir, lightDir);
                float phase = mix(hgPhase(cosTheta, 0.62), hgPhase(cosTheta, 0.18), 0.35);
                vec3 vlAccum = vec3(0.0);
                for (int i = 0; i < VL_STEPS; i++) {
                    float d = (float(i) + ign) * stepLen;
                    vec3 sampleP = worldDir * d;
                    float heightDensity = exp(-max(sampleP.y + cameraPosition.y - 64.0, 0.0) * 0.018);
                    float density = (isEyeInWater == 1) ? 1.45 : (0.55 + 0.75 * heightDensity);
                    vlAccum += sampleColoredShadowPoint(sampleP) * density * stepLen;
                }
                float vlStrength = (isEyeInWater == 1) ? 0.014 : (0.0072 + sunsetFactor * 0.0052);
                vec3 godRays = rayColor * vlAccum * phase * vlStrength * (1.0 - thunderStrength);
                if (isEyeInWater == 1) godRays *= vec3(0.45, 0.95, 1.05);
                col += min(godRays, vec3(1.5)) * fogApplyWeight;
            }
        #endif
    #endif
    }

    if (!isHand && isEyeInWater == 0 && fogDepth >= 0.9999) {
        float sunVisible = smoothstep(-0.08, 0.12, sunHeight) * clamp(1.0 - rainStrength * 0.92 - thunderStrength, 0.0, 1.0);
        vec3 glareCol = mix(vec3(1.0, 0.92, 0.76), vec3(1.0, 0.45, 0.15), sunsetFactor);
        col += glareCol * pow(sunDot, 42.0) * sunVisible * 0.82 * fogApplyWeight;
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
        float threshold = 0.88;
        float knee = 0.45;
        float soft = clamp(luma - threshold + knee, 0.0, 2.0 * knee);
        soft = (soft * soft) / (4.0 * knee + 0.0001);
        float contrib = max(soft, luma - threshold) / max(luma, 0.0001);
        vec3 bright = col * clamp(contrib, 0.0, 1.0);
        float statusBloomAtten = clamp(1.0 - max(blindness * 0.45, darknessFactor * 0.65), 0.0, 1.0)
                               * (isEyeInWater == 3 ? 0.15 : (isEyeInWater == 2 ? 0.35 : 1.0));
        bright = min(bright * statusBloomAtten, vec3(5.2));
        bloomOut = vec4(bright, 1.0);
    #else
        bloomOut = vec4(0.0);
    #endif
}