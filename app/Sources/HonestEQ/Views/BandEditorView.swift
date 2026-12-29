// BandEditorView.swift — the EQ band grid.
// docs/ui-design.md §"EQ band editor"

import SwiftUI

struct BandEditorView: View {
    @EnvironmentObject var state: AppState
    @State private var bandCountDraft: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            grid
        }
    }

    // MARK: Header — Add / Remove / N-band input

    private var header: some View {
        HStack {
            Text("EQ Bands")
                .font(.headline)

            Spacer()

            Button {
                if !state.bands.isEmpty { state.bands.removeLast() }
            } label: {
                Image(systemName: "minus")
                    .frame(width: 14, height: 14)
            }
            .accessibilityLabel("Remove band")
            .help("Remove the last band")

            Button {
                state.bands.append(Band())
            } label: {
                Image(systemName: "plus")
                    .frame(width: 14, height: 14)
            }
            .accessibilityLabel("Add band")
            .help("Add a new band")

            HStack(spacing: 4) {
                Text("Bands:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("", text: $bandCountDraft, prompt: Text("\(state.bands.count)"))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 50)
                    .onSubmit(applyBandCount)
                    .help("Set exact band count and press Return")
            }
        }
    }

    // MARK: Grid — fixed labels on the left, scrolling band columns on the right

    /// Everything in the grid except the sliders: three rows of boxes, the 4 pt
    /// gaps between the rows, then 5 pt and the scroll bar. The bar's space
    /// stays blank while all bands fit, so nothing jumps.
    private static let heightAroundSliders = BandColumn.cellHeight * 3 + 4 * 3
        + 5 + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)

    /// The sliders take the height that is offered, within their limits. The
    /// labels, reference lines and curve all get the same slider height, so
    /// they stay lined up at any size.
    private var grid: some View {
        GeometryReader { geo in
            grid(sliderHeight: max(BandColumn.minSliderHeight,
                                   geo.size.height - Self.heightAroundSliders))
        }
        .frame(minHeight: BandColumn.minSliderHeight + Self.heightAroundSliders,
               maxHeight: BandColumn.maxSliderHeight + Self.heightAroundSliders)
        // The bar has about 3 pt of empty space on each side. With the 12 pt
        // between sections cut to 5 pt here, both gaps look like 8 pt.
        .padding(.bottom, -7)
    }

    private func grid(sliderHeight: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 8) {
            labelColumn(sliderHeight: sliderHeight)

            PersistentHorizontalScrollView {
                // Three layers, back to front:
                //  1. dB grid — horizontal reference lines (0 dB prominent)
                //  2. Response curve — cumulative frequency response of the EQ
                //  3. Band sliders — the interactive layer
                ZStack(alignment: .top) {
                    VStack(spacing: 0) {
                        Spacer().frame(height: BandColumn.cellHeight + 4)
                        DBGrid(height: sliderHeight)
                    }

                    VStack(spacing: 0) {
                        Spacer().frame(height: BandColumn.cellHeight + 4)
                        ResponseCurveView(
                            bands: state.bands,
                            preampDb: state.preampDb,
                            intensity: state.wetPercent / 100.0,
                            bypassed: state.eqStatus != .on
                        )
                        .frame(height: sliderHeight)
                        // No outer padding — ResponseCurveView applies the
                        // same thumb-padding as DBGrid internally, so both
                        // draw in one frame with the same 0 dB line.
                    }

                    HStack(alignment: .top, spacing: 2) {
                        ForEach($state.bands) { $band in
                            BandColumn(band: $band, sliderHeight: sliderHeight)
                        }
                    }
                }
                .padding(.trailing, 4)
                // Pin to the top. Otherwise the hosting view centres this
                // content in the leftover height and every row sits lower
                // than its label in labelColumn.
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity)
            .frame(height: sliderHeight + Self.heightAroundSliders)
        }
    }

    // MARK: Row labels (Freq / dB scale / dB / Q)

    private func labelColumn(sliderHeight: CGFloat) -> some View {
        // As wide as its widest label, "Freq (Hz)", so that label starts at the
        // same left edge as the "EQ Bands" title. All labels end at one edge.
        VStack(alignment: .trailing, spacing: 4) {
            // Aligns with frequency input row.
            // Short form of "Frequency (Hz)", to keep the column narrow.
            Text("Freq (Hz)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
                .frame(height: BandColumn.cellHeight)
                .padding(.trailing, 4)
                .help("Frequency (Hz)")

            // dB scale beside the sliders — matches the tick marks the
            // NSSliders render on their leading edge.
            dbScale
                .frame(width: 40, height: sliderHeight)

            // Aligns with dB row.
            Text("dB")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(height: BandColumn.cellHeight)
                .padding(.trailing, 4)
                .help("How much this band is boosted or cut.\n±3 dB = gentle\n±6 dB = strong")

            // Aligns with Q row.
            Text("Q")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(height: BandColumn.cellHeight)
                .padding(.trailing, 4)
                .help("How wide the band is. Higher Q = narrower.\n10 bands: Q = 1.41\n31 bands: Q = 4.32")
        }
    }

    private var dbScale: some View {
        // Each label is centred on the y of its grid line, from the same
        // function DBGrid draws the lines with.
        GeometryReader { geo in
            ForEach([12, 6, 0, -6, -12], id: \.self) { dB in
                scaleLabel(dB > 0 ? "+\(dB)" : dB < 0 ? "−\(-dB)" : "0", emphasized: dB == 0)
                    .frame(width: geo.size.width, alignment: .trailing)
                    .position(x: geo.size.width / 2,
                              y: DBGrid.y(forDb: dB, height: geo.size.height))
            }
        }
        .padding(.trailing, 4)
    }

    private func scaleLabel(_ text: String, emphasized: Bool = false) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(emphasized ? Color.primary : .secondary)
            .monospacedDigit()
    }

    // MARK: Band-count text field handler

    private func applyBandCount() {
        guard let n = Int(bandCountDraft.trimmingCharacters(in: .whitespaces)) else { return }
        let clamped = max(1, min(255, n))
        if clamped > state.bands.count {
            let extra = clamped - state.bands.count
            for _ in 0..<extra { state.bands.append(Band()) }
        } else if clamped < state.bands.count {
            state.bands = Array(state.bands.prefix(clamped))
        }
        bandCountDraft = ""
    }
}
