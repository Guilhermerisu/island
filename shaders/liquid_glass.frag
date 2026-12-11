#version 440
// Crisp Apple iOS 26 / macOS Tahoe-inspired Liquid Glass optical shader for Island.
//
// Designed to pair cleanly with Hyprland's real-time compositor backdrop blur:
//   - Crystal-clear interior (no milky pillow fog over text or live activities).
//   - Single razor-sharp (1.25 px) directional 45-degree opposing Fresnel rim
//     specular arcs (top-left key + bottom-right counter-glint), eliminating
//     double-border artifacts.
//   - Tight, jewel-like inner refraction edge (2..3.5 px) with subtle corner
//     chromatic dispersion where curvature peaks.
//   - Optional pointer-reactive liquid glint gliding tightly along the glass rim
//     in Dynamic mode; fixed studio specular in Static mode.
//
// Rebuild after editing:
//   /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 \
//     -o shaders/liquid_glass.frag.qsb shaders/liquid_glass.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float intensity;      // 0..1 optical glass strength
    float lightMode;      // 0 = dark glass, 1 = light glass
    float topRadius;      // top corner radius in logical px (0 in notch mode)
    float bottomRadius;   // bottom corner radius in logical px
    float pointerActive;  // 0..1 smooth hover factor (0 in static mode)
    vec2 size;            // surface size in logical px
    vec2 pointer;         // pointer position in local logical px
};

