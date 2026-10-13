import SwiftUI

/// A flat menu keeps each language one selection away from the console.
struct QuickLanguageMenu: View {
    let title: String
    @Binding var selection: LanguageOption
    let options: [LanguageOption]

    var body: some View {
        Menu {
            ForEach(options) { language in
                Button {
                    selection = language
                } label: {
                    if language == selection {
                        Label(language.localizedTitle, systemImage: "checkmark")
                    } else {
                        Text(language.localizedTitle)
                    }
                }
            }
        } label: {
            AirChip(
                text: selection.localizedTitle,
                systemImage: "globe",
                tint: AirTranslateDesign.Palette.textPrimary
            )
        }
        .menuIndicator(.hidden)
        .airFocusRing(cornerRadius: 12)
        .help(title + ": " + selection.localizedTitle)
        .accessibilityLabel(title)
        .accessibilityValue(selection.localizedTitle)
    }
}
