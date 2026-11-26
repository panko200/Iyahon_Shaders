#version 330 compatibility

uniform sampler2D gtexture;

in vec2 texcoord;
in vec4 glcolor;
in float isWater;

layout(location = 0) out vec4 color;

void main() {
    if (isWater > 0.5) {
        discard;
    }
    color = texture(gtexture, texcoord) * glcolor;
    if (color.a < 0.1) {
        discard;
    }
}