// ImportProfilePanel.swift — the macOS file picker for Import Profile, with a
// "File type" menu under the file list. Plan: docs/paste-profile-plan.md

import AppKit
import UniformTypeIdentifiers

@MainActor
enum ImportProfilePanel {
    /// One entry of the File type menu.
    private struct Choice {
        let title: String
        /// What can be selected; empty = any file.
        let contentTypes: [UTType]
    }

    private static var choices: [Choice] {
        let all = ProfileFormat.allCases
        let extensions = Set(all.map { ".\($0.fileExtension)" }).sorted().joined(separator: ", ")
        return [Choice(title: "All supported (\(extensions))",
                       contentTypes: Array(Set(all.flatMap(\.contentTypes))))]
            + all.map { Choice(title: $0.menuTitle, contentTypes: $0.contentTypes) }
            + [Choice(title: "All files", contentTypes: [])]
    }

    /// Keeps the panel's selectable files in step with the File type menu.
    @MainActor
    private final class TypeMenu: NSObject {
        let panel: NSOpenPanel
        let choices: [Choice]
        init(panel: NSOpenPanel, choices: [Choice]) { self.panel = panel; self.choices = choices }
        @objc func changed(_ sender: NSPopUpButton) {
            panel.allowedContentTypes = choices[sender.indexOfSelectedItem].contentTypes
        }
    }

    /// Shows the picker. Returns the chosen file, or nil if the user
    /// cancelled. The format is detected from the file's contents.
    static func run() -> URL? {
        let choices = self.choices
        let panel = NSOpenPanel()
        panel.title = "Import Profile"
        panel.message = "Choose a profile file to add to HonestEQ."
        panel.prompt = "Import"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = choices[0].contentTypes

        let menu = TypeMenu(panel: panel, choices: choices)
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: choices.map(\.title))
        popup.target = menu
        popup.action = #selector(TypeMenu.changed(_:))

        let row = NSStackView(views: [NSTextField(labelWithString: "File type:"), popup])
        row.orientation = .horizontal
        row.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        panel.accessoryView = row
        panel.isAccessoryViewDisclosed = true

        return panel.runModal() == .OK ? panel.url : nil
    }
}
