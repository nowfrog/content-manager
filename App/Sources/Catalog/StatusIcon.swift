import SwiftUI

/// A status's icon in its color, beside its name.
struct StatusDot: View {
    let status: ItemStatus

    var body: some View {
        Image(systemName: status.systemImage)
            .foregroundStyle(status.color)
            .accessibilityHidden(true)
    }
}
