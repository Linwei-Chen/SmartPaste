// SPDX-License-Identifier: MIT
import AppKit
import Foundation
#if canImport(Translation)
import SwiftUI
import Translation
#endif

// Out-of-process translation host. SwiftUI + Translation are only loaded while a
// translation request is in flight, keeping the main app lean at idle.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

#if canImport(Translation)
@available(macOS 15.0, *)
@MainActor
final class HostModel: ObservableObject {
    @Published var configuration: TranslationSession.Configuration?
    let text: String

    init(text: String, source: String, target: String) {
        self.text = text
        self.configuration = TranslationSession.Configuration(
            source: Locale.Language(identifier: source),
            target: Locale.Language(identifier: target)
        )
    }

    func handle(_ session: TranslationSession) async {
        do {
            try? await session.prepareTranslation()
            let response = try await session.translate(text)
            FileHandle.standardOutput.write(Data(response.targetText.utf8))
            fflush(stdout)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("translation failed: \(error)\n".utf8))
            exit(4)
        }
    }
}

@available(macOS 15.0, *)
private struct HostView: View {
    @ObservedObject var model: HostModel
    var body: some View {
        Color.clear
            .frame(width: 2, height: 2)
            .translationTask(model.configuration) { session in
                await model.handle(session)
            }
    }
}

#endif

let args = CommandLine.arguments
guard args.count >= 4 else { fail("usage: ClipCatTranslateTool status|translate <source> <target>") }
let command = args[1]
let source = args[2]
let target = args[3]

// Independent watchdog so a translation host cannot hang forever after the app exits.
let watchdogDelay: TimeInterval = command == "status" ? 8 : 30
DispatchQueue.main.asyncAfter(deadline: .now() + watchdogDelay) { exit(2) }

if command == "status" {
#if canImport(Translation)
    guard #available(macOS 15.0, *) else {
        print("unsupported")
        exit(0)
    }
    Task { @MainActor in
        let availability = LanguageAvailability()
        let status = await availability.status(from: Locale.Language(identifier: source),
                                                to: Locale.Language(identifier: target))
        let result: String
        switch status {
        case .installed: result = "installed"
        case .supported: result = "supported"
        default: result = "unsupported"
        }
        print(result)
        fflush(stdout)
        exit(0)
    }
    RunLoop.main.run()
#else
    print("unsupported")
    exit(0)
#endif
} else if command == "translate" {
#if canImport(Translation)
    guard #available(macOS 15.0, *) else { fail("translation requires macOS 15+") }
    // Read stdin off the main thread so the main-queue watchdog remains effective
    // even if the parent dies without closing the pipe.
    DispatchQueue.global(qos: .userInitiated).async {
        let input = FileHandle.standardInput.readDataToEndOfFile()
        guard let text = String(data: input, encoding: .utf8) else { fail("invalid UTF-8 input") }
        DispatchQueue.main.async {
            Task { @MainActor in
                let app = NSApplication.shared
                app.setActivationPolicy(.prohibited)
                let model = HostModel(text: text, source: source, target: target)
                let hosting = NSHostingView(rootView: HostView(model: model))
                let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
                let window = NSWindow(contentRect: NSRect(x: screenFrame.midX - 1, y: screenFrame.midY - 1, width: 2, height: 2),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
                window.isOpaque = false
                window.backgroundColor = .clear
                window.hasShadow = false
                window.ignoresMouseEvents = true
                window.isReleasedWhenClosed = false
                window.level = .normal
                window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
                window.contentView = hosting
                window.alphaValue = 0
                window.orderFrontRegardless()
            }
        }
    }
    RunLoop.main.run()
#else
    fail("translation requires macOS 15+")
#endif
} else {
    fail("unknown command")
}
