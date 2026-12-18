//
// Derived from LyricsX (https://github.com/MxIris-LyricsX-Project/LyricsX),
// LyricsXPackage/Sources/AppleMusicLyricsPanel/ArtworkGradientShaders.metal (the Now Playing backdrop section),
// licensed under the Mozilla Public License 2.0 (LICENSE-MPL-2.0.txt in this folder).
// Modified for Lyric Fever. This Source Code Form is subject to the terms of the MPL 2.0;
// if a copy was not distributed with this file, see https://mozilla.org/MPL/2.0/.
//

#include <metal_stdlib>
using namespace metal;

struct ArtworkBackdropMeshVertex {
    float2 clipSpacePosition;
    float2 destinationClipSpacePosition;
    float2 textureCoordinate;
};


// MARK: - Music 26 Now Playing backdrop (MediaCoreUI.Backdrop.CompositeRenderer)
//
// A port of MediaCoreUI 26.6's `blended_fragment`, `rotation_vertex`,
// `rotation_fragment`, `pinch_vertex` and `pinch_fragment`. The uniform
// layout mirrors `NowPlayingBackdropUniforms` in NowPlayingBackdropUniforms.swift
// field for field; keep both in the same order.

struct NowPlayingQuadVertex {
    float2 position;
    float2 textureCoordinate;
};

struct NowPlayingRotationInstance {
    float4x4 modelMatrix;
    float timeScale;
    int rotationReferenceInstance;
    float2 padding;
};

struct NowPlayingColorGrading {
    float redStrength;
    float redSpill;
    float blueStrength;
    float blueSpill;
    float plateauEnd;
    float falloffEnd;
    float secondaryDarkening;
    float mix;
};

struct NowPlayingBackdropUniforms {
    float4x4 viewMatrix;
    NowPlayingRotationInstance rotationInstances[3];
    float time;
    float crossfadeProgress;
    float meshProgress;
    float pinchMix;
    float saturation;
    float whiteMix;
    float darken;
    float padding;
    float4 spectrum;
    NowPlayingColorGrading colorGrading;
};

struct NowPlayingQuadVertexOutput {
    float4 position [[position]];
    float2 textureCoordinate;
};

struct NowPlayingRotationVertexOutput {
    float4 position [[position]];
    float2 textureCoordinate;
    uint instanceIdentifier [[flat]];
};

struct NowPlayingMeshVertexOutput {
    float4 position [[position]];
    float2 textureCoordinate;
};

vertex NowPlayingQuadVertexOutput nowPlayingQuadVertex(
    const device NowPlayingQuadVertex *vertices [[buffer(0)]],
    uint vertexIdentifier [[vertex_id]]
) {
    NowPlayingQuadVertex quadVertex = vertices[vertexIdentifier];
    NowPlayingQuadVertexOutput output;
    output.position = float4(quadVertex.position, 0.0, 1.0);
    output.textureCoordinate = quadVertex.textureCoordinate;
    return output;
}

// TextureBlender: crossfade the previous cover into the current one.
fragment float4 nowPlayingBlendFragment(
    NowPlayingQuadVertexOutput input [[stage_in]],
    texture2d<float> previousArtworkTexture [[texture(0)]],
    texture2d<float> currentArtworkTexture [[texture(1)]],
    constant NowPlayingBackdropUniforms &uniforms [[buffer(0)]]
) {
    constexpr sampler artworkSampler(address::clamp_to_edge, filter::linear);
    float4 previousColor = previousArtworkTexture.sample(artworkSampler, input.textureCoordinate);
    float4 currentColor = currentArtworkTexture.sample(artworkSampler, input.textureCoordinate);
    return mix(previousColor, currentColor, uniforms.crossfadeProgress);
}

// Music's rotation matrix: the first column is (cos, -sin), so a positive
// angle turns clockwise in the y-up clip space.
float4x4 nowPlayingClockwiseRotation(float angle) {
    float rotationCosine = cos(angle);
    float rotationSine = sin(angle);
    return float4x4(
        float4(rotationCosine, -rotationSine, 0.0, 0.0),
        float4(rotationSine, rotationCosine, 0.0, 0.0),
        float4(0.0, 0.0, 1.0, 0.0),
        float4(0.0, 0.0, 0.0, 1.0)
    );
}

