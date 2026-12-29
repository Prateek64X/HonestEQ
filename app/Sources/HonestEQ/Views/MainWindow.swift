// MainWindow.swift — top-level layout.
// docs/ui-design.md §"Main window — expanded/collapsed"

import SwiftUI

struct MainWindow: View {
    @EnvironmentObject var state: AppState
    @State private var showSidebar = false   // v1 defaults collapsed; toggle via toolbar

    /// Bottom panel height the user dragged to. 0 = as tall as its content.
    @AppStorage("bottomPanelHeight") private var chosenPanelHeight = 0.0
    /// Height during a drag, nil otherwise.
    @State private var dragPanelHeight: CGFloat? = nil
    @State private var panelHeights = PanelHeights()
    /// Height the panel has on screen. Less than chosen in a short window,
    /// more in a tall one.
    @State private var shownPanelHeight: CGFloat = 0

    private var wantedPanelHeight: CGFloat {
        dragPanelHeight
            ?? (chosenPanelHeight > 0 ? CGFloat(chosenPanelHeight) : panelHeights.content)
    }

    var body: some View {
        HSplitView {
            mainContent
                .frame(minWidth: 640)

            if showSidebar {
                DevicesSidebar()
                    .frame(minWidth: 260, idealWidth: 300, maxWidth: 380)
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showSidebar.toggle()
                    }
                } label: {
                    Label(showSidebar ? "Hide Sidebar" : "Show Sidebar",
                          systemImage: "sidebar.right")
                }
            }
        }
    }

    private var mainContent: some View {
        VStack(spacing: 12) {
            TopControlsView()
            Divider()
            BottomPanelSplit(wantedPanelHeight: wantedPanelHeight, spacing: 12) {
                BandEditorView()
                PanelDivider(shownHeight: shownPanelHeight,
                             dragHeight: $dragPanelHeight,
                             chosenHeight: $chosenPanelHeight)
                ProfileSection(showSidebar: $showSidebar, heights: $panelHeights)
                    .frame(minHeight: panelHeights.minimum, maxHeight: .infinity, alignment: .top)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownPanelHeight = $0 }
            }
        }
        // 12 pt on top matches the stack spacing, so the controls row has
        // equal space above and below. Sides and bottom are 16 pt.
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
    }
}
