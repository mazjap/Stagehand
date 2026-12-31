#if os(macOS)
import ArgumentParser
import CoreGraphics
import Dependencies
import Foundation
import StagehandCore
import StagehandModel

struct RenderCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "render",
        abstract: "Draw a slide, a template or every slide to one image, to check your work.",
        subcommands: [SlideImage.self, TemplateImage.self, Sheet.self]
    )
    
    struct ImageOptions: ParsableArguments {
        @Option(name: .shortAndLong, help: ArgumentHelp("The PNG to write.", valueName: "file"))
        var output: String
        
        @Option(help: "The image's width in pixels. Defaults to the full size for a slide or template, and 320 per slide for a sheet.")
        var width: Int?
        
        func validate() throws {
            if let width, !(16...8000).contains(width) {
                throw ValidationError("--width has to be from 16 to 8000.")
            }
        }
        
        @MainActor
        func write(_ image: CGImage?) throws -> URL {
            @Dependency(\.fileManager) var fileManager
            let url = Paths.url(output)
            
            guard let data = image?.pngData() else {
                throw CommandError(.failure, "The image couldn't be drawn.")
            }
            
            try fileManager.write(data, to: url)
            return url
        }
    }
    
    // MARK: - Slide
    
    struct SlideImage: ToolCommand {
        static let configuration = CommandConfiguration(
            commandName: "slide",
            abstract: "Draw one slide on one device.",
            discussion: """
            Examples:
              stagehand render slide 1 -p Shots.stagehand -o slide.png --width 600
              stagehand render slide "Read the Land" -p Shots.stagehand --device ipad --locale de -o slide.png
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        @OptionGroup var image: ImageOptions
        
        @Argument(help: "The slide's number, title, slug or ID.")
        var slide: String
        
        @Option(help: "The device to draw it on. Defaults to the project's first.")
        var device: DeviceClass?
        
        @Option(help: "The language to draw it in. Defaults to the source language.")
        var locale: String?
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let slide = try session.slide(slide)
            let target = try session.target(for: device)
            
            if let locale {
                try session.checkLocale(locale)
            }
            
            let set = session.project.sets(containing: slide.id).first ?? session.project.mainLineup
            let cell = CellID(setID: set.id, slideID: slide.id, targetID: target.id)
            
            guard let scene = session.coordinator.scene(for: cell, locale: locale ?? session.project.sourceLocale) else {
                throw CommandError(.failure, "\(slide.title) couldn't be drawn.")
            }
            
            let names = session.elementNames(for: slide, on: target.deviceClass)
            let url = try image.write(Drawing.image(of: scene, width: image.width, in: session))
            return CommandResult(
                "Drew \(slide.title) on \(target.name) to \(url.plainPath).",
                data: ["path": .string(url.plainPath), "scene": Drawing.describe(scene, names: names)],
                warnings: scene.flags.map(\.message)
            )
        }
    }
    
    // MARK: - Template
    
    struct TemplateImage: ToolCommand {
        static let configuration = CommandConfiguration(
            commandName: "template",
            abstract: "Draw a template with its placeholder text.",
            discussion: """
            Examples:
              stagehand render template Straight -p Shots.stagehand -o template.png --width 600
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        @OptionGroup var image: ImageOptions
        
        @Argument(help: "The template's name or ID.")
        var template: String
        
        @Option(help: "The device to draw it on. Defaults to the project's first.")
        var device: DeviceClass?
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let template = try session.template(template)
            let target = try session.target(for: device)
            
            guard template.layouts[target.deviceClass] != nil else {
                throw CommandError(.invalid, "\(template.name) has no layout for \(target.deviceClass.displayName).", hint: "Add one with `stagehand template layout add`.")
            }
            
            guard let scene = session.coordinator.templateScene(template.id, targetID: target.id) else {
                throw CommandError(.failure, "\(template.name) couldn't be drawn.")
            }
            
            let url = try image.write(Drawing.image(of: scene, width: image.width, in: session))
            return CommandResult("Drew \(template.name) on \(target.name) to \(url.plainPath).", data: ["path": .string(url.plainPath), "scene": Drawing.describe(scene, names: template.elementNames)])
        }
    }
    
    // MARK: - Sheet
    
    struct Sheet: ToolCommand {
        static let configuration = CommandConfiguration(
            abstract: "Draw every slide in one image: a row per size, in order.",
            discussion: """
            The JSON output lists what's in each row, left to right.
            
            Examples:
              stagehand render sheet -p Shots.stagehand -o sheet.png
              stagehand render sheet -p Shots.stagehand --device iphone --locale de -o sheet.png --width 240
            """
        )
        
        @OptionGroup var output: OutputOptions
        @OptionGroup var document: DocumentOptions
        @OptionGroup var image: ImageOptions
        
        @Option(name: .customLong("device"), help: "Only this device. Repeat it for more.")
        var devices: [DeviceClass] = []
        
        @Option(help: "The language to draw in. Defaults to the source language.")
        var locale: String?
        
        @Option(help: "A custom product page, instead of the main lineup.")
        var page: String?
        
        func execute() async throws -> CommandResult {
            let session = try await ProjectSession.open(document)
            let set = try session.page(page)
            let width = image.width ?? 320
            
            if let locale {
                try session.checkLocale(locale)
            }
            
            var rows: [(target: DeviceTarget, images: [CGImage])] = []
            var data: [JSONValue] = []
            
            for target in set.resolvedTargets() where devices.isEmpty || devices.contains(target.deviceClass) {
                let slides = session.project.slides(in: set, on: target.deviceClass)
                let images = try slides.map { slide in
                    let cell = CellID(setID: set.id, slideID: slide.id, targetID: target.id)
                    
                    guard let scene = session.coordinator.scene(for: cell, locale: locale ?? session.project.sourceLocale),
                          let image = Drawing.image(of: scene, width: width, in: session) else {
                        throw CommandError(.failure, "\(slide.title) couldn't be drawn on \(target.name).")
                    }
                    
                    return image
                }
                
                if !images.isEmpty {
                    rows.append((target, images))
                    data.append(["target": .string(target.id), "device": .string(target.deviceClass.argument), "slides": .array(slides.map { .string($0.title) })])
                }
            }
            
            guard !rows.isEmpty else {
                throw CommandError(.invalid, "There are no slides to draw.", hint: "Add one with `stagehand slide add`.")
            }
            
            let url = try image.write(Drawing.sheet(rows.map(\.images)))
            return CommandResult("Drew \(rows.reduce(0) { $0 + $1.images.count }) images to \(url.plainPath).", data: ["path": .string(url.plainPath), "rows": .array(data)])
        }
    }
}

