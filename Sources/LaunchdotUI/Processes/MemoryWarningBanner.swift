import LaunchdotCore
import SwiftUI

struct MemoryWarningBanner: View {
    let warning: MemoryWarning

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(
                "Flutter tooling uses \(MemoryFormat.string(warning.usedBytes)), above the \(MemoryFormat.string(warning.limitBytes)) limit",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.callout.weight(.medium))
            .foregroundStyle(.orange)
            if !warning.suggestions.isEmpty {
                Text("Consider stopping: \(suggestionText)")
                    .font(.caption)
                    .foregroundStyle(Palette.muted.color)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private var suggestionText: String {
        warning.suggestions
            .map { "\($0.kind.title) (\(MemoryFormat.string($0.residentBytes)))" }
            .joined(separator: ", ")
    }
}
