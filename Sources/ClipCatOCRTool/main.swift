// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit
import Vision

// Out-of-process OCR helper: keeps Vision and ScreenCaptureKit out of the main app's
// launch path (saves ~15 MB RSS) and is only spawned for capture / image OCR.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func recognize(image: CGImage, languages: [String]) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    if !languages.isEmpty { request.recognitionLanguages = languages }
    request.automaticallyDetectsLanguage = true
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    try handler.perform([request])
    let observations = request.results ?? []
    let sorted = observations.sorted { a, b in
        let ay = a.boundingBox.midY
        let by = b.boundingBox.midY
        if abs(ay - by) > 0.015 { return ay > by }
        return a.boundingBox.minX < b.boundingBox.minX
    }
    return sorted.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
}

let _ = NSApplication.shared
let args = CommandLine.arguments
guard args.count >= 2 else { fail("usage: ClipCatOCRTool capture ... | ocr <file> <languages>") }

// Independent watchdog so a helper cannot outlive the app that launched it.
DispatchQueue.main.asyncAfter(deadline: .now() + 35) { exit(2) }

switch args[1] {
case "ocr":
    guard args.count >= 4 else { fail("usage: ocr <file> <languages>") }
    let languages = args[3].split(separator: ",").map(String.init)
    guard let image = NSImage(contentsOfFile: args[2]),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fail("cannot load image")
    }
    do {
        let text = try recognize(image: cg, languages: languages)
        FileHandle.standardOutput.write(Data(text.utf8))
        exit(0)
    } catch {
        fail("recognition failed: \(error.localizedDescription)")
    }

case "capture":
    guard args.count >= 13,
          let x = Double(args[2]), let y = Double(args[3]),
          let w = Double(args[4]), let h = Double(args[5]),
          let sx = Double(args[6]), let sy = Double(args[7]),
          let sw = Double(args[8]), let sh = Double(args[9]),
          let scale = Double(args[10]), let displayID = UInt32(args[11]) else {
        fail("usage: capture <x> <y> <w> <h> <screenX> <screenY> <screenW> <screenH> <scale> <displayID> <languages>")
    }
    let languages = args[12].split(separator: ",").map(String.init)
    let screenFrame = CGRect(x: sx, y: sy, width: sw, height: sh)
    let rect = CGRect(x: x, y: y, width: w, height: h)

    Task {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                fail("display not found")
            }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = max(1, Int((sw * scale).rounded()))
            config.height = max(1, Int((sh * scale).rounded()))
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let localX = rect.minX - screenFrame.minX
            let localYTop = screenFrame.maxY - rect.maxY
            let imgScaleX = CGFloat(image.width) / screenFrame.width
            let imgScaleY = CGFloat(image.height) / screenFrame.height
            let cropRect = CGRect(x: max(0, (localX * imgScaleX).rounded(.down)),
                                  y: max(0, (localYTop * imgScaleY).rounded(.down)),
                                  width: max(1, (rect.width * imgScaleX).rounded(.down)),
                                  height: max(1, (rect.height * imgScaleY).rounded(.down)))
            guard let cropped = image.cropping(to: cropRect) else { fail("crop failed") }
            do {
                let text = try recognize(image: cropped, languages: languages)
                FileHandle.standardOutput.write(Data(text.utf8))
                exit(0)
            } catch {
                fail("recognition failed: \(error.localizedDescription)")
            }
        } catch {
            fail("capture failed: \(error.localizedDescription)")
        }
    }
    RunLoop.main.run()

default:
    fail("unknown command")
}
