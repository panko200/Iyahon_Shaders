#version 330 compatibility

const bool colortex3MipmapEnabled = true;

uniform sampler2D colortex3;
uniform float viewWidth;
uniform float viewHeight;

in vec2 texcoord;

/* RENDERTARGETS: 3 */
layout(location = 0) out vec4 bloomOut;

vec3 sampleBlurMip(vec2 uv, float lod) {
    vec2 texel = (1.0 / vec2(viewWidth, viewHeight)) * exp2(lod);
    vec3 c = textureLod(colortex3, uv, lod).rgb * 0.25;
    c += textureLod(colortex3, uv + vec2( texel.x,  texel.y), lod).rgb * 0.125;
    c += textureLod(colortex3, uv + vec2(-texel.x,  texel.y), lod).rgb * 0.125;
    c += textureLod(colortex3, uv + vec2( texel.x, -texel.y), lod).rgb * 0.125;
    c += textureLod(colortex3, uv + vec2(-texel.x, -texel.y), lod).rgb * 0.125;
    c += textureLod(colortex3, uv + vec2( texel.x * 1.5, 0.0), lod).rgb * 0.0625;
    c += textureLod(colortex3, uv + vec2(-texel.x * 1.5, 0.0), lod).rgb * 0.0625;
    c += textureLod(colortex3, uv + vec2(0.0,  texel.y * 1.5), lod).rgb * 0.0625;
    c += textureLod(colortex3, uv + vec2(0.0, -texel.y * 1.5), lod).rgb * 0.0625;
    return c;
}

void main() {
    vec3 bloom = vec3(0.0);
    bloom += sampleBlurMip(texcoord, 1.0) * 0.16;
    bloom += sampleBlurMip(texcoord, 2.0) * 0.24;
    bloom += sampleBlurMip(texcoord, 3.0) * 0.28;
    bloom += sampleBlurMip(texcoord, 4.0) * 0.24;
    bloom += sampleBlurMip(texcoord, 5.0) * 0.18;
    bloomOut = vec4(bloom, 1.0);
}