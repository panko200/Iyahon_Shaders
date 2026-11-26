#version 330 compatibility

uniform mat4 gbufferModelViewInverse;

out vec2 texcoord;
out vec2 lmcoord;
out vec4 glcolor;
out vec3 worldNormal;

vec3 safeNormalize(vec3 v) {
    float len = length(v);
    return len > 0.0001 ? v / len : vec3(0.0, 1.0, 0.0);
}

void main() {
    gl_Position = ftransform();
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vec2 rawLM = (gl_TextureMatrix[1] * gl_MultiTexCoord1).xy;
    lmcoord = clamp((rawLM - 0.03125) / 0.9375, 0.0, 1.0);
    glcolor = gl_Color;

    vec3 viewNormal = gl_NormalMatrix * gl_Normal;
    worldNormal = safeNormalize(mat3(gbufferModelViewInverse) * viewNormal);
}