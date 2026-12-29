// BandColumn.swift — one band's stacked controls:
//   [ Frequency input ]
//   [ vertical slider ] with dB tick marks
//   [ dB input       ]
//   [ Q input        ]
//
// docs/ui-design.md §"EQ band editor"

import SwiftUI

struct BandColumn: View {
    @Binding var band: Band
    /// Set by BandEditorView from the height it has.
    let sliderHeight: CGFloat

    /// Column width — tightened so more bands fit at typical window sizes.
    /// Text-field cells inside are narrower still (text is centered).
    static let columnWidth: CGFloat = 44
    static let minSliderHeight: CGFloat = 220
    /// Taller adds nothing; a tall window gives the rest to the bottom panel.
    static let maxSliderHeight: CGFloat = 290
    static let cellHeight: CGFloat = 22
    static let textFieldWidth: CGFloat = 40   // slightly narrower than the column

    var body: some View {
        VStack(spacing: 4) {
            // Frequency (Hz)
            TextField("", value: $band.frequencyHz,
                      format: .number.precision(.fractionLength(0)))
                .modifier(BandCell())

            // Vertical gain slider (−12 to +12 dB, 5 tick marks: ±12, ±6, 0)
            VerticalSlider(value: $band.gainDb, range: -12...12, tickCount: 5)
                .frame(width: Self.columnWidth, height: sliderHeight)

            // Gain in dB
            TextField("", value: $band.gainDb,
                      format: .number.precision(.fractionLength(1)))
                .modifier(BandCell())

            // Q factor
            TextField("", value: $band.q,
                      format: .number.precision(.fractionLength(2)))
                .modifier(BandCell())
        }
    }
}

/// Look of one number box in a band column. Drawn by hand instead of
/// `.roundedBorder`: the system style reserves about 9 pt of padding on each
/// side, which clipped "4.32" and "4,064" in a 40 pt box. Plain style leaves
/// the whole width to the text.
private struct BandCell: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .multilineTextAlignment(.center)
            .font(.caption)
            .padding(.horizontal, 2)
            .frame(width: BandColumn.textFieldWidth, height: BandColumn.cellHeight)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.quaternary))
    }
}
