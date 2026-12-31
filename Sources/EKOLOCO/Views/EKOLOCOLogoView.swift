import SwiftUI

/// Exact vector SwiftUI match of the approved EKOLOCO logo:
/// three bold evenly-spaced concentric rings surrounding a crisp 7-bar
/// rounded waveform inside a subtle matte white-to-silver macOS squircle.
public struct EKOLOCOMark: View {
    public var size: CGFloat
    public var showSquircle: Bool

    public init(size: CGFloat = 28, showSquircle: Bool = true) {
        self.size = size
        self.showSquircle = showSquircle
    }

    public var body: some View {
        // Exact visual proportions of the 7 rounded waveform bars
        let barHeights: [CGFloat] = [0.22, 0.44, 0.72, 1.00, 0.72, 0.44, 0.22]
        let ink = showSquircle ? Color(white: 0.13) : Color.primary
        let innerScale: CGFloat = showSquircle ? 0.72 : 1.0
        let ringBase = size * innerScale
        let strokeW = max(1.1, ringBase * 0.056)

        ZStack {
            if showSquircle {
                RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(white: 0.99),
                                Color(white: 0.93)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
                            .stroke(Color.black.opacity(0.14), lineWidth: max(0.6, size * 0.024))
                    )
            }

            // Three bold, evenly-spaced concentric rings
            Circle()
                .stroke(ink, lineWidth: strokeW)
                .frame(width: ringBase * 0.94, height: ringBase * 0.94)

            Circle()
                .stroke(ink, lineWidth: strokeW)
                .frame(width: ringBase * 0.76, height: ringBase * 0.76)

            Circle()
                .stroke(ink, lineWidth: strokeW)
                .frame(width: ringBase * 0.58, height: ringBase * 0.58)

            // 7 bold rounded waveform bars inside the inner ring
            HStack(spacing: max(0.9, ringBase * 0.026)) {
                ForEach(Array(barHeights.enumerated()), id: \.offset) { _, h in
                    Capsule()
                        .fill(ink)
                        .frame(
                            width: max(1.0, ringBase * 0.044),
                            height: ringBase * 0.40 * h
                        )
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("EKOLOCO")
    }
}

/// Logo header placed at the top-left of the sidebar above the search box and all tabs.
public struct EKOLOCOLogoHeader: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 9) {
            EKOLOCOMark(size: 28, showSquircle: true)
                .shadow(color: .black.opacity(0.12), radius: 2, x: 0, y: 1)

            Text("EKOLOCO")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.primary)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .contentShape(Rectangle())
    }
}