// RotatingArtworkRenderer vertex:
// position = skew × view' × model × rotation(time / timeScale) × vertex,
// where view' also turns with the reference instance's angle when one is set.
vertex NowPlayingRotationVertexOutput nowPlayingRotationVertex(
    const device NowPlayingQuadVertex *vertices [[buffer(0)]],
    constant NowPlayingBackdropUniforms &uniforms [[buffer(1)]],
    uint vertexIdentifier [[vertex_id]],
    uint instanceIdentifier [[instance_id]]
) {
    NowPlayingQuadVertex quadVertex = vertices[vertexIdentifier];
    NowPlayingRotationInstance instance = uniforms.rotationInstances[instanceIdentifier];
    float angularTime = uniforms.time * (M_PI_F * 2.0);

    float4x4 viewMatrix = uniforms.viewMatrix;
    if (instance.rotationReferenceInstance >= 0) {
        float referenceTimeScale = uniforms.rotationInstances[instance.rotationReferenceInstance].timeScale;
        viewMatrix = viewMatrix * nowPlayingClockwiseRotation(angularTime / referenceTimeScale);
    }

    float spectrumMix = mix(uniforms.spectrum.x, uniforms.spectrum.y, 0.1);
    float skew = 1.0 + 0.33 * spectrumMix * spectrumMix;
    float4x4 skewMatrix = float4x4(
        float4(skew, 0.0, 0.0, 0.0),
        float4(0.0, skew, 0.0, 0.0),
        float4(0.0, 0.0, 1.0, 0.0),
        float4(0.0, 0.0, 0.0, 1.0)
    );
    float4x4 transform = skewMatrix * viewMatrix * instance.modelMatrix
        * nowPlayingClockwiseRotation(angularTime / instance.timeScale);

    NowPlayingRotationVertexOutput output;
    output.position = transform * float4(quadVertex.position, 0.0, 1.0);
    output.textureCoordinate = quadVertex.textureCoordinate;
    output.instanceIdentifier = instanceIdentifier;
    return output;
}

// RotatingArtworkRenderer fragment: darken (a little more per instance),
// contrast and saturate in gamma space. Values may leave 0...1; the half-float
// canvas keeps them until the LUT stage clamps.
fragment float4 nowPlayingRotationFragment(
    NowPlayingRotationVertexOutput input [[stage_in]],
    texture2d<float> artworkTexture [[texture(0)]],
    constant NowPlayingBackdropUniforms &uniforms [[buffer(0)]]
) {
    constexpr sampler artworkSampler(address::clamp_to_edge, filter::linear);
    float3 color = artworkTexture.sample(artworkSampler, input.textureCoordinate).rgb;

    float darken = uniforms.darken + float(input.instanceIdentifier) * 0.0075;
    color = mix(color, float3(0.0), darken);
    color = (color - 0.5) * (1.0 + uniforms.spectrum.x * 0.076) + 0.5;

    float saturation = uniforms.saturation + uniforms.spectrum.z * 0.166;
    float3x3 saturationMatrix = float3x3(
        float3(0.213 + 0.787 * saturation, 0.213 - 0.213 * saturation, 0.213 - 0.213 * saturation),
        float3(0.715 - 0.715 * saturation, 0.715 + 0.285 * saturation, 0.715 - 0.715 * saturation),
        float3(0.072 - 0.072 * saturation, 0.072 - 0.072 * saturation, 0.072 + 0.928 * saturation)
    );
    return float4(saturationMatrix * color, 1.0);
}

// PinchRenderer vertex: blend the source and destination surfaces by the mesh
// progress, then blend that against the unwarped grid by pinchMix.
vertex NowPlayingMeshVertexOutput nowPlayingPinchVertex(
    const device ArtworkBackdropMeshVertex *vertices [[buffer(0)]],
    constant NowPlayingBackdropUniforms &uniforms [[buffer(1)]],
    uint vertexIdentifier [[vertex_id]]
) {
    ArtworkBackdropMeshVertex meshVertex = vertices[vertexIdentifier];
    float2 warpedPosition = mix(
        meshVertex.clipSpacePosition,
        meshVertex.destinationClipSpacePosition,
        uniforms.meshProgress
    );
    float2 plainPosition = (meshVertex.textureCoordinate - 0.5) * (2.0 + 0.5 * (1.0 - uniforms.pinchMix));
    float2 position = mix(plainPosition, warpedPosition, uniforms.pinchMix);

    NowPlayingMeshVertexOutput output;
    output.position = float4(position, 0.0, 1.0);
    output.textureCoordinate = meshVertex.textureCoordinate;
    return output;
}

float nowPlayingGradingHueWeight(float hue, constant NowPlayingColorGrading &grading) {
    return clamp((grading.falloffEnd - hue) / (grading.falloffEnd - grading.plateauEnd), 0.0, 1.0);
}

