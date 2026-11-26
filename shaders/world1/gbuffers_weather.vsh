#version 330 compatibility

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float thunderStrength;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 playerPosOut;

void main() {
    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
    vec3 playerPos = (gbufferModelViewInverse * viewPos).xyz;

    // 普通の雨はほんのり斜め、雷雨時は突風に合わせてガッツリ横殴り（約35〜42度）！
    vec2 windDir = normalize(vec2(1.0, 0.35));
    float gust = 0.85 + 0.25 * sin(frameTimeCounter * 1.15) + 0.14 * sin(frameTimeCounter * 2.75);
    float slant = rainStrength * 0.08 + thunderStrength * 0.68 * gust;

    // 高い位置ほど風上へ、低い位置ほど風下へ傾けて物理的に横殴りの雨筋を作る！
    playerPos.xz -= windDir * playerPos.y * slant;

    playerPosOut = playerPos;
    gl_Position = gl_ProjectionMatrix * (gbufferModelView * vec4(playerPos, 1.0));

    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    glcolor = gl_Color;
}