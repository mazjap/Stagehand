#if os(macOS)
import Foundation
import OSLog
import StagehandModel

/// Puts a run's captures into a project, for the app's runs and the `stagehand` command's.
public enum RunImporter {
    /// The cells a pass fills: each slide's capture key for the pass's class, in its locale.
    public static func addresses(for pass: RunPlan.Pass, in project: Project) -> [CaptureAddress] {
        let slides = project.devices.contains(pass.deviceClass) ? project.sets.flatMap { project.slides(in: $0, on: pass.deviceClass) } : []
        var seen = Set<CaptureAddress>()
        
        return slides.map { CaptureAddress(key: $0.captureKey[pass.deviceClass], deviceClass: pass.deviceClass, locale: pass.locale) }
            .filter { seen.insert($0).inserted }
    }
    
    /// Where a capture goes, or `nil` when its size isn't in `devices.json`.
    public static func address(for capture: RunnerCapture) -> CaptureAddress? {
        capture.shot.deviceClass.map { CaptureAddress(key: capture.shot.name, deviceClass: $0, locale: capture.locale) }
    }
    
    /// Adds captures to a project, replacing the ones they retake.
    public static func add(_ captures: [RunnerCapture], to contents: inout ProjectContents) {
        for capture in captures {
            guard let address = address(for: capture) else {
                Logger.runner.warning("Skipping \(capture.shot.name, privacy: .public): its size isn't in devices.json")
                continue
            }
            
            contents.captures.records[address] = CaptureRecord(
                address: address,
                pixelWidth: capture.shot.pixelWidth,
                pixelHeight: capture.shot.pixelHeight,
                targetID: capture.shot.targetID,
                source: .runner,
                importedAt: capture.shot.capturedAt,
                shot: capture.shot,
                revision: (contents.captures.records[address]?.revision ?? 0) + 1,
                testIdentifier: capture.testIdentifier
            )
            contents.captureFiles[address] = capture.png
        }
    }
    
    /// Why a pass's cells got no capture.
    public static func failureMessage(_ failures: [TestFailure]) -> String {
        failures.flatMap(\.messages).first ?? "No capture came back for this cell."
    }
}
#endif
