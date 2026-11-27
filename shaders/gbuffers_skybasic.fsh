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
uniform int worldDay;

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
    float horizonFactor = pow(1.0 - up, 3.2);
    float midFactor = pow(1.0 - up, 1.35);

    vec3 dayZenith = vec3(0.11, 0.38, 0.88);
    vec3 dayMid = vec3(0.32, 0.61, 0.94);
    vec3 dayHorizon = vec3(0.58, 0.78, 0.96);
    vec3 sunsetZenith = vec3(0.15, 0.21, 0.52);
    vec3 sunsetMid = vec3(0.76, 0.36, 0.42);
    vec3 sunsetHorizon = vec3(1.00, 0.52, 0.22);
    vec3 nightZenith = vec3(0.015, 0.025, 0.065);
    vec3 nightHorizon = vec3(0.05, 0.08, 0.16);

    vec3 daySky = mix(mix(dayZenith, dayMid, midFactor), dayHorizon, horizonFactor);
    vec3 sunsetSky = mix(mix(sunsetZenith, sunsetMid, midFactor), sunsetHorizon, horizonFactor);
    vec3 nightSky = mix(nightZenith, nightHorizon, horizonFactor);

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

    // 水平線より下(worldDir.y < 0.0)も段差ゼロで滑らかに大気色へ溶け込ませる！
    float belowDepth = smoothstep(0.0, 0.65, max(-worldDir.y, 0.0));
    finalSky *= mix(vec3(1.0), vec3(0.68, 0.76, 0.88), belowDepth);

    // 朝焼け・夕焼けで星がパッと消えたり現れたりしないよう、太陽高度に応じて滑らかにフェード！
    float starFade = 1.0 - smoothstep(-0.26, -0.02, sunHeight);
    starFade *= starFade;
    float sunGlareMask = 1.0 - smoothstep(0.25, 0.88, sunDot) * smoothstep(-0.24, -0.02, sunHeight) * 0.85;
    float starTwilight = starFade * sunGlareMask;

    // バニラの星は空ドームの上に加算ブレンドで重なるため、finalSky を絶対に足さず星の光だけを出力する！
    if (starData.a > 0.5) {
        float starVis = clamp(1.0 - rainStrength * 0.85 - thunderStrength, 0.0, 1.0)
                      * smoothstep(0.02, 0.18, worldDir.y) * starTwilight;
        if (starVis < 0.002) {
            discard;
        }
        vec3 starCol = clamp(starData.rgb * 1.8, 0.0, 1.0) * starVis;
        color = vec4(starCol, starVis);
        return;
    }

    // 独立位相の星空＆天の川（水平線より上のみ・夜明け前に滑らかにフェードアウト）
    if (starTwilight > 0.004 && worldDir.y > 0.02 && rainStrength < 0.85) {
        vec3 starCell = floor(worldDir * 280.0);
        float rnd = hash31(starCell);
        if (rnd > 0.9965) {
            float phaseRnd = hash31(starCell + vec3(37.1, 91.7, 53.3));
            float speedRnd = hash31(starCell + vec3(11.3, 19.9, 83.7));
            float colorRnd = hash31(starCell + vec3(71.9, 13.1, 29.7));
            float twinkle = 0.62 + 0.38 * sin(frameTimeCounter * (1.2 + speedRnd * 3.6) + phaseRnd * 6.2831853);
            float starBright = smoothstep(0.9965, 1.0, rnd) * twinkle * starTwilight * smoothstep(0.02, 0.25, worldDir.y) * (1.0 - rainStrength);
            vec3 starTint = mix(vec3(0.75, 0.86, 1.0), vec3(1.0, 0.90, 0.75), colorRnd);
            finalSky += starTint * starBright * 1.1;
        }
        float band = exp(-pow(abs(worldDir.x * 0.65 + worldDir.z * 0.75 - worldDir.y * 0.3), 1.6) * 7.5);
        finalSky += vec3(0.05, 0.07, 0.13) * band * starTwilight * smoothstep(0.05, 0.35, worldDir.y) * (1.0 - rainStrength);

        // 低確率で夜空を走る流れ星（晴れた夜のみ・14秒周期のうち約45%の確率で0.78秒間だけ繊細に出現）
        if (starTwilight > 0.15 && rainStrength < 0.25 && worldDir.y > 0.08) {
            const float SLOT_DUR = 14.0;
            float slot = floor(frameTimeCounter / SLOT_DUR);
            float slotFrac = fract(frameTimeCounter / SLOT_DUR);
            float chance = hash31(vec3(slot, 17.3, float(worldDay) * 0.37 + 3.1));
            float localT = (slotFrac - 0.12) * (SLOT_DUR / 0.78);
            if (chance > 0.55 && localT > 0.0 && localT < 1.0) {
                float az  = hash31(vec3(slot, 41.7, 9.1)) * 6.2831853;
                float el  = 0.32 + hash31(vec3(slot, 83.2, 5.7)) * 0.44;
                float dirA = (hash31(vec3(slot, 19.4, 27.3)) - 0.5) * 1.4;
                vec3 mStart = normalize(vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el)));
                vec3 mRight = normalize(cross(mStart, vec3(0.0, 1.0, 0.0)));
                vec3 mDown  = normalize(cross(mRight, mStart));
                vec3 mVel   = normalize(mRight * sin(dirA) + mDown * cos(dirA));

                float arcLen = 0.28;
                vec3 headDir = normalize(mStart + mVel * (localT * arcLen));
                vec3 rel = worldDir - headDir;
                float along = dot(rel, mVel);
                float perp = length(rel - mVel * along);
                float tailLen = 0.085;
                if (along <= 0.0022 && along > -tailLen && perp < 0.0055) {
                    float life = sin(localT * 3.14159265);
                    life = pow(max(life, 0.0), 1.45);
                    float tailLin = smoothstep(-tailLen, 0.0, along);
                    float tailFade = tailLin * tailLin * tailLin;
                    float widthScale = mix(2.4, 1.0, tailLin);
                    float core = exp(-perp * 2200.0 * widthScale) * smoothstep(0.0022, -0.0008, along);
                    float softHalo = exp(-perp * 750.0 * widthScale) * 0.09 * tailFade;
                    float headGlint = exp(-dot(rel, rel) * 320000.0) * 0.75;
                    vec3 mCol = mix(vec3(0.65, 0.85, 1.0), vec3(1.0, 0.97, 0.91), tailLin);
                    finalSky += mCol * ((core + softHalo) * tailFade + headGlint) * life * starTwilight * 1.35;
                }
            }
        }
    }

    color = vec4(clamp(finalSky, 0.0, 1.0), 1.0);
}