// Analytic stand-in for Music's BackdropLUT: identity except for saturated
// reds and blues, which lose part of their dominant channel and darken their
// secondary channel most between the primary and the neighbouring hue.
float3 nowPlayingGradeColor(float3 color, constant NowPlayingColorGrading &grading) {
    float minimumComponent = min(color.r, min(color.g, color.b));
    float3 graded = color;

    if (color.r >= color.g && color.r >= color.b) {
        float chroma = color.r - minimumComponent;
        float secondary = max(color.g, color.b);
        float hue = chroma > 0.0001 ? (secondary - minimumComponent) / chroma : 0.0;
        float weight = nowPlayingGradingHueWeight(hue, grading);
        float reduction = grading.redStrength * chroma * weight;
        graded += reduction * float3(-1.0, grading.redSpill, grading.redSpill);
        float secondaryReduction = grading.secondaryDarkening * chroma * hue * (1.0 - hue) * 4.0 * weight;
        if (color.g >= color.b) {
            graded.g -= secondaryReduction * color.g;
        } else {
            graded.b -= secondaryReduction * color.b;
        }
    }

    if (color.b >= color.r && color.b >= color.g) {
        float chroma = color.b - minimumComponent;
        float secondary = max(color.r, color.g);
        float hue = chroma > 0.0001 ? (secondary - minimumComponent) / chroma : 0.0;
        float weight = nowPlayingGradingHueWeight(hue, grading);
        float reduction = grading.blueStrength * chroma * weight;
        graded += reduction * float3(grading.blueSpill, grading.blueSpill, -1.0);
        float secondaryReduction = grading.secondaryDarkening * chroma * hue * (1.0 - hue) * 4.0 * weight;
        if (color.r >= color.g) {
            graded.r -= secondaryReduction * color.r;
        } else {
            graded.g -= secondaryReduction * color.g;
        }
    }

    return clamp(graded, 0.0, 1.0);
}

// PinchRenderer fragment: undo the premultiplied darkening the blur pulled in
// from the transparent canvas edge, lift towards white, then grade. Music
// samples a 32³ LUT here, whose sampler clamps the colour to 0...1 first.
fragment float4 nowPlayingPinchFragment(
    NowPlayingMeshVertexOutput input [[stage_in]],
    texture2d<float> blurredCanvasTexture [[texture(0)]],
    constant NowPlayingBackdropUniforms &uniforms [[buffer(0)]]
) {
    constexpr sampler canvasSampler(address::clamp_to_edge, filter::linear);
    float4 canvas = blurredCanvasTexture.sample(canvasSampler, input.textureCoordinate);
    float3 color = canvas.rgb / max(canvas.a, 0.0001);
    color = mix(color, float3(1.0), uniforms.whiteMix);
    color = clamp(color, 0.0, 1.0);
    float3 graded = nowPlayingGradeColor(color, uniforms.colorGrading);
    color = mix(color, graded, uniforms.colorGrading.mix);

    // Added for Lyric Fever (not in LyricsX), replacing Apple's colour grade: a mild contrast
    // curve about a mid grey, so the soft shapes of the backdrop stand out from each other.
    const float contrastPivot = 0.42, contrast = 1.25;
    color = clamp((color - contrastPivot) * contrast + contrastPivot, 0.0, 1.0);

    // Also added for Lyric Fever: cap how colourful the backdrop can get. The saturation boost and
    // the contrast curve push a vivid cover (hot pink, pure blue, neon green) to fully saturated
    // colour, which is readable but garish. Chroma (the spread between the largest and smallest
    // channel, in gamma space) is compressed softly above the knee and can never reach the
    // ceiling, keeping hue and the brightest channel. Muted and dark colours are below the knee
    // and untouched, so ordinary covers keep their look.
    const float chromaKnee = 0.45, chromaCeiling = 0.70;
    float brightest = max(color.r, max(color.g, color.b));
    float chroma = brightest - min(color.r, min(color.g, color.b));
    float cappedChroma = chroma <= chromaKnee ? chroma
        : chromaKnee + (chromaCeiling - chromaKnee) * (1.0 - exp(-(chroma - chromaKnee) / (chromaCeiling - chromaKnee)));
    color = brightest - (brightest - color) * (chroma > 1e-5 ? cappedChroma / chroma : 1.0);

    // Also added for Lyric Fever: keep the white lyrics readable whatever the cover. The relative
    // luminance is compressed in linear light so it can never rise above 0.26, which is 3.4:1
    // against white text (the 3:1 that large bold text needs). Colours below the knee are
    // untouched, so ordinary art keeps its look; very bright art is brought down smoothly with
    // its hue.
    float3 linearColor = pow(max(color, 0.0), 2.2);
    float luminance = dot(linearColor, float3(0.2126, 0.7152, 0.0722));
    const float knee = 0.14, ceiling = 0.26;
    float target = luminance <= knee ? luminance
        : knee + (ceiling - knee) * (1.0 - exp(-(luminance - knee) / (ceiling - knee)));
    linearColor *= luminance > 1e-5 ? target / luminance : 1.0;
    return float4(pow(linearColor, 1.0 / 2.2), 1.0);
}
