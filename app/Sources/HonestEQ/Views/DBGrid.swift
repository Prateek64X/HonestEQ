// DBGrid.swift
//
// Continuous horizontal grid lines drawn BEHIND the band sliders — same
// reference pattern every pro EQ uses (FabFilter Pro-Q, Ableton EQ Eight,
// Logic's Channel EQ). Users read their EQ curve as the "shape" of thumbs
// relative to these lines rather than needing per-slider tick marks.
//
// Lines shown: 0 dB (prominent), ±3, ±6, ±9, ±12 dB (subtle). Draws over
// full band-area width, aligned to the vertical slider track.

import SwiftUI

struct DBGrid: View {
    /// Height of the vertical slider portion this grid overlays.
    let height: CGFloat
    /// Distance from the slider's ends to the thumb's centre at +12 and
    /// −12 dB, for NSSlider (controlSize .small). It does not depend on the
    /// slider's height. On macOS 26 the thumb is 20 pt tall and its travel is
    /// centred; macOS 14 was measured with 0 dB a hair below the centre.
    static let thumbPaddingTop: CGFloat = {
        if #available(macOS 26, *) { return 10 } else { return 12 }
    }()
    static let thumbPaddingBottom: CGFloat = 20 - thumbPaddingTop

    /// Vertical position of a dB value inside a slider area of `height`.
    /// The one place this is computed: grid lines here and the dB scale
    /// labels in BandEditorView both call it, so they cannot drift apart.
    static func y(forDb dB: Int, height: CGFloat) -> CGFloat {
        let usable = height - thumbPaddingTop - thumbPaddingBottom
        return thumbPaddingTop + usable * CGFloat(12 - dB) / 24.0   // +12 top, −12 bottom
    }

    // dB values with visible grid lines. Order: top of scale → bottom.
    private let stops: [(dB: Int, prominent: Bool)] = [
        (12, false),
        ( 9, false),
        ( 6, false),
        ( 3, false),
        ( 0, true),   // 0 dB — anchor line, more visible
        (-3, false),
        (-6, false),
        (-9, false),
        (-12, false),
    ]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(0..<stops.count, id: \.self) { i in
                    let s = stops[i]
                    line(prominent: s.prominent)
                        .frame(width: geo.size.width)
                        .position(x: geo.size.width / 2,
                                  y: Self.y(forDb: s.dB, height: geo.size.height))
                }
            }
        }
        .frame(height: height)
        // Not interactive — grid never blocks slider drags.
        .allowsHitTesting(false)
    }

    private func line(prominent: Bool) -> some View {
        Rectangle()
            .fill(prominent
                  ? Color.primary.opacity(0.25)
                  : Color.secondary.opacity(0.10))
            .frame(height: prominent ? 1 : 0.5)
    }
}
