import SwiftUI

/// Determinate circular progress indicator for modpack installs and imports.
struct CircularProgressRing: View {
    let progress: Double
    var size: CGFloat = 34
    var lineWidth: CGFloat = 3.5
    var showPercentage: Bool = true

    private var clampedProgress: Double {
        min(max(progress, 0), 1)
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.22), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: clampedProgress)
                .stroke(
                    Color.accentColor,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.2), value: clampedProgress)

            if showPercentage {
                Text("\(Int((clampedProgress * 100).rounded()))%")
                    .font(.system(size: max(9, size * 0.27), weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .accessibilityValue("\(Int((clampedProgress * 100).rounded())) percent")
    }
}
