import LevisprCore
import Observation
import SwiftUI

@MainActor
@Observable
public final class FloatingPillViewModel {
    public var state: PillDisplayState = .hidden
    public var rmsLevel: Float = 0.0
    public var waveformSamples: [Float] = Array(repeating: 0.08, count: 24)
    public var onRetry: (() -> Void)?
    public var onCancel: (() -> Void)?
    public var onStopHandsFree: (() -> Void)?

    public init() {}

    public func pushAudioLevel(_ rms: Float) {
        let normalized = min(max(rms * 4.5, 0.06), 1.0)
        rmsLevel = normalized
        waveformSamples.removeFirst()
        waveformSamples.append(normalized)
    }

    public func resetWaveform() {
        rmsLevel = 0.0
        waveformSamples = Array(repeating: 0.08, count: 24)
    }
}

public struct FloatingPillView: View {
    @Bindable var model: FloatingPillViewModel

    public init(model: FloatingPillViewModel) {
        self.model = model
    }

    public var body: some View {
        Group {
            switch model.state {
            case .hidden:
                EmptyView()
            case .listening(let badge, let isHandsFree, let isCommandMode):
                listeningBody(badge: badge, isHandsFree: isHandsFree, isCommandMode: isCommandMode)
            case .processing(let badge):
                processingBody(badge: badge)
            case .error(let message, let canRetry):
                errorBody(message: message, canRetry: canRetry)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule(style: .continuous)
                        .fill(Color.black.opacity(0.68))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                )
        )
        .shadow(color: Color.black.opacity(0.35), radius: 14, x: 0, y: 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var borderColor: Color {
        switch model.state {
        case .listening(_, _, let isCommandMode):
            return isCommandMode ? Color.purple.opacity(0.75) : Color.white.opacity(0.22)
        case .processing:
            return Color.cyan.opacity(0.55)
        case .error:
            return Color.red.opacity(0.75)
        case .hidden:
            return Color.clear
        }
    }

    private func listeningBody(badge: String, isHandsFree: Bool, isCommandMode: Bool) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(isCommandMode ? Color.purple : Color.red)
                .frame(width: 8, height: 8)
                .shadow(color: (isCommandMode ? Color.purple : Color.red).opacity(0.8), radius: 4)

            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let phase = timeline.date.timeIntervalSinceReferenceDate
                Canvas { context, size in
                    let bars = model.waveformSamples
                    let count = bars.count
                    let spacing: CGFloat = 2.5
                    let totalSpacing = spacing * CGFloat(count - 1)
                    let barWidth = max(2.0, (size.width - totalSpacing) / CGFloat(count))
                    let midY = size.height / 2.0

                    for index in 0..<count {
                        let base = CGFloat(bars[index])
                        let ripple = 0.08 * sin(phase * 10.0 + Double(index) * 0.45)
                        let height = max(4.0, min(size.height, size.height * (base + CGFloat(ripple))))
                        let x = CGFloat(index) * (barWidth + spacing)
                        let rect = CGRect(x: x, y: midY - height / 2.0, width: barWidth, height: height)
                        let path = Path(roundedRect: rect, cornerRadius: barWidth / 2.0)
                        let accent: Color = isCommandMode ? .purple : .cyan
                        context.fill(path, with: .color(accent.opacity(0.65 + 0.35 * Double(base))))
                    }
                }
            }
            .frame(width: 112, height: 22)

            badgePill(title: isCommandMode ? "Command" : badge, tint: isCommandMode ? .purple : .white.opacity(0.18))

            if isHandsFree {
                Button {
                    model.onStopHandsFree?()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .foregroundStyle(.white.opacity(0.9))
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .help("Stop hands-free dictation")
            }
        }
    }

    private func processingBody(badge: String) -> some View {
        HStack(spacing: 12) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { idx in
                        let scale = 0.65 + 0.35 * sin(t * 6.0 + Double(idx) * 0.9)
                        Circle()
                            .fill(Color.cyan)
                            .frame(width: 6, height: 6)
                            .scaleEffect(scale)
                    }
                }
            }
            .frame(width: 30)

            Text("Transcribing…")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))

            badgePill(title: badge, tint: .cyan.opacity(0.25))
        }
    }

    private func errorBody(message: String, canRetry: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
                .font(.system(size: 13))

            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)

            if canRetry {
                Button("Retry") {
                    model.onRetry?()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
                .tint(.cyan)
            }

            Button {
                model.onCancel?()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
        }
    }

    private func badgePill(title: String, tint: Color) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white.opacity(0.95))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(tint))
    }
}
