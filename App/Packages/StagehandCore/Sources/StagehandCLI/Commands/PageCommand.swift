#if os(macOS)
import ArgumentParser
import Foundation
import StagehandCore
import StagehandModel

struct PageCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "page",
        abstract: "Make custom product pages, which reuse the project's slides.",
        subcommands: [List.self, Add.self, Rename.self, SetID.self, Remove.self, AddSlide.self, RemoveSlide.self, MoveSlide.self]
    )
    
    struct PageArgument: ParsableArguments {
        @Argument(help: "The custom product page's name or ID.")
        var page: String
    }
    
    /// A custom product page (never the main lineup).
    @MainActor
    static func find(_ name: String, in session: ProjectSession) throws -> ShotSet {
        try Lookup.find(name, kind: "custom product page", in: Array(session.project.sets.dropFirst()), id: \.id.uuidString, name: \.name)
    }
    
    @MainActor
    static func result(_ message: String, _ id: ShotSet.ID, in session: ProjectSession) -> CommandResult {
        CommandResult(message, data: ["page": session.project.set(id: id).map { Describe.page($0, in: session.project) } ?? .null])
    }
    
    /// Moves a slide within a lineup.
    @MainActor
    static func move(_ slide: Slide, to position: Int, in page: ShotSet, _ session: ProjectSession) throws -> CommandResult {
        guard let index = page.slideIDs.firstIndex(of: slide.id) else {
            throw CommandError(.notFound, "\(page.name) doesn't have \(slide.title).")
        }
        
        session.coordinator.handle(.selectSet(page.id))
        try session.send(.moveSlides(IndexSet(integer: index), to: try moveOffset(from: index, toPosition: position, count: page.slideIDs.count)))
        return CommandResult("\(slide.title) is number \(position) in \(page.name).", data: ["slides": .array((session.project.set(id: page.id).map(session.project.slides(in:)) ?? []).map { .string($0.title) })])
    }
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the custom product pages.",
            discussion: """
            Examples:
              stagehand page list -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let project = try await ProjectSession.open(document).project
            let pages = Array(project.sets.dropFirst())
            let text = pages.isEmpty ? "No custom product pages." : pages.map { "\($0.name): \(project.slides(in: $0).map(\.title).joined(separator: ", "))" }.joined(separator: "\n")
            return CommandResult(text, data: ["pages": .array(pages.map { Describe.page($0, in: project) })])
        }
    }
    
    struct Add: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add a custom product page, starting with the main lineup's slides.",
            discussion: """
            Examples:
              stagehand page add Hikers -p Shots.stagehand
              stagehand page add Hikers --empty --page-id 1a2b3c -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The page's name, which names its export folder.")
        var name: String
        
        @Flag(help: "Start with no slides.")
        var empty = false
        
        @Option(help: "The page's ID in App Store Connect.")
        var pageID: String?
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Add Custom Product Page", edit) { session in
                try session.send(.addProductPage(name: name))
                
                guard let id = session.coordinator.selection.setID else {
                    throw CommandError(.failure, "The page couldn't be added.")
                }
                
                if empty {
                    session.coordinator.edit("Add Custom Product Page") { $0.project.updateSet(id: id) { $0.slideIDs = [] } }
                }
                
                if let pageID {
                    try session.send(.setCustomProductPage(id, pageID))
                }
                
                return PageCommand.result("Added \(name).", id, in: session)
            }
        }
    }
    
    struct Rename: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Rename a custom product page.",
            discussion: """
            Examples:
              stagehand page rename Hikers Climbers -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var page: PageArgument
        
        @Argument(help: "The new name.")
        var name: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Rename Custom Product Page", edit) { session in
                let page = try PageCommand.find(page.page, in: session)
                try session.send(.renameSet(page.id, name))
                return PageCommand.result("Renamed \(page.name) to \(name).", page.id, in: session)
            }
        }
    }
    
    struct SetID: ToolCommand {
        static let configuration = CommandConfiguration(
            commandName: "set-id",
            abstract: "Set the page's ID in App Store Connect, for planning uploads.",
            discussion: """
            Examples:
              stagehand page set-id Hikers 1a2b3c -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var page: PageArgument
        
        @Argument(help: "The ID, or an empty string for none.")
        var id: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Custom Product Page", edit) { session in
                let page = try PageCommand.find(page.page, in: session)
                try session.send(.setCustomProductPage(page.id, id))
                return PageCommand.result("Changed \(page.name).", page.id, in: session)
            }
        }
    }
    
    struct Remove: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete a custom product page. Its slides stay in the project.",
            discussion: """
            Examples:
              stagehand page remove Hikers --yes -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var page: PageArgument
        @OptionGroup var confirmation: ConfirmOptions
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Delete Custom Product Page", edit) { session in
                let page = try PageCommand.find(page.page, in: session)
                
                if !edit.dryRun {
                    try confirmation.confirm("Delete the custom product page \(page.name)?")
                }
                
                try session.send(.deleteSet(page.id))
                return CommandResult("Deleted \(page.name).", data: ["id": .string(page.id.uuidString)])
            }
        }
    }
    
    struct AddSlide: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add one of the project's slides to a page.",
            discussion: """
            Examples:
              stagehand page add-slide Hikers "Read the Land" -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var page: PageArgument
        @OptionGroup var name: SlideArgument
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Add Slide to Page", edit) { session in
                let page = try PageCommand.find(page.page, in: session)
                let slide = try session.slide(name.slide)
                session.coordinator.handle(.selectSet(page.id))
                try session.send(.addDraftToSet(slide.id))
                return PageCommand.result("\(page.name) has \(slide.title).", page.id, in: session)
            }
        }
    }
    
    struct RemoveSlide: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Take a slide off a page.",
            discussion: """
            A number means the slide's position on the page.
            
            Examples:
              stagehand page remove-slide Hikers 2 -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var page: PageArgument
        @OptionGroup var name: SlideArgument
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Remove Slide", edit) { session in
                let page = try PageCommand.find(page.page, in: session)
                let slide = try session.slide(name.slide, in: page)
                session.coordinator.handle(.selectSet(page.id))
                try session.send(.removeSlideFromSet(slide.id))
                return PageCommand.result("Took \(slide.title) off \(page.name).", page.id, in: session)
            }
        }
    }
    
    struct MoveSlide: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Move a slide to another position on a page.",
            discussion: """
            A number means the slide's position on the page.
            
            Examples:
              stagehand page move-slide Hikers 3 --to 1 -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var page: PageArgument
        @OptionGroup var name: SlideArgument
        
        @Option(help: "The position, from 1.")
        var to: Int
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Reorder Slides", edit) { session in
                let page = try PageCommand.find(page.page, in: session)
                return try PageCommand.move(try session.slide(name.slide, in: page), to: to, in: page, session)
            }
        }
    }
}
#endif
