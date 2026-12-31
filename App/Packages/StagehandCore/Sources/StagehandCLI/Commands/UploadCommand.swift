#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore

struct UploadCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "upload",
        abstract: "See what an upload to App Store Connect would change. Uploading itself happens in the app.",
        subcommands: [Plan.self]
    )
    
    struct Plan: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Compare a fresh export with App Store Connect, changing nothing there.",
            discussion: """
            It uses the API key from the app's Settings and the project's bundle identifier (`project set --bundle-id`). To upload, a person uses File › Upload to App Store Connect… in the app.
            
            Examples:
              stagehand upload plan -p Shots.stagehand
              stagehand upload plan --keep-order --json -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        @Flag(help: "Plan for keeping App Store Connect's order, with new screenshots at the end.")
        var keepOrder = false
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            
            guard session.project.bundleID?.isEmpty == false else {
                throw CommandError(.invalid, "The project has no bundle identifier.", hint: "Set the app's with `stagehand project set --bundle-id <id>`.")
            }
            
            let upload = UploadCoordinator(project: session.coordinator)
            upload.handle(.setKeepsOrder(keepOrder))
            let plans: [UploadSetPlan]
            
            do {
                plans = try await upload.makePlans()
            } catch AppStoreConnectError.missingCredentials {
                throw CommandError(.needsPerson, "There's no App Store Connect API key.", hint: "Ask a person to add one in Stagehand › Settings. Never put a key in a command or a file.")
            }
            
            let changed = plans.filter(\.hasChanges)
            let lines = plans.map { plan in
                "\(plan.id)  \(plan.summary)" + (plan.localization == nil ? "  (App Store Connect has no \(plan.locale) yet, so it would be skipped)" : "")
            }
            let missing = Set(plans.filter { $0.localization == nil }.map(\.locale)).sorted()
            
            return CommandResult(
                (lines + [changed.isEmpty ? "App Store Connect is up to date." : "Nothing was changed. To upload, use File › Upload to App Store Connect… in the app."]).joined(separator: "\n"),
                data: [
                    "hasChanges": .bool(!changed.isEmpty),
                    "sets": .array(plans.map { plan in
                        [
                            "locale": .string(plan.locale),
                            "size": .string(plan.target.id),
                            "customProductPage": JSONValue(plan.customProductPageID),
                            "upload": .array(plan.uploads.map { .string($0.fileName) }),
                            "delete": .array(plan.deletions.map { .string($0.fileName) }),
                            "unchanged": .int(plan.unchanged.count),
                            "reorder": .bool(plan.needsReorder),
                            "isLocalized": .bool(plan.localization != nil),
                        ]
                    }),
                ],
                warnings: missing.isEmpty ? [] : ["App Store Connect has no \(missing.joined(separator: ", ")) for the version yet. Add it there first."]
            )
        }
    }
}
#endif
