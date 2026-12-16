// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Blur markup: a 3×3 tent (1 2 1) over a scaled-down copy of the area, drawn back up
// with smooth scaling. Matches Markup::redact() in src/markup.cpp.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 texel;  // one texel of the small copy, in texture coordinates
};
layout(binding = 1) uniform sampler2D source;

void main()
{
    vec4 sum = vec4(0.0);
    for (int dy = -1; dy <= 1; ++dy)
        for (int dx = -1; dx <= 1; ++dx) {
            float w = (dx == 0 ? 2.0 : 1.0) * (dy == 0 ? 2.0 : 1.0);
            vec2 at = clamp(qt_TexCoord0 + vec2(dx, dy) * texel, texel * 0.5, 1.0 - texel * 0.5);
            sum += texture(source, at) * w;
        }
    fragColor = sum / 16.0 * qt_Opacity;
}
