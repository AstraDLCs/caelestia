#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    vec2 resolution;
    float bass;
    float baseSpeed;
    float windSpeed;
    float density;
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
    float alive = density > 0.001 ? 1.0 - smoothstep(density - 0.18, density, h.z) : 0.0;
    if (alive <= 0.001)
        return 0.0;

    float maxJitter = max(0.0, cell * 0.5 - radius - 14.0);
    vec2 sway = vec2(sin(time * (0.9 + h.x * 0.8) + h.y * 6.2831853) * 12.0, 0.0);
    vec2 center = (h.xy - 0.5) * 2.0 * maxJitter + sway;

    float r = radius * (0.72 + h.z * 0.48);
    float d = length(local - center);
    float flake = 1.0 - smoothstep(r * 0.15, r, d);
    return flake * alive;
}

void main() {
    vec2 px = qt_TexCoord0 * max(resolution, vec2(1.0));
    float sizeScale = mix(0.85, 1.35, clamp(bass, 0.0, 1.0));

    float back = snowLayer(px, 220.0, baseSpeed * 0.75, windSpeed * 0.65, 11.3, 9.0 * sizeScale) * 0.72;
    float front = snowLayer(px, 280.0, baseSpeed, windSpeed, 47.9, 11.0 * sizeScale);
    float alpha = clamp(back + front, 0.0, 1.0) * (0.62 + 0.38 * clamp(bass, 0.0, 1.0)) * qt_Opacity;

    fragColor = vec4(alpha);
}
