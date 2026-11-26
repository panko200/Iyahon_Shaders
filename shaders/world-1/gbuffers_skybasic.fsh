#version 330 compatibility

uniform float viewWidth;
uniform float viewHeight;
uniform mat4 gbufferProjectionInverse;
uniform mat4 gbufferModelViewInverse;
uniform vec3 fogColor;
uniform vec3 skyColor;
uniform vec3 sunPosition;
uniform float rainStrength;
uniform float thunderStrength;
uniform vec4 lightningBoltPosition;
uniform float frameTimeCounter;

in vec4 starData;

/* RENDERTARGETS: 0 */
layout(location = 0) out vec4 color;

float hash31(vec3 p) {
    p = fract(p * vec3(443.897, 441.423, 437.195));
    p += dot(p, p.yzx + 19.19);
    return fract((p.x + p.y) * p.z);
}

float getSharpBoltFlicker(float t) {
    float f = fract(sin(floor(t * 36.0) * 127.1) * 43758.5453);
    return step(0.40, f) * 0.85 + 0.15;
}

void main() {
    if (starData.a > 0.5) {
        float starVis = clamp(1.0 - rainStrength * 0.85 - thunderStrength, 0.0, 1.0);
        color = vec4(starData.rgb * 1.15 * starVis, 1.0);
        return;
    }

    vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    vec4 viewPos = gbufferProjectionInverse * vec4(screenUV * 2.0 - 1.0, 1.0, 1.0);
    vec3 viewDir = normalize(viewPos.xyz / viewPos.w);
    vec3 worldDir = normalize(mat3(gbufferModelViewInverse) * viewDir);

    vec3 sunDir = normalize(mat3(gbufferModelViewInverse) * sunPosition);
    float sunHeight = sunDir.y;

    float dayFactor = smoothstep(-0.12, 0.22, sunHeight);
    float sunsetFactor = clamp(1.0 - abs(sunHeight - 0.04) / 0.24, 0.0, 1.0) * (1.0 - rainStrength * 0.85);
    float nightFactor = 1.0 - smoothstep(-0.18, 0.02, sunHeight);

    float up = clamp(worldDir.y, 0.0, 1.0);
    float horizonFactor = pow(1.0 - up, 2.8);
    float midFactor = pow(1.0 - up, 1.25);

    vec3 dayZenith = vec3(0.13, 0.41, 0.90);
    vec3 dayHorizon = vec3(0.62, 0.82, 0.98);
    vec3 sunsetZenith = vec3(0.15, 0.21, 0.52);
    vec3 sunsetMid = vec3(0.76, 0.36, 0.42);
    vec3 sunsetHorizon = vec3(1.00, 0.52, 0.22);
    vec3 nightZenith = vec3(0.015, 0.025, 0.065);
    vec3 nightHorizon = vec3(0.05, 0.08, 0.16);

    vec3 daySky = mix(dayZenith, dayHorizon, horizonFactor);
    vec3 sunsetSky = mix(mix(sunsetZenith, sunsetMid, midFactor), sunsetHorizon, horizonFactor);
    vec3 nightSky = mix(nightZenith, nightHorizon, horizonFactor);

    vec3 finalSky = mix(nightSky, mix(daySky, sunsetSky, sunsetFactor), dayFactor);
    finalSky = mix(finalSky, mix(skyColor, fogColor, horizonFactor), 0.16);

    vec3 rainSky = mix(vec3(0.22, 0.26, 0.33), vec3(0.38, 0.43, 0.50), horizonFactor) * (0.22 + 0.78 * dayFactor);
    vec3 thunderSky = mix(vec3(0.06, 0.075, 0.105), vec3(0.14, 0.16, 0.20), horizonFactor) * (0.30 + 0.70 * dayFactor);
    finalSky = mix(finalSky, rainSky, rainStrength * 0.86);
    finalSky = mix(finalSky, thunderSky, thunderStrength * 0.92);

    // 実落雷の瞬間は水平線〜空も自然に青白く馴染ませる（黒い帯を解消！）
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

    if (nightFactor > 0.01 && worldDir.y > 0.02 && rainStrength < 0.85) {
        vec3 starCell = floor(worldDir * 280.0);
        float rnd = hash31(starCell);
        if (rnd > 0.9965) {
            float twinkle = 0.65 + 0.35 * sin(frameTimeCounter * (2.0 + rnd * 15.0) + rnd * 100.0);
            float starBright = smoothstep(0.9965, 1.0, rnd) * twinkle * nightFactor * smoothstep(0.02, 0.25, worldDir.y) * (1.0 - rainStrength);
            vec3 starTint = mix(vec3(0.75, 0.86, 1.0), vec3(1.0, 0.90, 0.75), fract(rnd * 97.0));
            finalSky += starTint * starBright * 1.1;
        }
        float band = exp(-pow(abs(worldDir.x * 0.65 + worldDir.z * 0.75 - worldDir.y * 0.3), 1.6) * 7.5);
        finalSky += vec3(0.05, 0.07, 0.13) * band * nightFactor * smoothstep(0.05, 0.35, worldDir.y) * (1.0 - rainStrength);
    }

    if (worldDir.y < 0.0) {
        vec3 lowerCol = mix(nightHorizon, mix(dayHorizon, sunsetHorizon, sunsetFactor), dayFactor);
        lowerCol = mix(lowerCol, rainSky, rainStrength * 0.86);
        lowerCol = mix(lowerCol, thunderSky, thunderStrength * 0.92);
        if (lightningBoltPosition.w > 0.5) {
            lowerCol += vec3(0.12, 0.17, 0.26) * getSharpBoltFlicker(frameTimeCounter);
        }
        finalSky = mix(lowerCol, lowerCol * 0.45, clamp(-worldDir.y * 3.0, 0.0, 1.0));
    }

    color = vec4(clamp(finalSky, 0.0, 1.0), 1.0);
}