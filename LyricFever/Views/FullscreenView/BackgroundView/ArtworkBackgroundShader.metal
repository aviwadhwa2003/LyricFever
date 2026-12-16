//
//  ArtworkBackgroundShader.metal
//  Lyric Fever
//
//  Rotating, warped copies of the album art.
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
    // soft circular edge, so overlapping copies don't show hard corners
    float edge = 1.0 - smoothstep(0.65, 1.0, length(in.uv * 2.0 - 1.0));
    return half4(color, half(edge * s.alpha));
}

vertex ArtworkVertexOut artworkQuadVertex(uint vid [[vertex_id]]) {
    float2 uv = float2((vid << 1) & 2, vid & 2);
    ArtworkVertexOut out;
    out.position = float4(uv * float2(2, -2) + float2(-1, 1), 0, 1);
    out.uv = uv;
    return out;
}

fragment half4 artworkWarpFragment(ArtworkVertexOut in [[stage_in]],
                                   constant float &time [[buffer(0)]],
                                   texture2d<half> source [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::mirrored_repeat);
    float2 uv = in.uv;
    // twist around the middle
    float2 d = uv - 0.5;
    float falloff = max(0.0, 1.0 - length(d) / 0.75);
    float a = falloff * falloff * (2.2 + 0.6 * sin(time * 0.11));
    float c = cos(a), n = sin(a);
    uv = float2(c * d.x - n * d.y, n * d.x + c * d.y) + 0.5;
    // slow liquid wobble
    uv += 0.07 * float2(sin(uv.y * 5.1 + time * 0.23), cos(uv.x * 4.3 - time * 0.19));
    return source.sample(smp, uv);
}

fragment half4 artworkFinalFragment(ArtworkVertexOut in [[stage_in]],
                                    texture2d<half> source [[texture(0)]]) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    half3 color = source.sample(smp, in.uv).rgb;
    half luma = dot(color, half3(0.2126h, 0.7152h, 0.0722h));
    color = saturate(mix(half3(luma), color, 1.7h));
    // darken, more so for bright art, to keep white lyrics readable
    color *= mix(0.78h, 0.5h, saturate(luma * 1.4h));
    // dither against banding
    float grain = fract(52.9829189 * fract(dot(in.position.xy, float2(0.06711056, 0.00583715))));
    color += half((grain - 0.5) / 255.0);
    return half4(color, 1);
}
