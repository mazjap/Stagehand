#if os(macOS)
import ArgumentParser
import Foundation
import StagehandCore
import StagehandModel

struct TemplateCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "template",
        abstract: "Design templates. A change shows on every slide that uses the template.",
        subcommands: [
            List.self, Show.self, Add.self, Duplicate.self, Rename.self, Move.self, Delete.self, Placeholder.self,
            Layout.self, Element.self, Place.self, Glow.self, Bezel.self,
        ]
    )
    
    struct TemplateArgument: ParsableArguments {
        @Argument(help: "The template's name or ID.")
        var template: String
    }
    
    @MainActor
    static func result(_ message: String, _ id: TemplateID, in session: ProjectSession, warnings: [String] = []) -> CommandResult {
        CommandResult(message, data: ["template": session.project.style.template(id).map(Describe.template) ?? .null], warnings: warnings)
    }
    
    /// Selects a template on a device it has a layout for.
    @MainActor
    static func select(_ name: String, _ device: DeviceClass?, in session: ProjectSession) throws -> (template: Template, device: DeviceClass) {
        let template = try session.template(name)
        let device = try device ?? session.project.devices.first { template.layouts[$0] != nil } ?? session.target(for: nil).deviceClass
        
        guard template.layouts[device] != nil else {
            throw CommandError(.invalid, "\(template.name) has no layout for \(device.displayName).", hint: "Add one with `stagehand template layout add \"\(template.name)\" \(device.argument)`.")
        }
        
        try session.select(template: template, device: device)
        return (template, device)
    }
    
    struct List: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "List the templates, and the devices each has a layout for.",
            discussion: """
            Examples:
              stagehand template list -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let templates = try await ProjectSession.open(document).project.style.templates
            let text = templates.map { template in "\(template.name): \(DeviceClass.allCases.filter { template.layouts[$0] != nil }.map(\.argument).joined(separator: ", "))" }
            return CommandResult(text.joined(separator: "\n"), data: ["templates": .array(templates.map(Describe.template))])
        }
    }
    
    struct Show: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show where a template puts everything, in pixels.",
            discussion: """
            Examples:
              stagehand template show Straight -p Shots.stagehand
              stagehand template show Straight --device ipad --json -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        @OptionGroup var name: TemplateArgument
        
        @Option(help: "Only this device.")
        var device: DeviceClass?
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let template = try session.template(name.template)
            var lines = [template.name]
            var layouts: [String: JSONValue] = [:]
            
            for device in try session.devices(device) {
                guard let layout = template.layouts[device] else {
                    lines.append("  \(device.displayName): no layout")
                    continue
                }
                
                try session.select(template: template, device: device)
                let elements = [ElementRef.primary, .secondary, .device] + template.elements.map { .extra($0.id) }
                let shown = elements.filter { session.coordinator.canvasScene?.frame(of: $0) != nil }
                let placements = shown.map(session.placement)
                lines.append("  \(device.displayName)")
                
                for (element, placement) in zip(shown, placements) {
                    let name = if case let .extra(id) = element { template.element(id)?.name ?? id } else { element.label }
                    let value = { (key: String) in if case let .double(number)? = placement[key] { "\(Int(number))" } else { "?" } }
                    lines.append("    \(name): \(value("width")) × \(value("height")), \(placement["anchor"]?.stringValue ?? "") at (\(value("x")), \(value("y")))")
                }
                
                layouts[device.argument] = [
                    "placements": .array(placements),
                    "hidden": .array(layout.hiddenElements.map { .string($0.rawValue) }),
                    "bezel": .string(Describe.bezel(layout.device.bezel)),
                ]
            }
            
            var result = TemplateCommand.result(lines.joined(separator: "\n"), template.id, in: session)
            
            if case var .object(data) = result.data {
                data["layouts"] = .object(layouts)
                data["placeholder"] = ["primary": .string(template.placeholder.primary), "secondary": .string(template.placeholder.secondary)]
                result.data = .object(data)
            }
            
            return result
        }
    }
    
    struct Add: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add a blank template, with a layout for each of the project's devices.",
            discussion: """
            Examples:
              stagehand template add "Two Phones" -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The template's name.")
        var name: String
        
        func execute() async throws -> CommandResult {
            try await TemplateCommand.add(name, from: nil, edit)
        }
    }
    
    struct Duplicate: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add a copy of a template.",
            discussion: """
            Examples:
              stagehand template duplicate Straight "Straight, Low" -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var template: TemplateArgument
        
        @Argument(help: "The copy's name.")
        var name: String
        
        func execute() async throws -> CommandResult {
            try await TemplateCommand.add(name, from: template.template, edit)
        }
    }
    
    @MainActor
    static func add(_ name: String, from source: String?, _ options: EditOptions) async throws -> CommandResult {
        try await ProjectSession.edit("Add Template", options) { session in
            try session.send(.addTemplate(duplicating: try source.map { try session.template($0).id }))
            
            guard let id = session.coordinator.selection.templateID else {
                throw CommandError(.failure, "The template couldn't be added.")
            }
            
            try session.send(.renameTemplate(id, name))
            return result("Added \(name).", id, in: session)
        }
    }
    
    struct Rename: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Rename a template.",
            discussion: """
            Examples:
              stagehand template rename Straight Centered -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var template: TemplateArgument
        
        @Argument(help: "The new name.")
        var name: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Rename Template", edit) { session in
                let template = try session.template(template.template)
                try session.send(.renameTemplate(template.id, name))
                return TemplateCommand.result("Renamed \(template.name) to \(name).", template.id, in: session)
            }
        }
    }
    
    struct Move: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Move a template to another position in the list.",
            discussion: """
            New slides use the first template unless they're given another.
            
            Examples:
              stagehand template move Tilted --to 1 -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var template: TemplateArgument
        
        @Option(help: "The position, from 1.")
        var to: Int
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Reorder Templates", edit) { session in
                let template = try session.template(template.template)
                let templates = session.project.style.templates
                let index = templates.firstIndex { $0.id == template.id } ?? 0
                try session.send(.moveTemplates(IndexSet(integer: index), to: try moveOffset(from: index, toPosition: to, count: templates.count)))
                return CommandResult("\(template.name) is number \(to).", data: ["templates": .array(session.project.style.templates.map { .string($0.name) })])
            }
        }
    }
    
    struct Delete: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Delete a template. Its slides move to the first one left.",
            discussion: """
            Examples:
              stagehand template delete Zoomed --yes -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var template: TemplateArgument
        @OptionGroup var confirmation: ConfirmOptions
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Delete Template", edit) { session in
                let template = try session.template(template.template)
                let slides = session.coordinator.slides(using: template.id).map(\.title)
                
                if !edit.dryRun {
                    try confirmation.confirm("Delete the template \(template.name)\(slides.isEmpty ? "" : ", used by \(slides.joined(separator: ", "))")?")
                }
                
                try session.send(.deleteTemplate(template.id))
                return CommandResult("Deleted \(template.name).", data: ["id": .string(template.id.rawValue), "movedSlides": .array(slides.map(JSONValue.string))])
            }
        }
    }
    
    struct Placeholder: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Set the text a template shows, and new slides made from it start with.",
            discussion: """
            Examples:
              stagehand template placeholder Straight --primary "Your headline" -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var template: TemplateArgument
        
        @Option(help: "The headline.")
        var primary: String?
        
        @Option(help: "The line under it.")
        var secondary: String?
        
        func validate() throws {
            if primary == nil && secondary == nil {
                throw ValidationError("Pass --primary or --secondary.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Placeholder", edit) { session in
                let template = try session.template(template.template)
                if let primary { try session.send(.setPlaceholder(template.id, .primary, primary)) }
                if let secondary { try session.send(.setPlaceholder(template.id, .secondary, secondary)) }
                return TemplateCommand.result("Changed \(template.name)'s placeholder text.", template.id, in: session)
            }
        }
    }
    
    // MARK: - Layouts
    
    struct Layout: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Give a template a layout for a device, or take one away.", subcommands: [Add.self, Remove.self])
        
        struct Add: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Add a layout for a device, blank or copied from another device's.",
                discussion: """
                Examples:
                  stagehand template layout add Straight ipad --from iphone -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            @OptionGroup var template: TemplateArgument
            
            @Argument(help: "The device.")
            var device: DeviceClass
            
            @Option(help: "Copy this device's layout. Without it, the layout starts blank.")
            var from: DeviceClass?
            
            func execute() async throws -> CommandResult {
                try await ProjectSession.edit("Add \(device.displayName) Layout", edit) { session in
                    let template = try session.template(template.template)
                    _ = try session.target(for: device)
                    
                    guard template.layouts[device] == nil else {
                        throw CommandError(.invalid, "\(template.name) already has a layout for \(device.displayName).", hint: "Change it with `stagehand template place`, or remove it first.")
                    }
                    
                    if let from, template.layouts[from] == nil {
                        throw CommandError(.notFound, "\(template.name) has no layout for \(from.displayName) to copy.")
                    }
                    
                    try session.select(template: template)
                    try session.send(.addTemplateLayout(device, from: from))
                    return TemplateCommand.result("\(template.name) has a layout for \(device.displayName).", template.id, in: session)
                }
            }
        }
        
        struct Remove: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Remove a template's layout for a device.",
                discussion: """
                Examples:
                  stagehand template layout remove Straight watch --yes -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            @OptionGroup var template: TemplateArgument
            @OptionGroup var confirmation: ConfirmOptions
            
            @Argument(help: "The device.")
            var device: DeviceClass
            
            func execute() async throws -> CommandResult {
                try await ProjectSession.edit("Remove \(device.displayName) Layout", edit) { session in
                    let template = try session.template(template.template)
                    
                    guard template.layouts[device] != nil else {
                        throw CommandError(.notFound, "\(template.name) has no layout for \(device.displayName).")
                    }
                    
                    if !edit.dryRun {
                        try confirmation.confirm("Remove \(template.name)'s \(device.displayName) layout?")
                    }
                    
                    try session.select(template: template)
                    try session.send(.removeTemplateLayout(device))
                    return TemplateCommand.result("Removed \(template.name)'s \(device.displayName) layout.", template.id, in: session)
                }
            }
        }
    }
    
    // MARK: - Elements
    
    struct Element: ParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Add, show, hide and remove a template's elements.",
            subcommands: [Add.self, Remove.self, Show.self, Hide.self, Rename.self, TextStyleOf.self]
        )
        
        struct ElementArgument: ParsableArguments {
            @Argument(help: "primary, secondary, device, or an extra element's name or ID.")
            var element: String
        }
        
        struct Add: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Add an extra text, device or image element.",
                discussion: """
                It shows on every device the template has a layout for, or only on --device. Slides fill it with `stagehand slide content`.
                
                Examples:
                  stagehand template element add Straight Badge --kind text -p Shots.stagehand
                  stagehand template element add Straight "Second Phone" --kind device --device iphone -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            @OptionGroup var template: TemplateArgument
            
            @Argument(help: "The element's name.")
            var name: String
            
            @Option(help: "What it is.")
            var kind: TemplateElement.Kind
            
            @Option(help: "Show it on this device only.")
            var device: DeviceClass?
            
            func execute() async throws -> CommandResult {
                try await ProjectSession.edit("Add Element", edit) { session in
                    let (template, first) = try TemplateCommand.select(template.template, device, in: session)
                    
                    guard !template.elements.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }), !["primary", "secondary", "device"].contains(name.lowercased()) else {
                        throw CommandError(.invalid, "\(template.name) already has an element called \(name).")
                    }
                    
                    try session.send(.addElement(kind))
                    
                    guard let id = session.coordinator.currentTemplate?.elements.last?.id else {
                        throw CommandError(.failure, "The element couldn't be added.")
                    }
                    
                    try Rename.rename(id, name, session)
                    
                    for device in session.project.devices where self.device == nil && device != first && template.layouts[device] != nil {
                        try Show.show(.extra(id), true, on: device, template, session)
                    }
                    
                    return TemplateCommand.result("Added \(name) to \(template.name).", template.id, in: session)
                }
            }
        }
        
        struct Remove: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Remove an extra element from a template, and what slides put in it.",
                discussion: """
                The standard elements can only be hidden.
                
                Examples:
                  stagehand template element remove Straight Badge --yes -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            @OptionGroup var template: TemplateArgument
            @OptionGroup var element: ElementArgument
            @OptionGroup var confirmation: ConfirmOptions
            
            func execute() async throws -> CommandResult {
                try await ProjectSession.edit("Remove Element", edit) { session in
                    let template = try session.template(template.template)
                    
                    guard case let .extra(id) = try session.element(element.element, in: template) else {
                        throw CommandError(.invalid, "The standard elements can't be removed.", hint: "Hide it with `stagehand template element hide`.")
                    }
                    
                    if !edit.dryRun {
                        try confirmation.confirm("Remove \(element.element) from \(template.name), and what slides put in it?")
                    }
                    
                    try session.select(template: template)
                    try session.send(.removeElement(id))
                    return TemplateCommand.result("Removed \(element.element) from \(template.name).", template.id, in: session)
                }
            }
        }
        
        struct Show: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Show an element.",
                discussion: """
                Examples:
                  stagehand template element show Straight secondary --device watch -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            @OptionGroup var template: TemplateArgument
            @OptionGroup var element: ElementArgument
            
            @Option(help: "Only on this device.")
            var device: DeviceClass?
            
            func execute() async throws -> CommandResult {
                try await Self.run(true, template.template, element.element, device, edit)
            }
            
            /// Shows or hides an element on a device, giving a shown device element the library's best bezel.
            @MainActor
            static func show(_ element: ElementRef, _ isShown: Bool, on device: DeviceClass, _ template: Template, _ session: ProjectSession) throws {
                let isVisible = switch element {
                case let .extra(id): session.project.style.template(template.id)?.layouts[device]?.extras[id] != nil
                default: element.standard.map { !(template.layouts[device]?.isHidden($0) ?? true) } ?? false
                }
                
                guard isVisible != isShown else {
                    return
                }
                
                try session.select(template: template, device: device)
                try session.send(.setElementShown(element, isShown))
                
                if isShown, case let .extra(id) = element, session.project.style.template(template.id)?.element(id)?.kind == .device,
                   let bezel = BezelPinning.bestChoice(for: device, targets: session.project.targets, catalog: session.coordinator.libraryBezels) {
                    try session.send(.setBezel(element, bezel))
                }
            }
            
            @MainActor
            static func run(_ isShown: Bool, _ template: String, _ element: String, _ device: DeviceClass?, _ options: EditOptions) async throws -> CommandResult {
                try await ProjectSession.edit(isShown ? "Show Element" : "Hide Element", options) { session in
                    let template = try session.template(template)
                    let ref = try session.element(element, in: template)
                    
                    for device in try session.devices(device) where template.layouts[device] != nil {
                        try show(ref, isShown, on: device, template, session)
                    }
                    
                    return TemplateCommand.result("\(element) is \(isShown ? "shown" : "hidden") in \(template.name)\(device.map { " on \($0.displayName)" } ?? "").", template.id, in: session)
                }
            }
        }
        
        struct Hide: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Hide an element.",
                discussion: """
                Examples:
                  stagehand template element hide Straight secondary --device watch -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            @OptionGroup var template: TemplateArgument
            @OptionGroup var element: ElementArgument
            
            @Option(help: "Only on this device.")
            var device: DeviceClass?
            
            func execute() async throws -> CommandResult {
                try await Show.run(false, template.template, element.element, device, edit)
            }
        }
        
        struct Rename: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Rename an extra element.",
                discussion: """
                Examples:
                  stagehand template element rename Straight Badge "New Badge" -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            @OptionGroup var template: TemplateArgument
            @OptionGroup var element: ElementArgument
            
            @Argument(help: "The new name.")
            var name: String
            
            @MainActor
            static func rename(_ id: ElementID, _ name: String, _ session: ProjectSession) throws {
                try session.send(.editTemplate("Rename Element") { template, _ in
                    if let index = template.elements.firstIndex(where: { $0.id == id }) {
                        template.elements[index].name = name
                    }
                })
            }
            
            func execute() async throws -> CommandResult {
                try await ProjectSession.edit("Rename Element", edit) { session in
                    let template = try session.template(template.template)
                    
                    guard case let .extra(id) = try session.element(element.element, in: template) else {
                        throw CommandError(.invalid, "The standard elements can't be renamed.")
                    }
                    
                    try session.select(template: template)
                    try Self.rename(id, name, session)
                    return TemplateCommand.result("Renamed \(element.element) to \(name).", template.id, in: session)
                }
            }
        }
        
        struct TextStyleOf: ToolCommand {
            static let configuration = CommandConfiguration(
                commandName: "text-style",
                abstract: "Choose which text style an extra text element uses.",
                discussion: """
                Examples:
                  stagehand template element text-style Straight Badge primary -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            @OptionGroup var template: TemplateArgument
            @OptionGroup var element: ElementArgument
            
            @Argument(help: "The text style.")
            var style: TextRole
            
            func execute() async throws -> CommandResult {
                try await ProjectSession.edit("Change Text Style", edit) { session in
                    let template = try session.template(template.template)
                    
                    guard case let .extra(id) = try session.element(element.element, in: template), template.element(id)?.kind == .text else {
                        throw CommandError(.invalid, "\(element.element) isn't an extra text element.")
                    }
                    
                    try session.select(template: template)
                    try session.send(.editTemplate("Change Text Style") { template, _ in
                        if let index = template.elements.firstIndex(where: { $0.id == id }) {
                            template.elements[index].textStyle = style
                        }
                    })
                    return TemplateCommand.result("\(element.element) uses the \(style.rawValue) text style.", template.id, in: session)
                }
            }
        }
    }
    
    // MARK: - Placement
    
    struct Place: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Move or resize an element, on every slide that uses the template.",
            discussion: """
            Layouts are per device, so this changes one device's. Pixels are of that device's first exported size.
            
            Examples:
              stagehand template place Straight device --y 62% --width 80% -p Shots.stagehand
              stagehand template place Straight primary --anchor top --x 50% --y 160 --width 84% --align center --device ipad -p Shots.stagehand
              stagehand template place Tilted device --rotation -12 -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var template: TemplateArgument
        @OptionGroup var element: Element.ElementArgument
        @OptionGroup var placement: PlacementOptions
        
        @Option(help: "The device. Defaults to the first the template has a layout for.")
        var device: DeviceClass?
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Move", edit) { session in
                let (template, device) = try TemplateCommand.select(template.template, device, in: session)
                let ref = try session.element(element.element, in: template)
                let placed = try session.place(ref, placement, isText: session.isText(ref, in: template))
                return CommandResult("Placed \(element.element) in \(template.name) for \(device.displayName).", data: ["placement": placed, "slides": .array(session.coordinator.slides(using: template.id).map { .string($0.title) })])
            }
        }
    }
    
    struct Glow: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Change the glow behind a template's device.",
            discussion: """
            Examples:
              stagehand template glow Straight --color accent --blur 6% --opacity 0.7 -p Shots.stagehand
              stagehand template glow Straight --off -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var template: TemplateArgument
        
        @Option(help: "A color's name, from `stagehand style show`.")
        var color: String?
        
        @Option(help: "How soft it is, in pixels or as a percentage of the image's width.")
        var blur: Length?
        
        @Option(help: "From 0 to 1.")
        var opacity: Double?
        
        @Option(help: "Its size, as a multiple of the device's.")
        var spread: Double?
        
        @Flag(help: "Remove the glow.")
        var off = false
        
        @Option(help: "Only on this device.")
        var device: DeviceClass?
        
        func validate() throws {
            let hasValue = color != nil || blur != nil || opacity != nil || spread != nil
            
            if hasValue == off {
                throw ValidationError("Pass what to change, or --off.")
            }
            
            if let opacity, !(0...1).contains(opacity) {
                throw ValidationError("--opacity is from 0 to 1.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Glow", edit) { session in
                let template = try session.template(template.template)
                if let color { try session.checkColor(color) }
                
                for device in try session.devices(device) where template.layouts[device] != nil {
                    try session.select(template: template, device: device)
                    let width = session.coordinator.currentCanvasWidth
                    try session.send(.editTemplate("Change Glow") { template, device in
                        guard !off else {
                            template.layouts[device]?.device.glow = nil
                            return
                        }
                        
                        var glow = template.layouts[device]?.device.glow ?? StagehandCore.Glow(colorToken: color ?? "glow")
                        if let color { glow.colorToken = color }
                        if let blur { glow.blur = blur.pixels(of: width) / width }
                        if let opacity { glow.opacity = opacity }
                        if let spread { glow.spread = spread }
                        template.layouts[device]?.device.glow = glow
                    })
                }
                
                return TemplateCommand.result("Changed \(template.name)'s glow.", template.id, in: session)
            }
        }
    }
    
    struct Bezel: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Choose the bezel a template draws its device in.",
            discussion: """
            `stagehand bezel list` shows every bezel's ID. The project keeps a copy of the one it uses.
            
            Examples:
              stagehand template bezel Straight phone-iphone-18-pro-max-silver-portrait -p Shots.stagehand
              stagehand template bezel Straight best --device ipad -p Shots.stagehand
              stagehand template bezel Straight none -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var template: TemplateArgument
        
        @Argument(help: "A bezel's ID, best (the library's best match), default (follow the library) or none.")
        var bezel: String
        
        @Option(help: "The device. Defaults to the bezel's, or the first the template has a layout for.")
        var device: DeviceClass?
        
        @Option(help: "The element: device, or an extra device element.")
        var element = "device"
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Bezel", edit) { session in
                let info = session.coordinator.bezels.bezels[bezel]
                let (template, device) = try TemplateCommand.select(template.template, device ?? info?.deviceClass, in: session)
                let ref = try session.element(element, in: template)
                
                let choice: BezelChoice
                
                switch bezel {
                case "none":
                    choice = .none
                case "default":
                    choice = .matchTarget
                case "best":
                    guard let best = BezelPinning.bestChoice(for: device, targets: session.project.targets, catalog: session.coordinator.libraryBezels) else {
                        throw CommandError(.notFound, "The library has no bezel for \(device.displayName).", hint: "A person can add one with `stagehand bezel install`.")
                    }
                    
                    choice = best
                default:
                    guard let info else {
                        throw CommandError(.notFound, "There's no bezel called \(bezel).", hint: "`stagehand bezel list` shows them.")
                    }
                    
                    guard info.deviceClass == device else {
                        throw CommandError(.invalid, "\(info.displayName) is for \(info.deviceClass.displayName), not \(device.displayName).")
                    }
                    
                    choice = .pinned(info.id)
                }
                
                guard session.project.style.template(template.id)?.layouts[device]?.placement(for: ref)?.device != nil else {
                    throw CommandError(.invalid, "\(element) isn't a device in \(template.name) on \(device.displayName).")
                }
                
                try session.send(.setBezel(ref, choice))
                return CommandResult("\(template.name) draws \(device.displayName) in \(Describe.bezel(choice)).", data: ["bezel": .string(Describe.bezel(choice)), "device": .string(device.argument)])
            }
        }
    }
}

extension Describe {
    static func bezel(_ choice: BezelChoice) -> String {
        switch choice {
        case .matchTarget: "default"
        case let .pinned(id): id
        case .none: "none"
        }
    }
}
#endif
