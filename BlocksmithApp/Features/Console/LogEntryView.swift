import SwiftUI

/// Single monospaced log row rendered in `ConsoleView`.
struct LogEntryView: View {
    let entry: ConsoleLogEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: BlocksmithSpacing.xs) {
            Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)

            StatusBadge(
                text: entry.level.title.uppercased(),
                tint: levelTint
            )
            .frame(width: 78, alignment: .leading)

            Text(entry.source)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .leading)
                .lineLimit(1)

            Text(entry.message)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, BlocksmithSpacing.xs)
    }

    private var levelTint: Color {
        switch entry.level {
        case .debug: .secondary
        case .info: .accentColor
        case .warning: .orange
        case .error: .red
        }
    }
}
