//
//  BackgroundView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-26.
//


//
//  BackgroundView.swift
//  Lyric Fever
//
//  Created by Avi Wadhwa on 2025-07-19.
//
import SwiftUI
import Combine

struct BackgroundView: View {
    @Binding var colors: [SwiftUI.Color]
    @Binding var timer: Publishers.Autoconnect<Timer.TimerPublisher>
    @Binding var points: ColorSpots

    static let animationDuration: Double = 20
    @State var bias: Float = 0.002
    @State var power: Float = 2.5
    @State var noise: Float = 2

    // The gradient shader does an 8-point loop with pow()/length() per pixel, so running
    // it at full Retina resolution every animated frame is the actual GPU cost here, not
    // the animation itself. The shader's UVs are already resolution-independent (points
    // are UnitPoint-relative), so rendering it at a fraction of the real size and letting
    // the GPU upscale the cached result can look identical for a soft ambient background --
    // it's the same moving blobs, just computed over far fewer pixels. But the shader's
    // blob edges are fairly sharp (no blur of its own), so downsampling too aggressively
    // and upscaling with no blur just shows the upscale artifacts directly -- blocky, not
    // soft. A gentler downsample plus a small blur baked in at the low resolution (cheap,
    // since it runs over the same tiny pixel count) hides that and reads as intentionally
    // soft instead of pixelated.
    private static let downsampleFactor: CGFloat = 6
    private static let lowResBlurRadius: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let fullSize = geo.size
            let renderSize = CGSize(
                width:  max(1, fullSize.width  / Self.downsampleFactor),
                height: max(1, fullSize.height / Self.downsampleFactor)
            )
            ZStack(alignment: .topLeading) {
                MulticolorGradient(
                    points: points,
                    bias: bias,
                    power: power,
                    noise: noise
                )
                .frame(width: renderSize.width, height: renderSize.height)
                .blur(radius: Self.lowResBlurRadius)
                // Forces this subtree (gradient + blur) to rasterize into its own small,
                // Metal-backed layer at renderSize -- the scaleEffect below then just
                // stretches that cached texture, rather than re-running any of this at
                // the larger size.
                .drawingGroup()
                .scaleEffect(
                    x: fullSize.width  / renderSize.width,
                    y: fullSize.height / renderSize.height,
                    anchor: .topLeading
                )
            }
            .frame(width: fullSize.width, height: fullSize.height, alignment: .topLeading)
        }
        .onAppear {
            retarget(duration: BackgroundView.animationDuration/4)
        }
        .onChange(of: colors) {
            print("change color called")
            retarget(duration: BackgroundView.animationDuration/4)
        }
        .onReceive(timer) { _ in
            retarget(duration: BackgroundView.animationDuration)
        }
    }

    private func retarget(duration: Double) {
        withAnimation(.easeInOut(duration: duration)) {
            points = colors.map { .random(withColor: $0) }
        }
    }
}
