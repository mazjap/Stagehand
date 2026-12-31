#if os(macOS)
import ArgumentParser
import Foundation
import StagehandCore
import StagehandModel

/// Where an edit to a linked value goes.
///
/// Unlike the app (where an edit on a device changes the shared value until that device has its own), naming a device
/// always means only that device, so a script never changes more than it says.
struct LinkOptions: ParsableArguments {
    @Option(help: "Change it on this device only. Without this, it changes on every device that doesn't have its own.")
    var device: DeviceClass?
    
    @Flag(help: "Go back to the shared value on --device.")
    var revert = false
    
    func validate() throws {
        if revert && device == nil {
            throw ValidationError("--revert needs --device.")
        }
    }
    
    /// Sets a linked value for the device, or the shared one.
    func set<Value>(_ value: Value, on varying: inout Varying<Value>) {
        varying.set(value, for: device ?? .phone, scope: device == nil ? .shared : .override)
    }
    
    /// Warns about the devices a shared edit doesn't reach.
    func warnings<Value>(_ varying: Varying<Value>, _ name: String, in project: Project) -> [String] {
        let kept = project.devices.filter(varying.isOverridden)
        return device == nil && !kept.isEmpty ? ["\(kept.map(\.displayName).joined(separator: ", ")) keeps its own \(name). Change it with --device, or drop it with --revert."] : []
    }
}

/// A distance: pixels of the exported image, or a percentage of its width (or height, for `--y`).
struct Length: ExpressibleByArgument, Hashable {
    var value: Double
    var isPercentage: Bool
    
    init?(argument: String) {
        isPercentage = argument.hasSuffix("%")
        
        guard let value = Double(isPercentage ? String(argument.dropLast()) : argument), value.isFinite else {
            return nil
        }
        
        self.value = value
    }
    
    func pixels(of total: Double) -> Double {
        isPercentage ? total * value / 100 : value
    }
}

extension BoxAnchor: ExpressibleByArgument {}
extension TextAlign: ExpressibleByArgument {}
extension VerticalAlign: ExpressibleByArgument {}
extension LetterCase: ExpressibleByArgument {}
extension TextRole: ExpressibleByArgument {}
extension TemplateElement.Kind: ExpressibleByArgument {}

/// Where to put an element. Anything left out stays as it is.
struct PlacementOptions: ParsableArguments {
    @Option(parsing: .unconditional, help: "The anchor point's distance from the left, in pixels or as a percentage of the width.")
    var x: Length?
    
    @Option(parsing: .unconditional, help: "The anchor point's distance from the top, in pixels or as a percentage of the height.")
    var y: Length?
    
    @Option(help: "The element's width, in pixels or as a percentage of the image's. Its height follows.")
    var width: Length?
    
    @Option(parsing: .unconditional, help: "Degrees clockwise. Text doesn't rotate.")
    var rotation: Double?
    
    @Option(help: "The point of the element that --x and --y place, and that it grows from.")
    var anchor: BoxAnchor?
    
    @Option(help: "How text lines up in its box.")
    var align: TextAlign?
    
    var isEmpty: Bool {
        x == nil && y == nil && width == nil && rotation == nil && anchor == nil && align == nil
    }
    
    func validate() throws {
        if isEmpty {
            throw ValidationError("Pass at least one of --x, --y, --width, --rotation, --anchor and --align.")
        }
        
        if let width, width.value <= 0 {
            throw ValidationError("--width has to be more than 0.")
        }
    }
}

extension ProjectSession {
    /// Places an element of what's selected: a template's layout, or a slide's own placement once it's detached.
    func place(_ element: ElementRef, _ options: PlacementOptions, isText: Bool) throws -> JSONValue {
        if isText && options.rotation != nil {
            throw CommandError(.invalid, "Text doesn't rotate.")
        }
        
        if !isText && options.align != nil {
            throw CommandError(.invalid, "--align is for text.")
        }
        
        guard coordinator.canvasScene?.frame(of: element) != nil else {
            throw CommandError(.invalid, "That element doesn't show on this device.", hint: "Show it with `stagehand template element show`.")
        }
        
        // The anchor first: changing it keeps the element where it is, and the position is the new anchor's.
        if let anchor = options.anchor {
            canvas.handle(.setAnchor(element, anchor))
        }
        
        guard let size = coordinator.canvasScene?.canvas else {
            throw CommandError(.failure, "The layout couldn't be measured.")
        }
        
        if let width = options.width {
            canvas.handle(.setWidth(element, width.pixels(of: size.width)))
        }
        
        if let rotation = options.rotation {
            canvas.handle(.setRotation(element, rotation))
        }
        
        if let align = options.align {
            setAlignment(align, of: element)
        }
        
        if options.x != nil || options.y != nil {
            canvas.handle(.select(element))
            
            guard var point = canvas.arrangement?.point else {
                throw CommandError(.failure, "The element couldn't be measured.")
            }
            
            point.x = options.x?.pixels(of: size.width) ?? point.x
            point.y = options.y?.pixels(of: size.height) ?? point.y
            canvas.handle(.setPosition(element, point))
        }
        
        try throwAlert()
        return placement(of: element)
    }
    
