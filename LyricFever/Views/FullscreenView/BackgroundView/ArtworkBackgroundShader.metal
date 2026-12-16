//
//  ArtworkBackgroundShader.metal
//  Lyric Fever
//
//  Rotating copies of the album art, graded for punch, blurred, then drawn through a
//  slowly flowing mesh so the colour fields bend into long curves.
//

#include <metal_stdlib>
using namespace metal;

struct ArtworkSprite {
    float2 center;      // in clip space
    float2 halfSize;    // fraction of the longer side
    float  angle;
    float  alpha;
    float  aspect;      // width / height
    float  mixAmount;   // crossfade between previous and current art
};

struct ArtworkVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex ArtworkVertexOut artworkSpriteVertex(uint vid [[vertex_id]],
                                            constant ArtworkSprite &s [[buffer(0)]]) {
    float2 corner = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
    float c = cos(s.angle), n = sin(s.angle);
    float2 p = float2(c * corner.x - n * corner.y, n * corner.x + c * corner.y) * s.halfSize;
    // keep the sprite square on a non-square target
    p *= s.aspect > 1.0 ? float2(1.0, s.aspect) : float2(1.0 / s.aspect, 1.0);
    ArtworkVertexOut out;
    out.position = float4(s.center + p, 0, 1);
    out.uv = corner * float2(0.5, -0.5) + 0.5;
    return out;
}

fragment half4 artworkSpriteFragment(ArtworkVertexOut in [[stage_in]],
                                     constant ArtworkSprite &s [[buffer(0)]],
                                     texture2d<half> previous [[texture(0)]],
                                     texture2d<half> current [[texture(1)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    half3 color = mix(previous.sample(smp, in.uv).rgb, current.sample(smp, in.uv).rgb, half(s.mixAmount));
    // Grade in gamma space, darken first and then saturate hard (Apple Music's order), into a
    // half-float target that keeps the out-of-range values until the final pass.
    color *= 0.58h;
    half luma = dot(color, half3(0.2126h, 0.7152h, 0.0722h));
    color = mix(half3(luma), color, 2.4h);
    // soft circular edge, so overlapping copies don't show hard corners
    float edge = 1.0 - smoothstep(0.65, 1.0, length(in.uv * 2.0 - 1.0));
    return half4(color, half(edge * s.alpha));
}

// A grid drawn as plain triangles, its vertices pushed around by a slow flow field. The
// texture coordinate stays on the grid, so the image is stretched and folded into curves.
vertex ArtworkVertexOut artworkMeshVertex(uint vid [[vertex_id]],
                                          constant float &time [[buffer(0)]]) {
    constexpr uint n = 48;
    const uint2 corners[6] = { uint2(0, 0), uint2(1, 0), uint2(0, 1), uint2(1, 0), uint2(1, 1), uint2(0, 1) };
    uint cell = vid / 6;
    uint2 offset = corners[vid % 6];
    float2 g = float2(float(cell % n + offset.x), float(cell / n + offset.y)) / float(n);
    float2 p = g * 2.0 - 1.0;
    float t = time;
    // swirl the middle, more strongly near the centre
    float swirl = 1.2 * exp(-dot(p, p) * 1.5) * sin(t * 0.13 + 0.6);
    float c = cos(swirl), sn = sin(swirl);
    p = float2(c * p.x - sn * p.y, sn * p.x + c * p.y);
    // long, slow waves that feed into each other
    float2 d = float2(sin(p.y * 2.6 + t * 0.17 + sin(p.x * 1.9 - t * 0.11) * 1.4),
                      cos(p.x * 2.2 - t * 0.14 + sin(p.y * 1.7 + t * 0.09) * 1.2));
    // the grid is drawn larger than the screen so the edges never pull into view
    p = p * 1.6 + 0.26 * d;
    ArtworkVertexOut out;
    out.position = float4(p, 0, 1);
    out.uv = float2(g.x, 1.0 - g.y);
    return out;
}

fragment half4 artworkFinalFragment(ArtworkVertexOut in [[stage_in]],
                                    texture2d<half> source [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    half3 color = source.sample(smp, in.uv).rgb;
    // blurring averages the colours back towards grey, so push them out again
    half blurredLuma = dot(color, half3(0.2126h, 0.7152h, 0.0722h));
    color = mix(half3(blurredLuma), color, 1.55h);
    color = (color - 0.4h) * 1.1h + 0.4h;
    // a floor, so the darkest parts never go black
    color = mix(color, half3(1.0h), 0.06h);
    color = saturate(color);
    // Keep white lyrics readable whatever the art: compress the relative luminance (in linear light)
    // so it can never rise above 0.165, which is 4.8:1 against white text. Colours below the knee are
    // untouched, so dark art keeps its full punch; bright art is brought down smoothly with its hue.
    float3 lin = pow(float3(color), 2.2);
    float lum = dot(lin, float3(0.2126, 0.7152, 0.0722));
    const float knee = 0.08, ceiling = 0.165;
    float target = lum <= knee ? lum : knee + (ceiling - knee) * (1.0 - exp(-(lum - knee) / (ceiling - knee)));
    lin *= lum > 1e-5 ? target / lum : 1.0;
    color = half3(pow(lin, 1.0 / 2.2));
    // dither against banding
    float grain = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715))));
    color += half((grain - 0.5) / 255.0);
    return half4(color, 1);
}
