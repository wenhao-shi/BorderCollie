import BorderCollieSessions
import SwiftUI
import Testing
@testable import BorderCollie

@MainActor
@Test func sessionMenuFitsThePopoverWithSyntheticRows() {
    let host = NSHostingView(rootView: SessionMenu(monitor: .preview).frame(width: 332))
    let size = host.fittingSize
    #expect(size.width == 332)
    #expect(size.height > 60)
    #expect(size.height < 180)
}

@Test func unknownSessionStatusHasASimplifiedChineseLabel() {
    let label = Bundle.main.localizedString(
        forKey: "Unknown", value: nil, table: "Sessions",
        localizations: [Locale.Language(identifier: "zh-Hans")]
    )
    #expect(label == "未知")
}

@MainActor
@Test func dogPosesHaveDistinctTransparentTemplatesAndOneMenuWidth() throws {
    var renders = Set<Data>()
    for pose in MenuDog.allCases {
        let image = pose.icon
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 22, height: 18))
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 44, pixelsHigh: 36,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: 44, height: 36))
        NSGraphicsContext.restoreGraphicsState()
        let mask = Data((0..<1584).map { index in
            UInt8((bitmap.colorAt(x: index % 44, y: index / 44)?.alphaComponent ?? 0) * 255)
        })
        #expect(mask.first == 0)
        #expect(mask.filter { $0 > 128 }.count > 100)
        renders.insert(mask)
    }
    #expect(renders.count == 4)
}

@Test func pendingInputOutranksEveryOtherSessionRegardlessOfPollOrder() throws {
    var first = SessionBoard()
    var second = SessionBoard()
    let busy = try AgentSession.decodeClaude(Data("""
    [{"kind":"interactive","cwd":"/test","startedAt":1,"pid":10,"status":"busy"}]
    """.utf8))
    let waiting = try AgentSession.decodeClaude(Data("""
    [{"kind":"interactive","cwd":"/test","startedAt":2,"pid":20,"status":"waiting","waitingFor":"input needed"}]
    """.utf8))
    _ = first.update(busy + waiting)
    _ = second.update(busy)
    #expect(MenuDog.pose(boards: [second, first], lowQuota: true) == .attention)
    _ = second.update(nil)
    #expect(MenuDog.pose(boards: [first, second], lowQuota: false) == .attention)
    _ = first.update(busy)
    #expect(MenuDog.pose(boards: [first, second], lowQuota: true) == .running)
    _ = first.update([])
    #expect(MenuDog.pose(boards: [first, second], lowQuota: true) == .resting)
    #expect(MenuDog.pose(boards: [first, second], lowQuota: false) == .idle)
}

@MainActor
@Test func antigravityWaitTakesPriorityOverRunningCodexInOrca() throws {
    let monitor = SessionMonitor.orcaPreview
    let rows = try #require(monitor.board.sessions)
    #expect(rows.count == 2)
    #expect(rows.first { $0.agent == .codex }?.status == .running)
    #expect(rows.first { $0.agent == .antigravity }?.status == .needsAttention)
    #expect(MenuDog.pose(boards: [monitor.board], lowQuota: true) == .attention)
    #expect(!monitor.board.hasPermissionPrompt)
    let host = NSHostingView(rootView: SessionMenu(monitor: monitor).frame(width: 332))
    #expect(host.fittingSize.width == 332)
    #expect(host.fittingSize.height < 180)
    var board = monitor.board
    _ = board.update(rows.filter { $0.agent == .codex })
    #expect(!board.hasPendingAlert)
    #expect(MenuDog.pose(boards: [board], lowQuota: false) == .running)
}
