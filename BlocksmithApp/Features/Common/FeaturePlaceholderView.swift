import SwiftUI

/// Placeholder screen for sidebar sections scheduled for later milestones.
struct FeaturePlaceholderView: View {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        ContentUnavailableView(
            title,
            systemImage: systemImage,
            description: Text(description)
        )
        .navigationTitle(title)
    }
}
