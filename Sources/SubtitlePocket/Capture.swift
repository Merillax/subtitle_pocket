import AppKit
import ScreenCaptureKit
import Vision
import CoreGraphics

struct Region {
    let displayID: CGDirectDisplayID
    // Normalized top-left coordinates on the chosen display.
    let rect: CGRect
}

@MainActor final class RegionPicker {
    private var windows: [NSWindow] = []
    private var completion: ((Region?) -> Void)?
    func begin(_ completion: @escaping (Region?) -> Void) {
        self.completion = completion
        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else { continue }
            let window = PickerWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.setFrame(screen.frame, display: true)
            window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let view = PickerView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.done = { [weak self] rect in
                guard let rect else { self?.finish(nil); return }
                let size = screen.frame.size
                let normalized = CGRect(x: rect.minX / size.width, y: (size.height - rect.maxY) / size.height, width: rect.width / size.width, height: rect.height / size.height)
                self?.finish(Region(displayID: id, rect: normalized))
            }
            window.contentView = view; windows.append(window); window.orderFrontRegardless()
        }
        guard let window = windows.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? windows.first else { finish(nil); return }
        window.makeKeyAndOrderFront(nil); window.makeFirstResponder(window.contentView)
    }
    private func finish(_ region: Region?) {
        let callback = completion; completion = nil
        windows.forEach { $0.orderOut(nil) }; windows.removeAll(); callback?(region)
    }
}
private final class PickerWindow: NSWindow { override var canBecomeKey: Bool { true } }
private final class PickerView: NSView {
    var done: ((CGRect?) -> Void)?
    private var start: CGPoint?; private var current: CGPoint?
    override var acceptsFirstResponder: Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    private var selection: CGRect? {
        guard let a = start, let b = current else { return nil }
        return CGRect(x: min(a.x,b.x), y: min(a.y,b.y), width: abs(a.x-b.x), height: abs(a.y-b.y)).intersection(bounds)
    }
    override func mouseDown(with event: NSEvent) { start = convert(event.locationInWindow, from: nil); current = start; needsDisplay = true }
    override func mouseDragged(with event: NSEvent) { current = convert(event.locationInWindow, from: nil); needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        current = convert(event.locationInWindow, from: nil)
        if let rect = selection, rect.width >= 30, rect.height >= 15 { done?(rect) }
        else { start = nil; current = nil; needsDisplay = true }
    }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { done?(nil) } else { super.keyDown(with: event) } }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }

        context.saveGState()
        defer { context.restoreGState() }

        // Затемнение экрана
        context.setBlendMode(.copy)
        context.setFillColor(
            NSColor.black.withAlphaComponent(0.35).cgColor
        )
        context.fill(bounds)
        context.setBlendMode(.normal)

        if let rect = selection {
            // Прозрачная область выделения
            context.clear(rect)

            // Зелёная рамка
            NSColor.systemGreen.setStroke()

            let path = NSBezierPath(rect: rect)
            path.lineWidth = 2
            path.stroke()
        }
    }
}

@MainActor final class CaptureSource {
    private let filter: SCContentFilter
    private let configuration: SCStreamConfiguration
    private let rect: CGRect
    init(region: Region) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == region.displayID }) else {
            throw NSError(domain: "SubtitlePocket", code: 1, userInfo: [NSLocalizedDescriptionKey: "Монитор не найден. Выбери область заново."])
        }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        configuration = SCStreamConfiguration()
        // Request full display to avoid sourceRect coordinate differences; crop in memory before OCR.
        configuration.width = CGDisplayPixelsWide(display.displayID)
        configuration.height = CGDisplayPixelsHigh(display.displayID)
        configuration.showsCursor = false
        rect = region.rect
    }
    func read() async throws -> String {
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let crop = CGRect(x: rect.minX*w, y: rect.minY*h, width: rect.width*w, height: rect.height*h).integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard let cropped = image.cropping(to: crop) else { return "" }
        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["en-US", "en-GB"]
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: cropped, options: [:]).perform([request])
            let results = request.results ?? []
            return results.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }
}
