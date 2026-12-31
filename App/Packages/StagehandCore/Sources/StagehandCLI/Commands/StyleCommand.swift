#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

struct StyleCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "style",
        abstract: "Change the template set's fonts, colors and background, and share it through the library.",
        subcommands: [Show.self, Text.self, Color.self, Background.self, Font.self, Rename.self, New.self, Save.self, Check.self, Merge.self]
    )
    
    struct Show: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Show the template set's colors, background and text styles.",
            discussion: """
            Examples:
              stagehand style show -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let style = session.project.style
            let width = Double(try session.target(for: nil).exportSize.width)
            var lines = ["\(style.name) (version \(style.version))", "Colors:"]
            lines += style.colors.sorted { $0.key < $1.key }.map { "  \($0.key): \($0.value.hex)" }
            lines.append("Background: \(Describe.fill(style.background.base))")
            
            for (name, text) in [("Primary", style.primary), ("Secondary", style.secondary)] {
                lines.append("\(name): \(text.font.base.displayName), \(Drawing.rounded(text.size.base * width)) px on \(try session.target(for: nil).name), \(text.colorToken.base), \(text.letterCase.base.rawValue)")
            }
            
            return CommandResult(lines.joined(separator: "\n"), data: [
                "id": .string(style.id.uuidString),
                "name": .string(style.name),
                "version": .int(style.version),
                "colors": .object(style.colors.mapValues { .string($0.hex) }),
                "background": try JSONValue(encoding: style.background),
                "primary": try JSONValue(encoding: style.primary),
                "secondary": try JSONValue(encoding: style.secondary),
                "fontFiles": .array(session.coordinator.document.fonts.keys.sorted().map(JSONValue.string)),
            ])
        }
    }
    
    // MARK: - Text
    
    struct Text: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Change how primary or secondary text looks, on every template.",
            discussion: """
            Sizes are in pixels of the device's first exported size, or a percentage of its width. They're saved as fractions, so every size scales.
            
            Examples:
              stagehand style text primary --font system-heavy --size 120 --color accent -p Shots.stagehand
              stagehand style text secondary --size 4.5% --case asWritten --line-spacing 0.1 -p Shots.stagehand
              stagehand style text primary --size 60 --device watch -p Shots.stagehand
              stagehand style text primary --revert --device watch -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The text style.")
        var role: TextRole
        
        @OptionGroup var link: LinkOptions
        
        @Option(help: "A font's PostScript name (see `stagehand style font available`), or system-regular, system-medium, system-bold or system-heavy.")
        var font: String?
        
        @Option(help: "The size, in pixels or as a percentage of the image's width.")
        var size: Length?
        
        @Option(help: "A color's name, from `stagehand style show`.")
        var color: String?
        
        @Option(name: .customLong("case"), help: "The letter case.")
        var letterCase: LetterCase?
        
        @Option(parsing: .unconditional, help: "Extra space between letters, as a fraction of the size.")
        var tracking: Double?
        
        @Option(parsing: .unconditional, help: "Extra space between lines, as a fraction of the size. 0 is the font's own.")
        var lineSpacing: Double?
        
        func validate() throws {
            let hasValue = font != nil || size != nil || color != nil || letterCase != nil || tracking != nil || lineSpacing != nil
            
            if hasValue == link.revert {
                throw ValidationError("Pass what to change, or --revert.")
            }
            
            if let size, size.value <= 0 {
                throw ValidationError("--size has to be more than 0.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Text Style", edit) { session in
                let target = try session.target(for: link.device)
                session.coordinator.handle(.selectTarget(target.id))
                let before = role == .primary ? session.project.style.primary : session.project.style.secondary
                
                if let color { try session.checkColor(color) }
                
                if let font {
                    let spec = FontSpec(postScriptName: font)
                    try session.checkFont(spec)
                    
                    // This also embeds the font's file. Where the font is set is decided below.
                    try session.send(.useFont(role, spec))
                }
                
                try session.send(.editStyle("Change Text Style") { style, _ in
                    style.updateTextStyle(role) { text in
                        if font != nil { text.font = before.font }
                        
                        if link.revert, let device = link.device {
                            text.font.revert(device)
                            text.size.revert(device)
                            text.colorToken.revert(device)
                            text.letterCase.revert(device)
                            text.tracking.revert(device)
                            text.lineSpacing.revert(device)
                            return
                        }
                        
                        let width = Double(target.exportSize.width)
                        if let font { link.set(FontSpec(postScriptName: font), on: &text.font) }
                        if let size { link.set(size.pixels(of: width) / width, on: &text.size) }
                        if let color { link.set(color, on: &text.colorToken) }
                        if let letterCase { link.set(letterCase, on: &text.letterCase) }
                        if let tracking { link.set(tracking, on: &text.tracking) }
                        if let lineSpacing { link.set(lineSpacing, on: &text.lineSpacing) }
                    }
                })
                
                var warnings: [String] = []
                if font != nil { warnings += link.warnings(before.font, "font", in: session.project) }
                if size != nil { warnings += link.warnings(before.size, "size", in: session.project) }
                if color != nil { warnings += link.warnings(before.colorToken, "color", in: session.project) }
                
                let after = role == .primary ? session.project.style.primary : session.project.style.secondary
                return CommandResult("Changed the \(role.rawValue) text style.", data: ["style": try JSONValue(encoding: after)], warnings: warnings)
            }
        }
    }
    
    // MARK: - Colors
    
    struct Color: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Set, add or remove a named color.",
            discussion: """
            Text, backgrounds and glows use colors by name, so changing one changes everything that uses it.
            
            Examples:
              stagehand style color accent "#FF9F40" -p Shots.stagehand
              stagehand style color badge --remove -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The color's name.")
        var name: String
        
        @Argument(help: "The color, like #FF9F40.")
        var hex: String?
        
        @Flag(help: "Remove it. A color that's in use can't be removed.")
        var remove = false
        
        func validate() throws {
            if (hex == nil) != remove {
                throw ValidationError("Pass a color, or --remove.")
            }
            
            if let hex, RGBA(hex: hex) == nil {
                throw ValidationError("\(hex) isn't a color. Use a form like #FF9F40.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit(remove ? "Remove Color" : "Change Color", edit) { session in
                if remove {
                    try session.checkColor(name)
                    let users = session.users(ofColor: name)
                    
                    guard users.isEmpty else {
                        throw CommandError(.invalid, "\(name) is used by \(users.joined(separator: ", ")).", hint: "Change those first.")
                    }
                }
                
                try session.send(.editStyle("Change Color") { style, _ in style.colors[name] = hex.flatMap(RGBA.init(hex:)) })
                return CommandResult(remove ? "Removed \(name)." : "\(name) is \(session.project.style.colors[name]?.hex ?? "").", data: ["colors": .object(session.project.style.colors.mapValues { .string($0.hex) })])
            }
        }
    }
    
    struct Background: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Change the background to a color or a gradient of named colors.",
            discussion: """
            Examples:
              stagehand style background background -p Shots.stagehand
              stagehand style background background backgroundEnd --angle 30 -p Shots.stagehand
              stagehand style background glow background --radial --center-x 50% --center-y 40% --radius 90% -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        @OptionGroup var link: LinkOptions
        
        @Argument(help: "One color's name, or two or more for a gradient.")
        var colors: [String] = []
        
        @Option(parsing: .unconditional, help: "A linear gradient's angle in degrees. 0 runs top to bottom.")
        var angle: Double = 0
        
        @Flag(help: "Make the gradient radial.")
        var radial = false
        
        @Option(parsing: .unconditional, help: "A radial gradient's center, from the left.")
        var centerX = Length(argument: "50%")!
        
        @Option(parsing: .unconditional, help: "A radial gradient's center, from the top.")
        var centerY = Length(argument: "50%")!
        
        @Option(help: "A radial gradient's radius, in pixels or as a percentage of the width.")
        var radius = Length(argument: "100%")!
        
        func validate() throws {
            if colors.isEmpty != link.revert {
                throw ValidationError("Pass one or more colors, or --revert.")
            }
            
            if radial && colors.count < 2 {
                throw ValidationError("A gradient needs two or more colors.")
            }
        }
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Change Fill", edit) { session in
                try colors.forEach(session.checkColor)
                let size = try session.target(for: link.device).exportSize
                let width = Double(size.width)
                let height = Double(size.height)
                let before = session.project.style.background
                
                try session.send(.editStyle("Change Fill") { style, _ in
                    if link.revert, let device = link.device {
                        style.background.revert(device)
                        return
                    }
                    
                    let fill: Fill = if colors.count == 1 {
                        .color(token: colors[0])
                    } else if radial {
                        .radialGradient(tokens: colors, center: NormPoint(x: centerX.pixels(of: width) / width, y: centerY.pixels(of: height) / height), radius: radius.pixels(of: width) / width)
                    } else {
                        .linearGradient(tokens: colors, angle: angle)
                    }
                    
                    link.set(fill, on: &style.background)
                })
                
                return CommandResult("Changed the background.", data: ["background": try JSONValue(encoding: session.project.style.background)], warnings: link.warnings(before, "background", in: session.project))
            }
        }
    }
    
    // MARK: - Fonts
    
    struct Font: ParsableCommand {
        static let configuration = CommandConfiguration(abstract: "See and embed fonts.", subcommands: [Available.self, Add.self, Remove.self])
        
        struct Available: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "List the fonts installed on this Mac, by PostScript name.",
                discussion: """
                Examples:
                  stagehand style font available --matching avenir
                """
            )
            
            @OptionGroup var output: OutputOptions
            
            @Option(help: "Only fonts whose name contains this.")
            var matching: String?
            
            func execute() async throws -> CommandResult {
                @Dependency(\.fontRegistry) var fonts
                let families = fonts.availableFamilies().filter { family in
                    matching.map { query in family.name.localizedCaseInsensitiveContains(query) || family.faces.contains { $0.postScriptName.localizedCaseInsensitiveContains(query) } } ?? true
                }
                let text = families.map { "\($0.name): \($0.faces.map(\.postScriptName).joined(separator: ", "))" }.joined(separator: "\n")
                return CommandResult(text.isEmpty ? "No fonts match." : text, data: ["families": .array(families.map { ["name": .string($0.name), "faces": .array($0.faces.map { ["postScriptName": .string($0.postScriptName), "style": .string($0.styleName)] })] })])
            }
        }
        
        struct Add: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Embed font files in the project.",
                discussion: """
                Then use one with `stagehand style text --font`. A font that's installed doesn't need this: using it embeds it.
                
                Examples:
                  stagehand style font add Fonts/Brand-Bold.otf -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            
            @Argument(help: "The font files.")
            var files: [String]
            
            func execute() async throws -> CommandResult {
                @Dependency(\.fileManager) var fileManager
                @Dependency(\.fontRegistry) var fonts
                
                return try await ProjectSession.edit("Add Font", edit) { session in
                    var names: [String] = []
                    
                    let dropped = try files.map { path in
                        let url = Paths.url(path)
                        
                        guard let data = try? fileManager.read(url) else {
                            throw CommandError(.notFound, "\(url.plainPath) couldn't be read.")
                        }
                        
                        names.append(try fonts.postScriptName(of: data, fileName: url.lastPathComponent))
                        return DroppedFile(name: url.lastPathComponent, data: data)
                    }
                    
                    try session.send(.addFonts(dropped))
                    return CommandResult("Embedded \(names.joined(separator: ", ")).", data: ["postScriptNames": .array(names.map(JSONValue.string))])
                }
            }
        }
        
        struct Remove: ToolCommand {
            static let configuration = CommandConfiguration(
                abstract: "Remove an embedded font file.",
                discussion: """
                Examples:
                  stagehand style font remove Brand-Bold.otf -p Shots.stagehand
                """
            )
            
            @OptionGroup var output: OutputOptions
            @OptionGroup var edit: EditOptions
            
            @Argument(help: "The file's name, from `stagehand style show`.")
            var file: String
            
            func execute() async throws -> CommandResult {
                @Dependency(\.fontRegistry) var fonts
                
                return try await ProjectSession.edit("Remove Font", edit) { session in
                    guard let data = session.coordinator.document.fonts[file] else {
                        throw CommandError(.notFound, "The project has no font file called \(file).")
                    }
                    
                    let name = try? fonts.postScriptName(of: data, fileName: file)
                    
                    if let name, session.project.style.fonts.contains(FontSpec(postScriptName: name)) {
                        throw CommandError(.invalid, "\(name) is in use.", hint: "Choose another font with `stagehand style text --font` first.")
                    }
                    
                    try session.send(.removeFont(file))
                    return CommandResult("Removed \(file).", data: ["file": .string(file)])
                }
            }
        }
    }
    
    // MARK: - Library
    
    struct Rename: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Rename the template set.",
            discussion: """
            Examples:
              stagehand style rename "My Look" -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Argument(help: "The new name.")
        var name: String
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Rename Template Set", edit) { session in
                // A .stagehandstyle is named after its document, so both change together.
                if session.coordinator.document.kind == .style {
                    try session.send(.renameProject(name))
                }
                
                try session.send(.editStyle("Rename Template Set") { style, _ in style.name = name })
                return CommandResult("The template set is called \(name).", data: ["name": .string(name)])
            }
        }
    }
    
    struct New: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Make a template set file, to design without an app.",
            discussion: """
            Examples:
              stagehand style new "My Look.stagehandstyle" --starter lightClean
            """
        )
        
        @OptionGroup var output: OutputOptions
        
        @Argument(help: "Where to save it, ending in .stagehandstyle.")
        var path: String
        
        @Option(help: "The built-in template set to start from: \(StarterTemplateSet.allCases.map(\.rawValue).joined(separator: ", ")).")
        var starter = StarterTemplateSet.darkGlow.rawValue
        
        func execute() async throws -> CommandResult {
            guard let starter = StarterTemplateSet(rawValue: starter) else {
                throw CommandError(.notFound, "There's no starter called \(starter).")
            }
            
            let url = Paths.url(path)
            
            guard try FileDocumentStore.kind(of: url) == .style else {
                throw CommandError(.usage, "A template set's path has to end in .stagehandstyle.")
            }
            
            let name = url.deletingPathExtension().lastPathComponent
            try FileDocumentStore(url: url).create(StylePackage.newStyle(named: name, from: starter.style()))
            return CommandResult("Made \(url.plainPath).", data: ["path": .string(url.plainPath)])
        }
    }
    
    struct Save: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Save the template set to the library, for other projects.",
            discussion: """
            Saves a new version of the library template set this one came from, or a new one with --as-new.
            
            Examples:
              stagehand style save -p Shots.stagehand
              stagehand style save --as-new -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Flag(help: "Save it as a new template set.")
        var asNew = false
        
        func execute() async throws -> CommandResult {
            guard ProjectSession.shared == nil else {
                throw CommandError(.usage, "`style save` changes the library, so it can't be part of a batch.")
            }
            
            let library = await LibraryAccess.open()
            
            // The library is changed inside the edit, so it runs once, even if the document changes meanwhile.
            return try await ProjectSession.edit("Save Style to Library", edit, retrying: false) { session in
                guard !edit.dryRun else {
                    return CommandResult("Would save \(session.project.style.name) to \(library.url.plainPath).", data: ["library": .string(library.url.plainPath)], warnings: library.warnings)
                }
                
                await session.coordinator.saveStyleToLibrary(asNewVersion: !asNew)
                try session.throwAlert()
                return CommandResult(session.coordinator.libraryMessage ?? "Saved.", data: ["version": .int(session.project.style.version), "library": .string(library.url.plainPath)], warnings: library.warnings)
            }
        }
    }
    
    struct Check: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "See whether the library has a newer version of the project's template set.",
            discussion: """
            Examples:
              stagehand style check -p Shots.stagehand
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            await session.coordinator.checkForBaseUpdate()
            let update = session.coordinator.baseUpdate
            let current = session.project.basedOn?.version
            let text = switch (current, update) {
            case (nil, _): "This template set didn't come from the library."
            case let (_, update?): "Version \(update.version) of \(update.name) is in the library. Bring it in with `stagehand style merge`."
            default: "It's up to date."
            }
            return CommandResult(text, data: ["version": current.map(JSONValue.int) ?? .null, "newerVersion": update.map { .int($0.version) } ?? .null])
        }
    }
    
    struct Merge: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Bring in the library's newer version, keeping this project's own changes.",
            discussion: """
            When both changed the same thing, nothing is merged until you choose: the error lists every conflict's path. Use --take library or --take project for all of them, and --library-path for the ones to take from the library.
            
            Examples:
              stagehand style merge -p Shots.stagehand
              stagehand style merge --take project -p Shots.stagehand
              stagehand style merge --take project --library-path primary.size.base -p Shots.stagehand
            """
        )
        
        enum Side: String, ExpressibleByArgument, CaseIterable {
            case project
            case library
        }
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var edit: EditOptions
        
        @Option(help: "Whose value to keep where both changed.")
        var take: Side?
        
        @Option(name: .customLong("library-path"), help: "A conflict to take from the library. Repeat it for more.")
        var libraryPaths: [String] = []
        
        func execute() async throws -> CommandResult {
            try await ProjectSession.edit("Pull Style Changes", edit) { session in
                let coordinator = session.coordinator
                await coordinator.checkForBaseUpdate()
                
                guard coordinator.baseUpdate != nil else {
                    return CommandResult("There's nothing newer in the library.", data: ["conflicts": []])
                }
                
                await coordinator.prepareMerge()
                try session.throwAlert()
                
                guard let pending = coordinator.pendingMerge else {
                    return CommandResult(coordinator.libraryMessage ?? "Merged.", data: ["conflicts": []])
                }
                
                let paths = pending.result.conflicts.map(\.path)
                
                if let unknown = libraryPaths.first(where: { !paths.contains($0) }) {
                    throw CommandError(.notFound, "\(unknown) isn't a conflict.", hint: "The conflicts are \(paths.joined(separator: ", ")).")
                }
                
                guard let take else {
                    throw CommandError(.invalid, "Both the project and the library changed:\n" + paths.map { "  " + $0 }.joined(separator: "\n"), hint: "Choose with --take project or --take library.")
                }
                
                let resolutions = Dictionary(uniqueKeysWithValues: paths.map { ($0, take == .library || libraryPaths.contains($0) ? StyleMerge.Side.library : .project) })
                try session.send(.applyMerge(resolutions))
                return CommandResult(coordinator.libraryMessage ?? "Merged.", data: ["conflicts": .array(paths.map(JSONValue.string))])
            }
        }
    }
}

