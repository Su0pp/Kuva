// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Shows brush strokes on a picture without its background: where the strokes are white the
// original comes back, where they are black there is nothing. Saving does the same with
// Markup::brush() (src/markup.cpp).
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};
layout(binding = 1) uniform sampler2D original;
layout(binding = 2) uniform sampler2D cutout;
layout(binding = 3) uniform sampler2D strokes;

void main()
{
    vec4 s = texture(strokes, qt_TexCoord0);
    fragColor = (texture(cutout, qt_TexCoord0) * (1.0 - s.a) + texture(original, qt_TexCoord0) * s.r) * qt_Opacity;
}
