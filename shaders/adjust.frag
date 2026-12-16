// SPDX-FileCopyrightText: 2026 Kuva contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Live preview of the colour adjustments. Keep the maths in step with
// Editor's applyAdjustments() (src/adjust.cpp), which does the same for saving.
#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float exposure;    // -1..1, ±2 stops
    float brightness;  // -1..1, midtones
    float contrast;    // -1..1
    float saturation;  // -1..1, -1 is greyscale
    float warmth;      // -1..1, cool to warm
};
layout(binding = 1) uniform sampler2D source;

vec3 channels(vec3 c)
{
    // Exposure and warmth work on light, so in linear values.
    vec3 lin = pow(c, vec3(2.2));
    lin *= exp2(exposure * 2.0);
    lin *= vec3(1.0 + 0.2 * warmth, 1.0 + 0.03 * warmth, 1.0 - 0.2 * warmth);
    c = clamp(pow(lin, vec3(1.0 / 2.2)), 0.0, 1.0);
    // Brightness bends the midtones and leaves black and white in place.
    c = pow(c, vec3(exp2(-brightness)));
    // Contrast: an S-curve up, a pull towards grey down.
    if (contrast >= 0.0)
        c = mix(c, c * c * (3.0 - 2.0 * c), contrast);
    else
        c = mix(c, vec3(0.5), -contrast * 0.7);
    return c;
}

void main()
{
    vec4 p = texture(source, qt_TexCoord0);
    if (p.a <= 0.0) { fragColor = vec4(0.0); return; }
    vec3 c = channels(p.rgb / p.a);
    float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = clamp(mix(vec3(l), c, 1.0 + saturation), 0.0, 1.0);
    fragColor = vec4(c * p.a, p.a) * qt_Opacity;
}
