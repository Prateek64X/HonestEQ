// PasteProfileSheet.swift — the Paste Profile dialog.
// Plan: docs/paste-profile-plan.md

import SwiftUI
import AppKit

struct PasteProfileSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var kind: ProfileFormat = .honestEQ
    @State private var name = ""
    @State private var saveError: String? = nil
    @FocusState private var editorFocused: Bool

    /// A paste adds many characters in one change; typing adds one.
    private static let pasteThreshold = 8

    var body: some View {
        let pasted = ImportedProfile.inspect(text)
        let hasText = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let typedName = !name.trimmingCharacters(in: .whitespaces).isEmpty
        let nameProblem = state.profileNameProblem(name)

        VStack(alignment: .leading, spacing: 12) {
            Text("Paste Profile")
                .font(.headline)

            // File type dropdown: "Name (.extension)". Set automatically on
            // a paste. Both formats are read by the same reader, so the
            // choice only says what the text is and shows how to write it.
            // The format itself is shown by the example in the empty box.
            Picker("File type:", selection: $kind) {
                ForEach(ProfileFormat.allCases) { Text($0.menuTitle).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()

            ZStack {
                TextEditor(text: $text)
                    .font(.system(.caption, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                if text.isEmpty {
                    // Icon, prompt, a gap, then an example of the format
                    // selected above. Tab puts the example into the box.
                    VStack(alignment: .leading, spacing: 0) {
                        // Icon and prompt: centered.
                        VStack(spacing: 6) {
                            Image(systemName: "clipboard")
                                .font(.system(size: 24))
                            Text(kind.pastePrompt)
                                .font(.callout)
                        }
                        .frame(maxWidth: .infinity)
                        // Example: left aligned, as the text will be.
                        Text("Example — \(kind.rawValue):")
                            .font(.caption)
                            .padding(.top, 16)
                        Text(kind.pasteExample)
                            .font(.system(.caption, design: .monospaced))
                            .padding(.top, 10)
                    }
                    .foregroundStyle(.tertiary)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .allowsHitTesting(false)   // clicks go to the text box
                }
            }
            .frame(height: 290)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))

            // What was read.
            if hasText {
                if let problem = pasted.problem {
                    Text(problem)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(pasted.profile.bands.count) bands, preamp \(pasted.profile.preampDb.formatted(.number.precision(.fractionLength(0...2)))) dB")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !pasted.ignored.isEmpty {
                            Text("\(pasted.ignored.count) line\(pasted.ignored.count == 1 ? "" : "s") not supported and left out")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .help(pasted.ignored.prefix(12).joined(separator: "\n"))
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Name")
                    TextField("Profile name", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
                if let message = saveError ?? (typedName ? nameProblem : nil) {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                } else if typedName {
                    Text("File: \(Profile.fileName(forTitle: name)).txt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            HStack {
                Button("Paste from Clipboard") {
                    if let clip = NSPasteboard.general.string(forType: .string) { text = clip }
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add Profile") {
                    saveError = state.addImportedProfile(named: name, from: pasted)
                    if saveError == nil { dismiss() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(pasted.problem != nil || nameProblem != nil)
            }
        }
        .padding(16)
        .frame(width: 540)
        .onAppear { editorFocused = true }   // so Tab and ⌘V go to the text box
        .onChange(of: text) { old, new in
            saveError = nil
            // Tab in the empty box: put in the example of the selected format.
            // (The text box turns the Tab key into a tab character.)
            if old.isEmpty && new == "\t" {
                text = kind.exampleProfile
                return
            }
            // Detect only on a paste. Typed edits leave the user's choice alone.
            guard new.count - old.count >= Self.pasteThreshold else { return }
            let pasted = ImportedProfile.inspect(new)
            if let detected = pasted.kind { kind = detected }
            if let title = pasted.title, pasted.problem == nil { name = title }
        }
    }
}
