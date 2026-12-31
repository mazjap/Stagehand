#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

/// A slide, named on the command line.
struct SlideArgument: ParsableArguments {
    @Argument(help: "The slide's number, title, slug or ID.")
    var slide: String
}

struct SlideCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "slide",
        abstract: "Add, order and edit slides.",
        subcommands: [
            List.self, Show.self, Add.self, Duplicate.self, Split.self, Rename.self, Move.self, Remove.self, Restore.self,
            Delete.self, Text.self, SetTemplate.self, CaptureKey.self, On.self, Off.self, Place.self, Detach.self,
            Reattach.self, Content.self,
        ]
    )
    
    @MainActor
    static func result(_ message: String, _ slide: Slide.ID, in session: ProjectSession, warnings: [String] = []) -> CommandResult {
        let project = session.project
        let number = project.slideOrder.firstIndex(of: slide).map { $0 + 1 }
        return CommandResult(message, data: ["slide": project.slides[slide].map { Describe.slide($0, number: number, in: project) } ?? .null], warnings: warnings)
    }
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the slides, in order, then the drafts.",
            discussion: """
            Examples:
              stagehand slide list -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let project = try await ProjectSession.open(document).project
            let description = Describe.project(project)
            return CommandResult(Describe.slideLines(project).joined(separator: "\n"), data: ["slides": description["slides"] ?? [], "drafts": description["drafts"] ?? []])
        }
    }
    
    struct Show: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show a slide's text, template and captures on each device.",
            discussion: """
            With --resolved, the output also has each element's frame in pixels, the text's size and every problem, so you can check a layout without looking at an image.
            
            Examples:
              stagehand slide show 1 -p Shots.stagehand
              stagehand slide show 1 -p Shots.stagehand --resolved --device ipad --locale de --json
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        @OptionGroup var name: SlideArgument
        
        @Flag(help: "Lay the slide out, and report where everything is.")
        var resolved = false
        
        @Option(help: "Only this device.")
        var device: DeviceClass?
        
        @Option(help: "The language to lay it out in. Defaults to the source language.")
        var locale: String?
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let slide = try session.slide(name.slide)
            let devices = try session.devices(device)
            var lines = [slide.title]
            var layouts: [String: JSONValue] = [:]
            
            for device in devices {
                try session.select(slide: slide, device: device, locale: locale)
                let template = session.project.style.resolvedTemplate(slide.template[device], for: device)?.template.name ?? "none"
                let language = locale ?? session.project.sourceLocale
                let text = { (role: TextRole) in slide.text(role).text(for: device, locale: language, source: session.project.sourceLocale)?.text ?? "" }
                lines.append("  \(device.displayName)\(slide.isOn(device) ? "" : " (off)")")
                lines.append("    Template:    \(template)")
                lines.append("    Primary:     \(text(.primary))")
                lines.append("    Secondary:   \(text(.secondary))")
                lines.append("    Capture key: \(slide.captureKey[device])")
                
                if resolved, let scene = session.coordinator.canvasScene {
                    let names = session.elementNames(for: slide, on: device)
                    layouts[device.argument] = Drawing.describe(scene, names: names)
                    
                    for element in scene.elements {
                        if let frame = scene.frame(of: element) {
                            lines.append("    \(names[element.label] ?? element.label): \(Int(frame.width)) × \(Int(frame.height)) at (\(Int(frame.minX)), \(Int(frame.minY)))")
                        }
                    }
                    
                    lines += Drawing.overlaps(in: scene, names: names).map { "    overlap: \($0.0) and \($0.1)" }
                    lines += scene.flags.map { "    \($0.severity.label): \($0.message)" }
                }
            }
            
            var result = SlideCommand.result(lines.joined(separator: "\n"), slide.id, in: session)
            
            if resolved, case var .object(data) = result.data {
                data["resolved"] = .object(layouts)
                result.data = .object(data)
            }
            
            return result
        }
    }
    
    struct Add: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add a slide made from a template.",
            discussion: """
            Its capture key is made from its title unless you give one, and its text starts as the template's placeholder.
            
            Examples:
              stagehand slide add -p Shots.stagehand --title "Read the Land" --primary "Read the land" --secondary "Topo maps with every trail"
              stagehand slide add -p Shots.stagehand --title Offline --template Tilted --at 2 --capture-key offline-maps
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Option(help: "The slide's title, which names its exported files. It isn't shown on the slide.")
        var title: String?
        
        @Option(help: "The template to use. Defaults to the first.")
        var template: String?
        
        @Option(help: "The headline, in the source language.")
        var primary: String?
        
        @Option(help: "The line under it, in the source language.")
        var secondary: String?
        
        @Option(help: "The key of the capture it shows.")
        var captureKey: String?
        
        @Option(help: "Its position, from 1. Defaults to the end.")
        var at: Int?
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Add Slide", edit) { session in
                let template = try template.map(session.template)
                
                if let at, !(1...session.project.slideOrder.count + 1).contains(at) {
                    throw CommandError(.invalid, "There's no position \(at).", hint: "Positions go from 1 to \(session.project.slideOrder.count + 1).")
                }
                
                session.coordinator.handle(.selectSet(ShotSet.mainID))
                try session.send(.addSlide(template: template?.id, at: at.map { $0 - 1 }))
                
                guard let added = session.coordinator.currentSlide else {
                    throw CommandError(.failure, "The slide couldn't be added.")
                }
                
                let locale = session.project.sourceLocale
                session.coordinator.edit("Add Slide") { contents in
                    guard var slide = contents.project.slides[added.id] else { return }
                    
                    if let title {
                        slide.title = title
                        slide.captureKey = Varying(title.slugified)
                    }
                    
                    if let captureKey { slide.captureKey = Varying(captureKey) }
                    if let primary { slide.primary = Varying([locale: primary]) }
                    if let secondary { slide.secondary = Varying([locale: secondary]) }
                    contents.project.slides[added.id] = slide
                }
                
                var result = SlideCommand.result("Added \(session.project.slides[added.id]?.title ?? added.title).", added.id, in: session)
                result.warnings += session.placeholderWarnings([session.project.slides[added.id] ?? added])
                return result
            }
        }
    }
    
    struct Duplicate: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Copy a slide, right after the original.",
            discussion: """
            Examples:
              stagehand slide duplicate 1 -p Shots.stagehand --title "Read the Land 2"
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        @Option(help: "The copy's title.")
        var title: String?
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Duplicate Slide", edit) { session in
                try session.select(slide: try session.slide(name.slide))
                try session.send(.duplicateSlide)
                
                guard let copy = session.coordinator.currentSlide else {
                    throw CommandError(.failure, "The slide couldn't be copied.")
                }
                
                if let title {
                    try session.send(.renameSlide(copy.id, title))
                }
                
                return SlideCommand.result("Added \(title ?? copy.title).", copy.id, in: session)
            }
        }
    }
    
    struct Split: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Give a custom product page its own copy of a slide it shares.",
            discussion: """
            Examples:
              stagehand slide split 1 -p Shots.stagehand --page "Hikers"
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        @Option(help: "The custom product page that gets the copy.")
        var page: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Make Independent Copy", edit) { session in
                let page = try session.page(page)
                let slide = try session.slide(name.slide, in: page)
                
                guard page.slideIDs.contains(slide.id) else {
                    throw CommandError(.notFound, "\(page.name) doesn't have \(slide.title).")
                }
                
                try session.select(slide: slide, page: page)
                try session.send(.makeIndependentCopy(slide.id))
                return SlideCommand.result("\(page.name) has its own copy of \(slide.title).", session.coordinator.selection.slideID ?? slide.id, in: session)
            }
        }
    }
    
    struct Rename: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Change a slide's title, which names its exported files.",
            discussion: """
            The capture key stays the same; change it with `stagehand slide capture-key`.
            
            Examples:
              stagehand slide rename 1 "Read the Land" -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        @Argument(help: "The new title.")
        var title: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Rename Slide", edit) { session in
                let slide = try session.slide(name.slide)
                try session.send(.renameSlide(slide.id, title))
                return SlideCommand.result("Renamed \(slide.title) to \(title).", slide.id, in: session)
            }
        }
    }
    
    struct Move: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Move a slide to another position.",
            discussion: """
            Examples:
              stagehand slide move 3 --to 1 -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        @Option(help: "The position, from 1.")
        var to: Int
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Reorder Slides", edit) { session in
                try PageCommand.move(try session.slide(name.slide), to: to, in: session.project.mainLineup, session)
            }
        }
    }
    
    struct Remove: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Take a slide out of the lineup, keeping it as a draft.",
            discussion: """
            Examples:
              stagehand slide remove 3 -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Remove Slide", edit) { session in
                let slide = try session.slide(name.slide)
                session.coordinator.handle(.selectSet(ShotSet.mainID))
                try session.send(.removeSlideFromSet(slide.id))
                return SlideCommand.result("Took \(slide.title) out of the lineup.", slide.id, in: session)
            }
        }
    }
    
    struct Restore: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Put a draft back at the end of the lineup.",
            discussion: """
            Examples:
              stagehand slide restore "Read the Land" -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Add Slide", edit) { session in
                let slide = try session.slide(name.slide)
                session.coordinator.handle(.selectSet(ShotSet.mainID))
                try session.send(.addDraftToSet(slide.id))
                return SlideCommand.result("\(slide.title) is in the lineup.", slide.id, in: session)
            }
        }
    }
    
    struct Delete: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete a slide from the project and every custom product page.",
            discussion: """
            Its captures stay in the project. To keep the slide as a draft, use `stagehand slide remove`.
            
            Examples:
              stagehand slide delete 3 -p Shots.stagehand --yes
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        @OptionGroup var confirmation: ConfirmOptions
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Delete Slide", edit) { session in
                let slide = try session.slide(name.slide)
                
                if !edit.dryRun {
                    try confirmation.confirm("Delete the slide \(slide.title)?")
                }
                
                try session.send(.deleteDraft(slide.id))
                return CommandResult("Deleted \(slide.title).", data: ["id": .string(slide.id.uuidString)])
            }
        }
    }
    
    struct Text: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Set a slide's text, in one language.",
            discussion: """
            Without --device, the text changes on every device that doesn't have its own. Text wraps by itself: use a line break only where one always belongs.
            
            Examples:
              stagehand slide text 1 --primary "Read the land" --secondary "Topo maps with every trail" -p Shots.stagehand
              stagehand slide text 1 --primary "Lies das Land" --locale de -p Shots.stagehand
              stagehand slide text 1 --primary "Read it" --device watch -p Shots.stagehand
              stagehand slide text 1 --revert --device watch -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        @OptionGroup var link: LinkOptions
        
        @Option(help: "The headline.")
        var primary: String?
        
        @Option(help: "The line under it.")
        var secondary: String?
        
        @Option(help: "The language. Defaults to the source language.")
        var locale: String?
        
        func validate() throws {
            if primary == nil && secondary == nil && !link.revert {
                throw ValidationError("Pass --primary, --secondary or --revert.")
            }
            
            if (primary != nil || secondary != nil) && link.revert {
                throw ValidationError("--revert goes back to the shared text, so it can't set text too.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Edit Text", edit) { session in
                let slide = try session.slide(name.slide)
                let locale = locale ?? session.project.sourceLocale
                try session.select(slide: slide, device: link.device, locale: locale)
                
                if link.revert {
                    try session.send(.revertText(.primary))
                    try session.send(.revertText(.secondary))
                }
                
                var warnings: [String] = []
                
                for (role, text) in [(TextRole.primary, primary), (.secondary, secondary)] {
                    guard let text else { continue }
                    
                    try session.send(.editSlide("Edit Text") { slide, device in
                        slide.updateText(role) { $0.setText(text, for: device, locale: locale, scope: link.device == nil ? .shared : .override) }
                    })
                    
                    let own = session.project.devices.filter { slide.text(role).isOverridden(for: $0, locale: locale) }
                    
                    if link.device == nil && !own.isEmpty {
                        warnings.append("\(own.map(\.displayName).joined(separator: ", ")) keeps its own \(role.rawValue) text. Change it with --device, or drop it with --revert.")
                    }
                }
                
                return SlideCommand.result("Changed \(slide.title)'s text.", slide.id, in: session, warnings: warnings)
            }
        }
    }
    
    struct SetTemplate: ToolCommand {
        static let configuration = CommandConfiguration(
            commandName: "template",
            abstract: "Change the template a slide uses.",
            discussion: """
            Anything detached on a device whose template changes goes back to following the template.
            
            Examples:
              stagehand slide template 2 Tilted -p Shots.stagehand
              stagehand slide template 2 Straight --device ipad -p Shots.stagehand
              stagehand slide template 2 --revert --device ipad -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        @OptionGroup var link: LinkOptions
        
        @Argument(help: "The template's name or ID.")
        var template: String?
        
        func validate() throws {
            if (template == nil) != link.revert {
                throw ValidationError("Pass a template, or --revert.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Template", edit) { session in
                let slide = try session.slide(name.slide)
                try session.select(slide: slide, device: link.device)
                let id = try template.map { try session.template($0).id } ?? slide.template.base
                try session.send(.setSlideTemplate(id, scope: link.device == nil ? .shared : .override))
                let chosen = session.project.style.template(id)
                var warnings = link.warnings(slide.template, "template", in: session.project)
                
                for device in try session.devices(link.device) where chosen?.layouts[device] == nil {
                    warnings.append("\(chosen?.name ?? id.rawValue) has no layout for \(device.displayName), so another template is used there.")
                }
                
                return SlideCommand.result("\(slide.title) uses \(chosen?.name ?? id.rawValue)\(link.device.map { " on \($0.displayName)" } ?? "").", slide.id, in: session, warnings: warnings)
            }
        }
    }
    
    struct CaptureKey: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Choose which capture a slide shows.",
            discussion: """
            A capture is stored by key, device and language, and a slide shows the ones with its key. `stagehand capture list` shows every key there is.
            
            Examples:
              stagehand slide capture-key 1 read-the-land -p Shots.stagehand
              stagehand slide capture-key 1 read-the-land-wide --device ipad -p Shots.stagehand
              stagehand slide capture-key 1 --revert --device ipad -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        @OptionGroup var link: LinkOptions
        
        @Argument(help: "The capture key.")
        var key: String?
        
        func validate() throws {
            if (key == nil) != link.revert {
                throw ValidationError("Pass a capture key, or --revert.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Capture Key", edit) { session in
                let slide = try session.slide(name.slide)
                try session.select(slide: slide, device: link.device)
                try session.send(.editSlide("Change Capture Key") { slide, device in
                    if let key {
                        link.set(key, on: &slide.captureKey)
                    } else {
                        slide.captureKey.revert(device)
                    }
                })
                return SlideCommand.result("Changed \(slide.title)'s capture key.", slide.id, in: session, warnings: link.warnings(slide.captureKey, "capture key", in: session.project))
            }
        }
    }
    
    struct On: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show a slide on a device.",
            discussion: """
            Examples:
              stagehand slide on 2 --device watch -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        @Option(name: .customLong("device"), help: "The device. Repeat it for more. Defaults to all of them.")
        var devices: [DeviceClass] = []
        
        func execute() async throws -> CommandResult {
            try await SlideCommand.setOn(true, name.slide, devices, edit)
        }
    }
    
    struct Off: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Leave a slide out on a device.",
            discussion: """
            Examples:
              stagehand slide off 2 --device watch -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        @Option(name: .customLong("device"), help: "The device. Repeat it for more.")
        var devices: [DeviceClass]
        
        func execute() async throws -> CommandResult {
            try await SlideCommand.setOn(false, name.slide, devices, edit)
        }
    }
    
    @MainActor
    static func setOn(_ isOn: Bool, _ name: String, _ devices: [DeviceClass], _ options: EditOptions) async throws -> CommandResult {
        try await ProjectSession.edit(isOn ? "Show Slide" : "Hide Slide", options) { session in
            let slide = try session.slide(name)
            let devices = devices.isEmpty ? session.project.devices : devices
            
            for device in devices {
                _ = try session.target(for: device)
                try session.send(.setSlideOn(slide.id, device, isOn))
            }
            
            return result("\(slide.title) is \(isOn ? "on" : "off") for \(devices.map(\.displayName).joined(separator: ", ")).", slide.id, in: session)
        }
    }
    
    /// Which of a slide's elements, and where.
    struct ElementOptions: ParsableArguments {
        @Argument(help: "primary, secondary, device, or an extra element's name or ID.")
        var element: String
        
        @Option(help: "The device. Defaults to the project's first.")
        var device: DeviceClass?
    }
    
    /// Selects a slide on a device and finds one of its elements.
    @MainActor
    static func select(_ name: String, _ options: ElementOptions, in session: ProjectSession) throws -> (slide: Slide, element: ElementRef, template: Template, device: DeviceClass) {
        let slide = try session.slide(name)
        let device = try session.target(for: options.device).deviceClass
        try session.select(slide: slide, device: device)
        
        guard let template = session.project.style.resolvedTemplate(slide.template[device], for: device)?.template else {
            throw CommandError(.invalid, "No template has a layout for \(device.displayName).")
        }
        
        return (slide, try session.element(options.element, in: template), template, device)
    }
    
    struct Place: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Move or resize an element on this slide only.",
            discussion: """
            Slides follow their templates, so this needs --detach the first time: the element then stops following the template on this slide and device. To move it on every slide, use `stagehand template place`.
            
            Examples:
              stagehand slide place 2 device --y 60% --width 85% --detach -p Shots.stagehand
              stagehand slide place 2 primary --x 50% --y 200 --anchor top --device ipad --detach -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        @OptionGroup var target: ElementOptions
        @OptionGroup var placement: PlacementOptions
        
        @Flag(help: "Stop following the template for this element, on this slide and device.")
        var detach = false
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Move", edit) { session in
                let (slide, element, template, device) = try SlideCommand.select(name.slide, target, in: session)
                
                if !slide.isDetached(element, on: device) {
                    guard detach else {
                        throw CommandError(.invalid, "This follows the template \(template.name) on \(device.displayName).", hint: "Move it on every slide with `stagehand template place`, or only here by adding --detach.")
                    }
                    
                    try session.send(.detach(element))
                }
                
                let placed = try session.place(element, placement, isText: session.isText(element, in: template))
                return CommandResult("Placed \(target.element) on \(slide.title) for \(device.displayName).", data: ["placement": placed])
            }
        }
    }
    
    struct Detach: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Stop an element following its template on this slide.",
            discussion: """
            Examples:
              stagehand slide detach 2 device --device iphone -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        @OptionGroup var target: ElementOptions
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Detach from Template", edit) { session in
                let (slide, element, template, device) = try SlideCommand.select(name.slide, target, in: session)
                
                if !slide.isDetached(element, on: device) {
                    try session.send(.detach(element))
                }
                
                return SlideCommand.result("\(target.element) no longer follows \(template.name) on \(slide.title) for \(device.displayName).", slide.id, in: session)
            }
        }
    }
    
    struct Reattach: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Make elements follow their template again.",
            discussion: """
            Examples:
              stagehand slide reattach 2 device --device iphone -p Shots.stagehand
              stagehand slide reattach 2 --device iphone -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        @Argument(help: "The element. Leave it out for all of them.")
        var element: String?
        
        @Option(help: "The device. Defaults to the project's first.")
        var device: DeviceClass?
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Reset to Template", edit) { session in
                let slide = try session.slide(name.slide)
                let device = try session.target(for: device).deviceClass
                try session.select(slide: slide, device: device)
                let template = session.project.style.resolvedTemplate(slide.template[device], for: device)?.template
                let ref = try element.flatMap { element in try template.map { try session.element(element, in: $0) } }
                try session.send(.reattach(ref))
                return SlideCommand.result("\(slide.title) follows its template on \(device.displayName).", slide.id, in: session)
            }
        }
    }
    
    struct Content: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Fill one of the template's extra elements on a slide.",
            discussion: """
            A text element takes --text, a device element --capture-key, and an image element --image.
            
            Examples:
              stagehand slide content 1 Badge --text "New" -p Shots.stagehand
              stagehand slide content 1 "Second Phone" --capture-key map -p Shots.stagehand
              stagehand slide content 1 Logo --image logo.png -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var name: SlideArgument
        
        @Argument(help: "The extra element's name or ID.")
        var element: String
        
        @Option(help: "The text.")
        var text: String?
        
        @Option(help: "The key of the capture to show.")
        var captureKey: String?
        
        @Option(help: "An image file, which is copied into the project.")
        var image: String?
        
        @Option(help: "The text's language. Defaults to the source language.")
        var locale: String?
        
        @Option(help: "Change it on this device only.")
        var device: DeviceClass?
        
        func validate() throws {
            guard [text, captureKey, image].compactMap({ $0 }).count == 1 else {
                throw ValidationError("Pass one of --text, --capture-key and --image.")
            }
            
            if image != nil && device != nil {
                throw ValidationError("An image is the same on every device.")
            }
        }
        
        func execute() async throws -> CommandResult {
            @Dependency(\.fileManager) var fileManager
            
            return try await ProjectSession.edit("Change Element", edit) { session in
                let slide = try session.slide(name.slide)
                let locale = locale ?? session.project.sourceLocale
                let templates = try session.devices(device).compactMap { session.project.style.resolvedTemplate(slide.template[$0], for: $0)?.template }
                let elements = Set(templates.flatMap(\.elements)).sorted { $0.name < $1.name }
                let element = try Lookup.find(element, kind: "extra element on \(slide.title)", in: elements, id: \.id, name: \.name)
                let kind: TemplateElement.Kind = text != nil ? .text : captureKey != nil ? .device : .image
                
                guard element.kind == kind else {
                    throw CommandError(.invalid, "\(element.name) is \(element.kind.displayName.lowercased()), not \(kind.displayName.lowercased()).")
                }
                
                try session.select(slide: slide, device: device, locale: locale)
                let scope: EditScope = device == nil ? .shared : .override
                
                if let text {
                    try session.send(.editSlide("Edit Text") { slide, device in
                        var value = slide.extraContent[element.id]?.text ?? Varying(Localized())
                        value.setText(text, for: device, locale: locale, scope: scope)
                        slide.extraContent[element.id] = .text(value)
                    })
                } else if let captureKey {
                    try session.send(.editSlide("Change Capture") { slide, device in
                        var value = slide.extraContent[element.id]?.captureKey ?? Varying("")
                        value.set(captureKey, for: device, scope: scope)
                        slide.extraContent[element.id] = .capture(value)
                    })
                } else if let image {
                    let url = Paths.url(image)
                    
                    guard let data = try? fileManager.read(url) else {
                        throw CommandError(.notFound, "\(url.plainPath) couldn't be read.")
                    }
                    
                    try session.send(.setExtraImage(element.id, DroppedFile(name: url.lastPathComponent, data: data)))
                }
                
                return SlideCommand.result("Changed \(element.name) on \(slide.title).", slide.id, in: session)
            }
        }
    }
}
#endif
