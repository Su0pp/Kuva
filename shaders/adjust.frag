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
    float highlights;  // -1..1, the light end
    float shadows;     // -1..1, the dark end
    float sharpness;   // -1..1, below 0 softens
    vec2 reach;        // how far sharpness looks, in texture coordinates
    float curved;      // 1 when there are levels or curves
};
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D curves;  // 256 x 1: what each level becomes

vec3 channels(vec3 c)
{
    // Exposure and warmth work on light, so in linear values.
    vec3 lin = pow(c, vec3(2.2));
    lin *= exp2(exposure * 2.0);
    lin *= vec3(1.0 + 0.2 * warmth, 1.0 + 0.03 * warmth, 1.0 - 0.2 * warmth);
    c = clamp(pow(lin, vec3(1.0 / 2.2)), 0.0, 1.0);
    // Brightness bends the midtones and leaves black and white in place.
    c = pow(c, vec3(exp2(-brightness)));
    return c;
}

vec3 withContrast(vec3 c)
{
    // An S-curve up, a pull towards grey down.
    if (contrast >= 0.0)
        return mix(c, c * c * (3.0 - 2.0 * c), contrast);
    return mix(c, vec3(0.5), -contrast * 0.7);
}

// Lifts or lowers the dark and the light end; black, white and the order of tones stay.
float tone(float l)
{
    float d = 1.0 - l;
    return l + shadows * (shadows > 0.0 ? 1.9 : 0.95) * l * d * d * d
             + highlights * (highlights > 0.0 ? 0.95 : 1.9) * d * l * l * l;
}

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);

// Luma of the surroundings (1 2 1 each way), weighted by alpha so that see-through
// parts and what lies beyond the picture's edge don't count.
float around()
{
    vec2 sum = vec2(0.0);
    for (int y = -1; y <= 1; ++y)
        for (int x = -1; x <= 1; ++x) {
            float w = (x == 0 ? 2.0 : 1.0) * (y == 0 ? 2.0 : 1.0);
            vec4 p = texture(source, qt_TexCoord0 + vec2(x, y) * reach);
            sum += w * vec2(dot(p.rgb, LUMA), p.a);
        }
    return sum.x / max(sum.y, 0.0001);
}

void main()
{
    vec4 p = texture(source, qt_TexCoord0);
    if (p.a <= 0.0) { fragColor = vec4(0.0); return; }
    vec3 c = p.rgb / p.a;
    if (sharpness != 0.0)
        c = clamp(c + clamp((dot(c, LUMA) - around()) * (sharpness > 0.0 ? 2.2 : 1.0) * sharpness, -0.25, 0.25), 0.0, 1.0);
    c = channels(c);
    float l = dot(c, LUMA);
    c = withContrast(min(c * (tone(l) / max(l, 0.0001)), vec3(1.0)));
    l = dot(c, LUMA);
    c = clamp(mix(vec3(l), c, 1.0 + saturation), 0.0, 1.0);
    if (curved > 0.5) {
        vec3 at = (c * 255.0 + 0.5) / 256.0;
        c = vec3(texture(curves, vec2(at.r, 0.5)).r, texture(curves, vec2(at.g, 0.5)).g, texture(curves, vec2(at.b, 0.5)).b);
    }
    fragColor = vec4(c * p.a, p.a) * qt_Opacity;
}