void main() {
    if (intensity <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 sz = max(size, vec2(1.0));
    vec2 halfSize = sz * 0.5;
    vec2 p = qt_TexCoord0 * sz;
    vec2 c = p - halfSize;

    // Single SDF evaluation + reusable q/qc for zero-extra-cost analytical normal.
    float r = clamp((c.y < 0.0) ? topRadius : bottomRadius, 0.0, min(halfSize.x, halfSize.y));
    vec2 q = abs(c) - halfSize + vec2(r);
    vec2 qc = max(q, vec2(0.0));
    float d = length(qc) + min(max(q.x, q.y), 0.0) - r;

    // Screen-space derivative antialiasing for razor-smooth curved corners
    // at both 1x and HiDPI scales without exterior pixel spillover.
    float aa = max(fwidth(d), 1.0);
    float cover = smoothstep(0.60 * aa, -0.60 * aa, d + 0.15);
    if (cover <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float depth = max(0.0, -d);
    float uvY = clamp(p.y / sz.y, 0.0, 1.0);
    float power = 0.40 + 0.60 * intensity;
    float isNotch = 1.0 - smoothstep(0.0, 1.0, topRadius);
    float topMask = mix(1.0, smoothstep(0.0, 3.5, p.y), isNotch);

    // Fast path for ~95% of interior pixels (depth > 8.5 px): skip normal,
    // Fresnel rim, inner bevel, prism, and dark hairline math completely.
    float dynFace = 0.0;
    float spot = 0.0;
    if (pointerActive > 0.001) {
        vec2 dp = p - pointer;
        float dist2 = dot(dp, dp);
        float spread = clamp(max(sz.x, sz.y) * 0.22, 42.0, 130.0);
        float invS2 = 1.0 / (spread * spread);
        spot = exp(-dist2 * invS2 * 2.38095) * pointerActive;
        dynFace = exp(-dist2 * invS2 * 8.33333) * pointerActive * 0.055;
    }

    float topSheen = (uvY < 0.28) ? (1.0 - smoothstep(0.0, 0.28, uvY)) * 0.042 * topMask : 0.0;
    if (depth > 8.5) {
        float interiorSpec = (topSheen + dynFace) * power;
        if (interiorSpec <= 0.001) {
            fragColor = vec4(0.0);
            return;
        }
        vec3 specTintI = mix(vec3(0.95, 0.98, 1.0), vec3(1.0), lightMode);
        float aI = clamp(interiorSpec, 0.0, 0.94) * cover * qt_Opacity;
        fragColor = vec4(specTintI * aI, aI);
        return;
    }

    // Exact analytical outward normal along straight edges and curved corners
    // (0 extra SDF evaluations vs 4x finite differences).
    vec2 s = vec2(c.x < 0.0 ? -1.0 : 1.0, c.y < 0.0 ? -1.0 : 1.0);
    vec2 rawN = (max(q.x, q.y) > 0.0)
        ? qc * s
        : ((q.x > q.y) ? vec2(s.x, 0.0) : vec2(0.0, s.y));
    vec2 N = rawN * inversesqrt(max(dot(rawN, rawN), 1e-8));

    float fw = 0.90 * aa;

    // ------------------------------------------------------------------
    // 1. RAZOR-SHARP, ANTI-ALIASED 45-DEGREE DIRECTIONAL GLASS RIM
    // ------------------------------------------------------------------
    // Pixel-integrated CDF band strictly inside the silhouette (depth 0.45..1.80 px)
    // eliminates diagonal staircasing/beading on curved corners.
    float rimLine = clamp(
        smoothstep(0.45 - fw, 0.45 + fw, depth)
      - smoothstep(1.80 - fw, 1.80 + fw, depth),
        0.0, 1.0
    ) * topMask;

    // Opposing diagonal specular arcs (Apple Liquid Glass signature):
    // strong top-left key light + balanced bottom-right transmitted bounce.
    vec2 keyDir = vec2(-0.5219, -0.8530);
    float kd = clamp(dot(N, keyDir), 0.0, 1.0);
    float bd = clamp(dot(N, -keyDir), 0.0, 1.0);
    float topKey = kd * sqrt(kd);
    float botBounce = bd * bd;
    float topLift = clamp(-N.y, 0.0, 1.0);
    float cornerCurve = clamp(abs(N.x * N.y) * 2.4, 0.0, 1.0);

    float rimProfile = 0.14 + 0.64 * topKey + 0.36 * botBounce + 0.14 * topLift + 0.14 * cornerCurve;
    float outerSpec = rimLine * rimProfile;

    // ------------------------------------------------------------------
    // 2. TIGHT CRYSTAL INNER-BEVEL REFRACTION (1.5..4.5 px ONLY)
    // ------------------------------------------------------------------
    float innerFade = smoothstep(0.25, 1.35 * aa, depth);
    float iwT = (depth - 2.45) * 0.71429;
    float innerWall = exp(-(iwT * iwT)) * innerFade * topMask;
    float innerSpec = innerWall * (0.045 + 0.11 * topKey + 0.075 * botBounce + 0.06 * cornerCurve);

    // Whisper-subtle chromatic prism dispersion strictly along curved corners.
    float prismMask = (rimLine * 0.72 + innerWall * 0.65) * (0.20 + 0.80 * cornerCurve) * power * topMask;
    float pRt = (depth - 1.15) * 1.17647;
    float pBt = (depth - 2.40) * 0.95238;
    float pR = exp(-(pRt * pRt)) * innerFade;
    float pB = exp(-(pBt * pBt)) * innerFade;
    vec3 prismRGB = vec3(
        pR * (0.45 + 0.55 * botBounce) * 0.12,
        0.04 * (pR + pB),
        pB * (0.50 + 0.50 * topKey) * 0.15
    ) * prismMask * mix(1.0, 0.55, lightMode);

    // ------------------------------------------------------------------
    // 3. DYNAMIC POINTER-REACTIVE RIM GLINT (0 WHEN STATIC)
    // ------------------------------------------------------------------
    float dynRim = (rimLine * 0.72 + innerWall * 0.24) * spot * topMask;

    // ------------------------------------------------------------------
    // 4. FINAL OPTICAL COMPOSITE
    // ------------------------------------------------------------------
    vec3 specTint = mix(vec3(0.95, 0.98, 1.0), vec3(1.0), lightMode);
    float totalSpec = clamp((outerSpec + innerSpec + topSheen + dynRim + dynFace) * power, 0.0, 0.92);

    // Smoothly anti-aliased outer dark anchor hairline on Light/Dark glass.
    float darkHair = clamp(
        smoothstep(-0.10 - 0.65 * aa, -0.10 + 0.65 * aa, depth)
      - smoothstep(0.85 - 0.65 * aa, 0.85 + 0.65 * aa, depth),
        0.0, 1.0
    ) * mix(0.08, 0.18, lightMode) * topMask;

    vec3 lightRGB = specTint * totalSpec + prismRGB;
    float lightA = clamp(max(totalSpec, max(lightRGB.r, max(lightRGB.g, lightRGB.b))), 0.0, 0.94);

    float finalA = clamp(lightA + darkHair * (1.0 - lightA), 0.0, 0.96) * cover * qt_Opacity;
    vec3 premul = clamp(lightRGB, vec3(0.0), vec3(finalA)) * cover * qt_Opacity;
    fragColor = vec4(premul, finalA);
}
