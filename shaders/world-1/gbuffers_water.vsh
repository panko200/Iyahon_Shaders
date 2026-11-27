#version 330 compatibility

in vec4 mc_Entity;
in vec4 at_tangent;

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform vec3 cameraPosition;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 worldNormal;
out vec3 worldBitangent;
out vec3 worldPos;
out vec3 rawPlayerPosOut;
out vec3 playerPosOut;
out vec3 viewPosOut;
out float isWater;
out float isFlowing;
out float isGlass;
out float isPortal;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glcolor = gl_Color;

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec4 playerPos = gbufferModelViewInverse * viewPos;
    vec3 rawPPos = playerPos.xyz;
    vec3 wPos = rawPPos + cameraPosition;

    vec3 viewN = safeNormalize(gl_NormalMatrix * gl_Normal);
    vec3 rawT = (length(at_tangent.xyz) > 0.001) ? (gl_NormalMatrix * at_tangent.xyz) :
                (abs(viewN.y) < 0.9 ? cross(viewN, vec3(0.0, 1.0, 0.0)) : cross(viewN, vec3(1.0, 0.0, 0.0)));
    vec3 viewT = safeNormalize(rawT - viewN * dot(rawT, viewN));
    float handedness = (at_tangent.w < 0.0) ? -1.0 : 1.0;
    vec3 viewB = safeNormalize(cross(viewT, viewN) * handedness);

    mat3 invRot = mat3(gbufferModelViewInverse);
    vec3 wNormal = safeNormalize(invRot * viewN);
    worldBitangent = safeNormalize(invRot * viewB);

    float id = mc_Entity.x;
    bool waterStill = (abs(id - 10000.0) < 0.5);
    bool waterFlow  = (abs(id - 10005.0) < 0.5);
    isWater   = (waterStill || waterFlow) ? 1.0 : 0.0;
    isFlowing = waterFlow ? 1.0 : 0.0;
    isGlass   = (abs(id - 10004.0) < 0.5) ? 1.0 : 0.0;
    isPortal  = (abs(id - 10018.0) < 0.5) ? 1.0 : 0.0;

    // 静止水のみ近距離＆嵐でわずかにうねらせる（流れる水の傾斜は1ミリも崩さない！）
    if (waterStill && wNormal.y > 0.5) {
        float dist = length(playerPos.xyz);
        float nearMask = 1.0 - smoothstep(10.0, 26.0, dist);
        float amp = (0.008 + rainStrength * 0.010 + thunderStrength * 0.042) * nearMask;
        float t = frameTimeCounter * (1.2 + thunderStrength * 0.5);
        float wave = sin(t * 1.9 + wPos.x * 0.7 + wPos.z * 0.5) * amp
                   + cos(t * 1.4 - wPos.x * 0.5 + wPos.z * 0.8) * (amp * 0.6);
        playerPos.y += wave;
        wPos.y += wave;
    }

    vec4 finalViewPos = gbufferModelView * playerPos;
    gl_Position = gl_ProjectionMatrix * finalViewPos;

    worldNormal = wNormal;
    worldPos = wPos;
    rawPlayerPosOut = rawPPos;
    playerPosOut = playerPos.xyz;
    viewPosOut = finalViewPos.xyz;
}