    private func setAlignment(_ align: TextAlign, of element: ElementRef) {
        if coordinator.isEditingTemplate {
            coordinator.handle(.editTemplate("Change Text Layout") { template, device in
                guard case var .text(text)? = template.layouts[device]?.placement(for: element) else { return }
                text.alignment = align
                template.layouts[device]?.setPlacement(.text(text), for: element)
            })
        } else {
            coordinator.handle(.editSlide("Change Text Layout") { slide, device in
                guard case var .text(text)? = slide.detachments[device]?.placement(for: element) else { return }
                text.alignment = align
                slide.detachments[device]?.setPlacement(.text(text), for: element)
            })
        }
    }
    
    /// Where an element of what's selected is now, in pixels.
    func placement(of element: ElementRef) -> JSONValue {
        canvas.handle(.select(element))
        
        guard let arrangement = canvas.arrangement else {
            return .null
        }
        
        return [
            "element": .string(element.label),
            "anchor": .string(arrangement.anchor.rawValue),
            "x": .double(Drawing.rounded(arrangement.point.x)),
            "y": .double(Drawing.rounded(arrangement.point.y)),
            "width": .double(Drawing.rounded(arrangement.size.width)),
            "height": .double(Drawing.rounded(arrangement.size.height)),
            "rotation": arrangement.rotation.map { .double(Drawing.rounded($0)) } ?? .null,
        ]
    }
    
    func isText(_ element: ElementRef, in template: Template) -> Bool {
        switch element {
        case .primary, .secondary: true
        case .device: false
        case let .extra(id): template.element(id)?.kind == .text
        }
    }
    
    /// The devices an edit covers: the one named, or all of the project's.
    func devices(_ device: DeviceClass?) throws -> [DeviceClass] {
        guard let device else {
            return project.devices
        }
        
        _ = try target(for: device)
        return [device]
    }
}

extension ProjectSession {
    /// Warns about text that's still its template's sample text, which nobody means to publish. In the app it's plain to
    /// see, but a script only sees that the slide has text.
    func placeholderWarnings(_ slides: [Slide]) -> [String] {
        slides.flatMap { slide in
            TextRole.allCases.compactMap { role in
                let isPlaceholder = project.devices.contains { device in
                    let text = (role == .primary ? slide.primary : slide.secondary)[device][project.sourceLocale]
                    let sample = project.style.resolvedTemplate(slide.template[device], for: device)?.template.placeholder.text(role)
                    return text?.isEmpty == false && text == sample
                }
                
                return isPlaceholder ? "\(slide.title)'s \(role.rawValue) text is still the template's sample text. Set it with `stagehand slide text`, or make it \"\" for none." : nil
            }
        }
    }
}

/// Deleting asks a person, or needs `--yes`.
struct ConfirmOptions: ParsableArguments {
    @Flag(name: .shortAndLong, help: "Don't ask before deleting.")
    var yes = false
    
    func confirm(_ question: String) throws {
        if yes {
            return
        }
        
        guard let answer = CommandIO.current.ask("\(question) [y/N] ") else {
            throw CommandError(.usage, "\(question) Pass --yes to confirm.")
        }
        
        guard ["y", "yes"].contains(answer.lowercased()) else {
            throw CommandError(.failure, "Nothing was deleted.")
        }
    }
}

/// Turns a list's position (from 1) into where `move(fromOffsets:toOffset:)` puts an item.
func moveOffset(from index: Int, toPosition position: Int, count: Int) throws -> Int {
    guard (1...max(count, 1)).contains(position) else {
        throw CommandError(.invalid, "There's no position \(position).", hint: "Positions go from 1 to \(count).")
    }
    
    return position - 1 > index ? position : position - 1
}
#endif
