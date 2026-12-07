import SwiftUI

/// Single download transfer row with progress bar and cancel/retry actions.
struct DownloadProgressRow: View {
    let item: DownloadItem
    var canRetry = true
    let onCancel: () -> Void
    let onRetry: () -> Void

    var body: some View {
        SurfaceCard {
            VStack(alignment: .leading, spacing: BlocksmithSpacing.xs) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.headline)
                            .lineLimit(1)

                        Text(item.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    StatusBadge(
                        text: item.status.displayLabel,
                        tint: statusTint
                    )

                    if item.status.isActive {
                        Button(action: onCancel) {
                            Image(systemName: "xmark.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("Cancel installation")
                        .accessibilityLabel("Cancel installation")
                    } else if item.status.isFailed || item.status == .cancelled {
                        Button(action: onRetry) {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .disabled(!canRetry)
                        .help("Retry installation (verified files are reused)")
                        .accessibilityLabel("Retry installation")
                    }
                }

                ProgressView(value: item.progress)
                    .progressViewStyle(.linear)

                HStack {
                    Text(byteProgressText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Spacer()

                    Text("\(Int(item.progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var statusTint: Color {
        switch item.status {
        case .queued: .secondary
        case .downloading, .verifying: .accentColor
        case .completed: .green
        case .failed: .red
        case .cancelled: .orange
        }
    }

    private var byteProgressText: String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        let received = formatter.string(fromByteCount: item.bytesReceived)
        if let totalBytes = item.totalBytes {
            let total = formatter.string(fromByteCount: totalBytes)
            return "\(received) / \(total)"
        }
        return received
    }
}
