#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float radius;
    vec2 size;
    float pad;
    float tintStrength;
    vec4 tintColor;
};

layout(binding = 1) uniform sampler2D source;

// Continuous-curvature squircle blend matching Apple's rounded-rect corners (avoids NaN when r/q == 0).
float sdSquircleBox(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    vec2 qPos = max(q, vec2(0.0));
    float circ = length(qPos);
    if (r <= 0.001 || q.x <= 0.0 || q.y <= 0.0)
        return circ + min(max(q.x, q.y), 0.0) - r;
    vec2 qc = max(qPos / r, vec2(0.00001));
    float superD = pow(pow(qc.x, 3.2) + pow(qc.y, 3.2), 1.0 / 3.2) * r;
    return mix(circ, superD, 0.65) + min(max(q.x, q.y), 0.0) - r;
}

vec3 srgbToLinear(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(2.2));
}

vec3 linearToSrgb(vec3 c) {
    return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

float interleavedNoise(vec2 fragCoord) {
    return fract(52.9829189 * fract(dot(fragCoord, vec2(0.06711056, 0.00583715))));
}

void main() {
    vec2 safeSize = max(size, vec2(1.0));
    vec2 halfSize = safeSize * 0.5;
    vec2 p = qt_TexCoord0 * safeSize - halfSize;
    vec2 cardHalf = max(halfSize - vec2(max(pad, 0.0)), vec2(1.0));

    float r = clamp(radius, 0.0, min(cardHalf.x, cardHalf.y));
    float d = sdSquircleBox(p, cardHalf, r);
    float mask = 1.0 - smoothstep(-0.75, 0.75, d);

    // Skip all margin/shadow work when outside the card with shadow disabled.
    float shadowEnabled = pad > 0.0 ? smoothstep(0.0, 0.15, clamp(tintStrength, 0.0, 1.0)) : 0.0;
    if (mask <= 0.001 && shadowEnabled <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float shadowAlpha = 0.0;
    if (mask < 0.999 && shadowEnabled > 0.001) {
        float dShadow = sdSquircleBox(p - vec2(0.0, 5.0), cardHalf, r);
        float edgeFade = 1.0 - smoothstep(max(pad - 6.0, 0.0), max(pad, 1.0), max(d, 0.0));
        float shadowFalloff = pow(smoothstep(18.0, 0.0, dShadow), 1.6);
        shadowAlpha = (1.0 - mask) * shadowFalloff * edgeFade * 0.28 * shadowEnabled * qt_Opacity;
    }

    if (mask <= 0.001) {
        fragColor = vec4(0.0, 0.0, 0.0, shadowAlpha);
        return;
    }

    float baseTint = clamp(tintStrength, 0.0, 1.0);
    vec3 tintSrgb = tintColor.a > 0.001 ? clamp(tintColor.rgb / tintColor.a, 0.0, 1.0) : vec3(0.0);

    // Smooth central-difference normal (widens slightly inside flat corners to avoid sharp r=0 creases).
    float epsLen = r <= 0.001 ? clamp(-d * 0.35 + 1.0, 1.0, 10.0) : 1.0;
    vec2 eps = vec2(epsLen, 0.0);
    vec2 n2 = normalize(vec2(
        sdSquircleBox(p + eps.xy, cardHalf, r) - sdSquircleBox(p - eps.xy, cardHalf, r),
        sdSquircleBox(p + eps.yx, cardHalf, r) - sdSquircleBox(p - eps.yx, cardHalf, r)
    ) + vec2(0.00001));

    float bezelWidth = clamp(min(cardHalf.x, cardHalf.y) * 0.36, 14.0, 36.0);
    float t = clamp(-d / bezelWidth, 0.0, 1.0);
    float edgeCurve = 1.0 - t;

    vec3 tinted = tintSrgb;
    float glassAlpha = baseTint;
    bool isDarkTheme = dot(tintSrgb, vec3(0.2126, 0.7152, 0.0722)) < 0.5;

    // Skip refraction taps and linear-light tone mapping when the card is fully solid.
    if (baseTint < 0.999) {
        float lens = edgeCurve * sqrt(max(0.0, 1.0 - t * t));
        vec2 refrOffset = n2 * (lens * 16.0) / safeSize;
        float disp = 0.22 * edgeCurve * edgeCurve;
        vec2 uvR = clamp(qt_TexCoord0 - refrOffset * (1.0 - disp), vec2(0.002), vec2(0.998));
        vec2 uvG = clamp(qt_TexCoord0 - refrOffset, vec2(0.002), vec2(0.998));
        vec2 uvB = clamp(qt_TexCoord0 - refrOffset * (1.0 + disp), vec2(0.002), vec2(0.998));

        vec4 sampleG = texture(source, uvG);
        float srcAlpha = sampleG.a;
        if (srcAlpha > 0.001) {
            vec3 rawSrgb = clamp(vec3(
                texture(source, uvR).r,
                sampleG.g,
                texture(source, uvB).b
            ) / srcAlpha, 0.0, 1.0);
            vec3 lin = srgbToLinear(rawSrgb);
            float bgLuma = dot(lin, vec3(0.2126, 0.7152, 0.0722));
            vec3 bgLinear = max(mix(vec3(bgLuma), lin, 1.24), vec3(0.0));
            vec3 tintLinear = srgbToLinear(tintSrgb);
            isDarkTheme = dot(tintLinear, vec3(0.2126, 0.7152, 0.0722)) < 0.22;

            float adaptWeight = smoothstep(0.0, 0.35, baseTint) * (1.0 - smoothstep(0.75, 1.0, baseTint));
            if (isDarkTheme) {
                float compressedLuma = mix(bgLuma, bgLuma / (1.0 + bgLuma * 2.2), adaptWeight);
                vec3 toneMapped = bgLinear * (bgLuma > 0.0005 ? compressedLuma / bgLuma : 1.0);
                float adaptiveScrim = smoothstep(0.05, 0.55, bgLuma) * 0.55 * adaptWeight;
                float scrim = clamp(baseTint + adaptiveScrim * (1.0 - baseTint), 0.0, 1.0);
                tinted = linearToSrgb(mix(toneMapped, tintLinear, scrim));
            } else {
                float liftedLuma = mix(bgLuma, mix(bgLuma, 1.0, 0.35), adaptWeight);
                vec3 toneMapped = bgLinear * (bgLuma > 0.0005 ? liftedLuma / bgLuma : 1.0);
                float adaptiveScrim = smoothstep(0.42, 0.02, bgLuma) * 0.55 * adaptWeight;
                float scrim = clamp(baseTint + adaptiveScrim * (1.0 - baseTint), 0.0, 1.0);
                tinted = linearToSrgb(mix(toneMapped, tintLinear, scrim));
            }
            glassAlpha = 1.0;
        }
    }

    // Normal-based 45-degree specular rim gradient (consistent across square, wide, and tall cards).
    vec2 lightDir = normalize(vec2(-0.70710678, -0.70710678));
    float ndl = dot(n2, lightDir);
    float cornerTL = smoothstep(0.0, 1.0, ndl);
    float cornerBR = smoothstep(0.0, 1.0, -ndl);
    float rimGradient = 0.05 + 0.55 * pow(cornerTL, 1.8) + 0.24 * pow(cornerBR, 2.2);

    float stroke = smoothstep(-1.85, -0.65, d) * mask;
    float glassWeight = 1.0 - smoothstep(0.75, 1.0, baseTint) * 0.55;
    float borderLight = stroke * rimGradient * glassWeight;

    float innerGlow = pow(smoothstep(-bezelWidth * 0.42, 0.0, d), 2.4) * (0.04 + 0.12 * cornerTL + 0.06 * cornerBR) * glassWeight;
    float sheen = smoothstep(0.7, -0.9, p.y / max(cardHalf.y, 1.0)) * (isDarkTheme ? 0.02 : 0.04) * glassWeight;

    // Subtle frosted grain prevents 8-bit gradient banding on heavy blurs.
    float grain = (interleavedNoise(gl_FragCoord.xy) - 0.5) * 0.018 * glassWeight;
    tinted = clamp(tinted + vec3(grain), 0.0, 1.0);

    float highlight = clamp(borderLight + innerGlow + sheen, 0.0, 1.0);
    float baseAlpha = glassAlpha * mask * qt_Opacity;
    float hlAlpha = highlight * mask * qt_Opacity;
    vec3 cardRgb = tinted * baseAlpha * (1.0 - hlAlpha) + vec3(hlAlpha);
    float cardAlpha = baseAlpha + hlAlpha * (1.0 - baseAlpha);

    // Composite card over its soft outer drop shadow (premultiplied source-over).
    fragColor = vec4(cardRgb, cardAlpha + shadowAlpha * (1.0 - cardAlpha));
}