extension Describe {
    static func fill(_ fill: Fill) -> String {
        switch fill {
        case let .color(token): token
        case let .linearGradient(tokens, angle): "\(tokens.joined(separator: " to ")) at \(Drawing.rounded(angle))°"
        case let .radialGradient(tokens, _, _): "\(tokens.joined(separator: " to ")), radial"
        }
    }
}

extension ProjectSession {
    func checkColor(_ name: String) throws {
        guard project.style.colors[name] != nil else {
            throw CommandError(.notFound, "There's no color called \(name).", hint: "There's \(project.style.colors.keys.sorted().joined(separator: ", ")). Add one with `stagehand style color`.")
        }
    }
    
    /// What uses a color, so it isn't removed from under them.
    func users(ofColor name: String) -> [String] {
        let style = project.style
        var users: [String] = []
        
        if ([style.background.base] + style.background.overrides.values).contains(where: { $0.tokens.contains(name) }) {
            users.append("the background")
        }
        
        for (role, text) in [("primary text", style.primary), ("secondary text", style.secondary)] where ([text.colorToken.base] + text.colorToken.overrides.values).contains(name) {
            users.append(role)
        }
        
        for template in style.templates {
            let glows = template.layouts.values.flatMap { [$0.device.glow] + $0.extras.values.map { $0.device?.glow } }
            
            if glows.contains(where: { $0?.colorToken == name }) {
                users.append("\(template.name)'s glow")
            }
        }
        
        return users
    }
    
    /// Text in a font that doesn't exist would silently draw in another.
    func checkFont(_ font: FontSpec) throws {
        if let weight = font.systemWeight {
            let weights = ["regular", "medium", "bold", "heavy"]
            
            guard weights.contains(weight) else {
                throw CommandError(.notFound, "There's no system font weight called \(weight).", hint: "There's \(weights.joined(separator: ", ")).")
            }
            
            return
        }
        
        let isKnown = coordinator.fontNames.contains(font.postScriptName)
            || coordinator.systemFontFamilies.contains { $0.faces.contains { $0.postScriptName == font.postScriptName } }
        
        guard isKnown else {
            throw CommandError(.notFound, "There's no font called \(font.postScriptName).", hint: "Find its PostScript name with `stagehand style font available --matching <name>`, or embed a file with `stagehand style font add`.")
        }
    }
}
#endif
