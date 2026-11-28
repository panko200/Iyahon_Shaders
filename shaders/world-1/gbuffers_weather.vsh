#version 330 compatibility

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform float rainStrength;
uniform float thunderStrength;
uniform vec3 cameraPosition;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 playerPosOut;
out vec3 worldPosOut;
out vec3 stableWorldPos;
flat out float isSnowVert;

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec3 rawPlayerPos = (gbufferModelViewInverse * viewPos).xyz;
    vec3 rawWorldPos = rawPlayerPos + cameraPosition;

    // ワールドY基準の風傾け＋整数ブロック再センタリング（ジャンプで一切追従しない！）
    vec2 windDir = normalize(vec2(1.0, 0.35));
    float slant = rainStrength * 0.10 + thunderStrength * 0.52;
    vec2 camShift = windDir * (cameraPosition.y * slant);
    vec2 snapOffset = floor(camShift + 0.5);

    vec3 playerPos = rawPlayerPos;
    playerPos.xz += -windDir * (rawWorldPos.y * slant) + snapOffset;

    playerPosOut = playerPos;
    worldPosOut = playerPos + cameraPosition;
    stableWorldPos = vec3(rawWorldPos.x + snapOffset.x, rawWorldPos.y, rawWorldPos.z + snapOffset.y);
    gl_Position = gl_ProjectionMatrix * (gbufferModelView * vec4(playerPos, 1.0));

    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glcolor = gl_Color;

    // バニラ雨は u が常に厳密に 0.0 / 1.0、雪は列ごとのランダム横ドリフトが入るため100%列単位で判別可能
    float uFrac = abs(texcoord.x - round(texcoord.x));
    isSnowVert = (uFrac > 0.001) ? 1.0 : 0.0;
}