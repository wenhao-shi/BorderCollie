import BorderCollieQuota
import SwiftUI

/// A quota bar with a mark for the time left in the window.
///
/// Both values sit on the same "remaining" scale. The tinted fill always starts
/// at the leading edge and its length is the quota left; the vertical mark is
/// the time left. Reading it:
///
/// - fill reaches past the mark: more quota than time left — under pace;
/// - fill stops short of the mark: quota will run out before the window resets
///   at the current rate.
///
/// Without a known time left (unknown window or reset, or a stale tier) there is
/// no mark. Drawn rather than a native `ProgressView`, which cannot show one;
/// shared by the window and the menu bar so both read alike.
struct QuotaProgressBar: View {
    let limit: UsageLimitDisplay

    @Environment(\.controlSize) private var controlSize

    var body: some View {
        // Time left moves with the clock, not with refreshes; a minute is finer
        // than one pixel of a seven-day bar and coarse enough to cost nothing.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let timeRemaining = limit.timeRemainingPercentage(now: context.date)

            MarkedBar(
                usage: limit.remainingPercentage / 100,
                time: timeRemaining.map { $0 / 100 },
                tint: limit.remainingPercentage.quotaTint
            )
            .frame(height: controlSize == .small || controlSize == .mini ? 5 : 6)
            .animation(.smooth(duration: 0.28), value: limit.remainingPercentage)
            .help(timeRemaining.map(Self.helpText) ?? "")
            .accessibilityElement()
            .accessibilityValue(Self.accessibilityText(for: limit, timeRemaining: timeRemaining))
        }
    }

    static func helpText(timeRemaining: Double) -> String {
        "\(Int(timeRemaining.rounded()))% of the window's time left"
    }

    static func accessibilityText(for limit: UsageLimitDisplay, timeRemaining: Double?) -> String {
        var text = "\(limit.percentageText) remaining"
        if let timeRemaining {
            text += ", \(helpText(timeRemaining: timeRemaining))"
        }
        return text
    }
}

private struct MarkedBar: View {
    /// Fractions in 0...1.
    let usage: Double
    let time: Double?
    let tint: Color

    private let markWidth: CGFloat = 2
    /// Clear space either side of the mark, so it reads on fill and track alike.
    private let markGap: CGFloat = 1.5
    /// How far the mark extends above and below the bar.
    private let markOverhang: CGFloat = 2

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let markX: CGFloat? = time.map { time in
                min(max(width * CGFloat(time) - markWidth / 2, 0), width - markWidth)
            }

            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)

                if usage > 0 {
                    // Never narrower than a dot: a little quota left must not
                    // look like none.
                    Capsule()
                        .fill(tint)
                        .frame(width: max(width * usage, proxy.size.height))
                }
            }
            .clipShape(MarkCutout(markX: markX, markWidth: markWidth, gap: markGap))
            // An overlay, so the taller mark cannot stretch the bar.
            .overlay(alignment: .leading) {
                if let markX {
                    Capsule()
                        .fill(.primary)
                        .frame(width: markWidth, height: proxy.size.height + markOverhang * 2)
                        .offset(x: markX)
                }
            }
        }
    }
}

/// The bar's bounds minus a slot around the mark.
private struct MarkCutout: Shape {
    let markX: CGFloat?
    let markWidth: CGFloat
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        guard let markX else {
            return Path(rect)
        }
        var path = Path()
        let slotStart = markX - gap
        let slotEnd = markX + markWidth + gap
        if slotStart > 0 {
            path.addRect(CGRect(x: rect.minX, y: rect.minY, width: slotStart, height: rect.height))
        }
        if slotEnd < rect.width {
            path.addRect(CGRect(x: rect.minX + slotEnd, y: rect.minY, width: rect.width - slotEnd, height: rect.height))
        }
        return path
    }
}