/// Drawing scenes, and describing them in numbers.
@MainActor
enum Drawing {
    static func image(of scene: ResolvedScene, width: Int?, in session: ProjectSession) -> CGImage? {
        SceneRenderer.render(scene, images: session.coordinator.images(for: scene), scale: width.map { Double($0) / scene.canvas.width } ?? 1)
    }
    
    /// Rows of images on a neutral background.
    static func sheet(_ rows: [[CGImage]]) -> CGImage? {
        let gap = 24
        let width = rows.map { row in row.reduce(gap) { $0 + $1.width + gap } }.max() ?? 0
        let height = rows.reduce(gap) { $0 + ($1.map(\.height).max() ?? 0) + gap }
        
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return nil
        }
        
        context.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        var top = height - gap
        
        for row in rows {
            var x = gap
            
            for image in row {
                context.draw(image, in: CGRect(x: x, y: top - image.height, width: image.width, height: image.height))
                x += image.width + gap
            }
            
            top -= (row.map(\.height).max() ?? 0) + gap
        }
        
        return context.makeImage()
    }
    
    /// Where everything in a scene is, in pixels of the export, so layout can be checked without looking at it.
    static func describe(_ scene: ResolvedScene, names: [String: String] = [:]) -> JSONValue {
        let canvas = CGRect(origin: .zero, size: scene.canvas)
        
        let elements = scene.elements.compactMap { element -> JSONValue? in
            guard let frame = scene.frame(of: element) else {
                return nil
            }
            
            var data: [String: JSONValue] = [
                "element": .string(element.label),
                "name": .string(names[element.label] ?? element.label),
                "frame": rect(frame),
                "insideCanvas": .bool(canvas.insetBy(dx: -0.5, dy: -0.5).contains(frame)),
            ]
            
            if let text = text(of: element, in: scene) {
                data["text"] = .string(text.string)
                data["lines"] = .int(text.lineCount)
                data["fontSize"] = .double(rounded(text.font.size))
            }
            
            return .object(data)
        }
        
        return [
            "canvas": ["width": .int(Int(scene.canvas.width)), "height": .int(Int(scene.canvas.height))],
            "elements": .array(elements),
            "overlaps": .array(overlaps(in: scene, names: names).map { .array([.string($0.0), .string($0.1)]) }),
            "flags": .array(scene.flags.map { ["severity": .string($0.severity.label), "message": .string($0.message)] }),
        ]
    }
    
    private static func text(of element: ElementRef, in scene: ResolvedScene) -> ResolvedText? {
        switch element {
        case .primary: scene.primary
        case .secondary: scene.secondary
        case .device: nil
        case let .extra(id): if case let .text(text) = scene.extra(id)?.content { text } else { nil }
        }
    }
    
    /// Text that runs over other text or a device, which is easy to miss without looking at the image: a headline
    /// that wraps to one more line grows into what's under it.
    static func overlaps(in scene: ResolvedScene, names: [String: String]) -> [(String, String)] {
        let elements = scene.elements.compactMap { element in scene.frame(of: element).map { (element: element, frame: $0, isText: text(of: element, in: scene)?.string.isEmpty == false) } }
        var pairs: [(String, String)] = []
        
        for (index, first) in elements.enumerated() {
            for second in elements[(index + 1)...] where first.isText || second.isText {
                let shared = first.frame.intersection(second.frame)
                
                // Touching edges aren't an overlap.
                if !shared.isNull, shared.width > 1, shared.height > 1 {
                    pairs.append((names[first.element.label] ?? first.element.label, names[second.element.label] ?? second.element.label))
                }
            }
        }
        
        return pairs
    }
    
    nonisolated static func rect(_ rect: CGRect) -> JSONValue {
        ["x": .double(rounded(rect.minX)), "y": .double(rounded(rect.minY)), "width": .double(rounded(rect.width)), "height": .double(rounded(rect.height))]
    }
    
    nonisolated static func rounded(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }
}

extension Template {
    /// The extra elements' names, by ID.
    var elementNames: [String: String] {
        Dictionary(uniqueKeysWithValues: elements.map { ($0.id, $0.name) })
    }
}

extension ProjectSession {
    func elementNames(for slide: Slide, on device: DeviceClass) -> [String: String] {
        project.style.resolvedTemplate(slide.template[device], for: device)?.template.elementNames ?? [:]
    }
}

extension ElementRef {
    /// `primary`, `secondary`, `device`, or an extra element's ID.
    var label: String {
        switch self {
        case .primary: "primary"
        case .secondary: "secondary"
        case .device: "device"
        case let .extra(id): id
        }
    }
}
#endif
