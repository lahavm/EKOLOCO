import SwiftUI

/// Compact real-time Bit-Perfect vs. Not Bit-Perfect badge shown in the player bar and Now Playing view.
public struct SignalPathBadgeView: View {
    public let report: BitPerfectReport
    @EnvironmentObject private var settings: SettingsStore

    public init(report: BitPerfectReport) {
        self.report = report
    }

    public var body: some View {
        let l = settings.l10n
        if !report.signalPath.active && !report.isLossySource {
            Text(l.signalPath)
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .foregroundColor(.secondary)
                .background(Color.secondary.opacity(0.12))
                .clipShape(Capsule())
        } else {
            let color: Color = report.isBitPerfect ? ThemePalette.localGreen : .orange
            HStack(spacing: 4) {
                Image(systemName: report.isBitPerfect ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                Text(report.isBitPerfect ? l.bitPerfect : l.notBitPerfect)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundColor(color)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
        }
    }
}

/// Click-to-inspect Signal Path popover explaining exact reasons when playback is not bit-perfect.
public struct SignalPathPopover: View {
    public let report: BitPerfectReport
    @EnvironmentObject private var settings: SettingsStore

    public init(report: BitPerfectReport) {
        self.report = report
    }

    public var body: some View {
        let l = settings.l10n
        let p = report.signalPath

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: report.isBitPerfect ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundColor(report.isBitPerfect ? ThemePalette.localGreen : .orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text(report.isBitPerfect ? l.bitPerfect : l.notBitPerfect)
                        .font(.headline)
                    Text(report.isBitPerfect ? l.untouchedPath : p.sealLabel)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Divider()

            pathRow(title: l.sourceNode, value: p.src.isEmpty ? "—" : p.src, icon: "doc.badge.gearshape")
            pathRow(title: l.processingNode, value: p.engineLabel.isEmpty ? "—" : p.engineLabel, icon: "slider.horizontal.3")
            pathRow(title: l.outputNode, value: p.output.isEmpty ? "—" : p.output, icon: "hifispeaker.fill")

            if !report.reasons.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(report.reasons, id: \.self) { reason in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "info.circle.fill")
                                .font(.caption)
                                .foregroundColor(.orange)
                                .padding(.top, 1)
                            Text(reason)
                                .font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 310)
    }

    private func pathRow(title: String, value: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .frame(width: 18)
                .foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.caption.weight(.semibold))
            }
        }
    }
}
