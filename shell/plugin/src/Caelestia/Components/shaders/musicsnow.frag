#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    vec2 resolution;
    float baseSpeed;
    float windSpeed;
    float density;
    float sizeScale;
    float opacityScale;
    float edgeSoftness;
    vec4 tint;
};

vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float snowLayer(vec2 px, float cell, float speed, float wind, float seed, float radius) {
    vec2 shifted = px - vec2(wind * time, speed * time);
    vec2 cellId = floor(shifted / cell);
    vec2 local = fract(shifted / cell) * cell - cell * 0.5;

    vec3 h = hash32(cellId + vec2(seed, seed * 1.7));
    float alive = density > 0.001 ? 1.0 - smoothstep(density - 0.06, density + 0.06, h.z) : 0.0;
    if (alive <= 0.001)
        return 0.0;

    float maxRadius = radius * 1.2;
    float maxJitter = max(0.0, cell * 0.5 - maxRadius - 10.5);
    vec2 sway = vec2(sin(time * (0.9 + h.x * 0.8) + h.y * 6.2831853) * 10.0, 0.0);
    vec2 center = (h.xy - 0.5) * 2.0 * maxJitter + sway;

    float r = radius * (0.72 + h.z * 0.48);
    float d = length(local - center);
    float edgeStart = mix(0.72, 0.15, clamp(edgeSoftness, 0.0, 1.0));
    return (1.0 - smoothstep(r * edgeStart, r, d)) * alive;
}

void main() {
    vec2 px = qt_TexCoord0 * max(resolution, vec2(1.0));
    float s = max(0.1, sizeScale);

    float back = snowLayer(px, 110.0, baseSpeed * 0.75, windSpeed * 0.55, 11.3, 4.8 * s) * mix(0.7, 0.55, clamp(edgeSoftness, 0.0, 1.0));
    float mid = snowLayer(px, 140.0, baseSpeed, windSpeed * 0.8, 29.7, 6.4 * s) * mix(0.85, 0.78, clamp(edgeSoftness, 0.0, 1.0));
    float front = snowLayer(px, 180.0, baseSpeed * 1.25, windSpeed, 47.9, 8.6 * s);

    float alpha = clamp(back + mid + front, 0.0, 1.0) * clamp(opacityScale, 0.0, 1.0) * tint.a * qt_Opacity;
    fragColor = vec4(tint.rgb * alpha, alpha);
}
