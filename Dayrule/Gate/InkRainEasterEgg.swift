import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Matrix-ish ink rain on paper — local Easter egg only (no vault / network).
/// Glyphs are fixed brand alphabet; never user titles.
struct InkRainEasterEgg: View {
    var onFinished: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var overlayOpacity: Double = 1
    @State private var isFinishing = false

    /// Fixed alphabet — never decrypted content.
    /// `nonisolated` so unit tests can read it off the main actor.
    nonisolated static let glyphs: [Character] = Array("DayruleINK01¶§æøå·•")

    private static let rainDuration: Duration = .seconds(10)
    private static let reduceMotionDuration: Duration = .seconds(1)

    var body: some View {
        let colors = DayruleColors.resolve(
            colorScheme: colorScheme,
            contrast: colorSchemeContrast,
            reduceTransparency: reduceTransparency
        )
        ZStack {
            colors.bg.opacity(0.94).ignoresSafeArea()
            if !reduceMotion {
                InkRainField(colors: colors)
            }
        }
        .opacity(overlayOpacity)
        .contentShape(Rectangle())
        .onTapGesture {
            Task { await finish() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ink rain")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Dismisses")
        .accessibilityAction(.default) {
            Task { await finish() }
        }
        .task { await runSequence() }
    }

    @MainActor
    private func runSequence() async {
        #if os(iOS)
        if !reduceMotion, DeviceFeedbackPrefs.hapticsEnabled {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        #endif
        try? await Task.sleep(for: reduceMotion ? Self.reduceMotionDuration : Self.rainDuration)
        await finish()
    }

    @MainActor
    private func finish() async {
        guard !isFinishing else { return }
        isFinishing = true
        withAnimation(Motion.fade) {
            overlayOpacity = 0
        }
        try? await Task.sleep(for: Motion.fadeDuration)
        onFinished()
    }
}

/// Falling ink columns (TimelineView + Canvas).
private struct InkRainField: View {
    var colors: DayruleColors

    private let columnCount = 14
    private let glyphs = InkRainEasterEgg.glyphs

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: false)) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let colW = size.width / CGFloat(columnCount)
                let rowH: CGFloat = 18
                let rows = Int(size.height / rowH) + 6
                for col in 0..<columnCount {
                    // Stable per-column speed / phase from index (not random each frame).
                    let speed = 42.0 + Double((col * 37) % 55)
                    let phase = Double((col * 97) % 100) / 100.0
                    let fall = (t * speed + phase * size.height).truncatingRemainder(dividingBy: size.height + 80)
                    let x = CGFloat(col) * colW + colW * 0.35
                    for row in 0..<rows {
                        let y = CGFloat(row) * rowH + CGFloat(fall) - 40
                        guard y > -20, y < size.height + 20 else { continue }
                        let gi = (col * 13 + row * 7) % glyphs.count
                        let ch = String(glyphs[gi])
                        let head = row == rows / 3
                        let opacity = head ? 0.9 : (0.15 + Double((row + col) % 5) * 0.08)
                        let font = Font.system(size: head ? 15 : 12, design: .monospaced)
                        context.opacity = opacity
                        context.draw(
                            Text(ch).font(font).foregroundColor(
                                head ? colors.text : colors.textSecondary
                            ),
                            at: CGPoint(x: x, y: y),
                            anchor: .topLeading
                        )
                    }
                }
                // Soft vertical fades so rain meets paper edges.
                let fade = size.height * 0.12
                context.fill(
                    Path(CGRect(x: 0, y: 0, width: size.width, height: fade)),
                    with: .linearGradient(
                        Gradient(colors: [colors.bg, colors.bg.opacity(0)]),
                        startPoint: .zero,
                        endPoint: CGPoint(x: 0, y: fade)
                    )
                )
                context.fill(
                    Path(CGRect(x: 0, y: size.height - fade, width: size.width, height: fade)),
                    with: .linearGradient(
                        Gradient(colors: [colors.bg.opacity(0), colors.bg]),
                        startPoint: CGPoint(x: 0, y: size.height - fade),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
            }
        }
        .allowsHitTesting(false)
    }
}
