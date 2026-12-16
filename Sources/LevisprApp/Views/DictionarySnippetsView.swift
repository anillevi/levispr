import LevisprCore
import SwiftUI

public struct DictionarySnippetsView: View {
    @Bindable var coordinator: AppCoordinator

    @State private var newTerm = ""
    @State private var newReplacement = ""
    @State private var newCaseSensitive = false

    @State private var newTrigger = ""
    @State private var newExpansion = ""

    public var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Dictionary & Voice Snippets")
                    .font(.title2.bold())
                Text("Custom vocabulary is passed directly to Gemini `custom_vocabulary` (up to 1,000 terms) and enforced locally via deterministic replacement. Voice snippets expand spoken triggers before pasting.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            dictionarySection
            Divider()
            snippetsSection
        }
    }

    private var dictionarySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Custom Dictionary")
                    .font(.headline)
                Spacer()
                Text("\(coordinator.vocabularyEntries.count) / 1,000 terms")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                TextField("Spoken term (e.g. Levispr, GRDB)", text: $newTerm)
                    .textFieldStyle(.roundedBorder)
                TextField("Optional replacement (blank = keep term)", text: $newReplacement)
                    .textFieldStyle(.roundedBorder)
                Toggle("Case Sensitive", isOn: $newCaseSensitive)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Button("Add") {
                    coordinator.addVocabulary(
                        term: newTerm,
                        replacement: newReplacement,
                        caseSensitive: newCaseSensitive
                    )
                    newTerm = ""
                    newReplacement = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if coordinator.vocabularyEntries.isEmpty {
                Text("No custom vocabulary terms yet. Add product names, acronyms, or teammate names.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 6) {
                    ForEach(coordinator.vocabularyEntries) { entry in
                        HStack {
                            Text(entry.term)
                                .font(.subheadline.weight(.medium))
                            if !entry.replacement.isEmpty && entry.replacement != entry.term {
                                Image(systemName: "arrow.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(entry.replacement)
                                    .font(.subheadline.monospaced())
                                    .foregroundStyle(.cyan)
                            }
                            Spacer()
                            Text(entry.caseSensitive ? "Case-Sensitive" : "Canonical Casing")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Button(role: .destructive) {
                                coordinator.deleteVocabulary(entry)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                    }
                }
            }
        }
    }

    private var snippetsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Voice Snippets")
                .font(.headline)

            HStack(spacing: 8) {
                TextField("Trigger phrase (e.g. my email)", text: $newTrigger)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                TextField("Expansion text (e.g. name@domain.com)", text: $newExpansion)
                    .textFieldStyle(.roundedBorder)
                Button("Add Snippet") {
                    coordinator.addSnippet(trigger: newTrigger, expansion: newExpansion)
                    newTrigger = ""
                    newExpansion = ""
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    newTrigger.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    newExpansion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            if coordinator.snippetEntries.isEmpty {
                Text("No voice snippets yet. Example: say \"my booking link\" to expand into your calendar URL.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 6) {
                    ForEach(coordinator.snippetEntries) { snippet in
                        HStack {
                            Text("\"\(snippet.triggerPhrase)\"")
                                .font(.subheadline.weight(.semibold))
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(snippet.expansion)
                                .font(.subheadline)
                                .lineLimit(2)
                            Spacer()
                            Button(role: .destructive) {
                                coordinator.deleteSnippet(snippet)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                    }
                }
            }
        }
    }
}
