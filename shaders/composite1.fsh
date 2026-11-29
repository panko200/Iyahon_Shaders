#version 330 compatibility
#include "/settings.glsl"

const bool colortex3MipmapEnabled = true;

uniform sampler2D colortex3;
uniform float viewWidth;
uniform float viewHeight;

in vec2 texcoord;

/* RENDERTARGETS: 3 */
layout(location = 0) out vec4 bloomOut;

vec3 sampleBlur5(vec2 uv, float lod) {
    vec2 texel = (1.25 / vec2(viewWidth, viewHeight)) * exp2(lod);
    vec3 c = textureLod(colortex3, uv, lod).rgb * 0.28;
    c += (textureLod(colortex3, uv + vec2( texel.x,  texel.y), lod).rgb
        + textureLod(colortex3, uv + vec2(-texel.x,  texel.y), lod).rgb
        + textureLod(colortex3, uv + vec2( texel.x, -texel.y), lod).rgb
        + textureLod(colortex3, uv + vec2(-texel.x, -texel.y), lod).rgb) * 0.18;
    return c;
}

vec3 sampleBlur4(vec2 uv, float lod) {
    vec2 texel = (1.15 / vec2(viewWidth, viewHeight)) * exp2(lod);
    return (textureLod(colortex3, uv + vec2( texel.x,  texel.y), lod).rgb
          + textureLod(colortex3, uv + vec2(-texel.x,  texel.y), lod).rgb
          + textureLod(colortex3, uv + vec2( texel.x, -texel.y), lod).rgb
          + textureLod(colortex3, uv + vec2(-texel.x, -texel.y), lod).rgb) * 0.25;
}

void main() {
    #ifndef ENABLE_BLOOM
        bloomOut = vec4(0.0);
        return;
    #else
        vec3 bloom = sampleBlur5(texcoord, 1.0) * 0.16
                   + sampleBlur5(texcoord, 2.0) * 0.24
                   + sampleBlur5(texcoord, 3.0) * 0.28
                   + sampleBlur4(texcoord, 4.0) * 0.24
                   + sampleBlur4(texcoord, 5.0) * 0.18;
        bloomOut = vec4(bloom, 1.0);
    #endif
}