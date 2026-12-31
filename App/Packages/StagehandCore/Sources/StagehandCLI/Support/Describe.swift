#if os(macOS)
import Foundation
import StagehandCore
import StagehandModel

/// Short descriptions of a project's parts, for `show` and `list` commands.
enum Describe {
    static func project(_ project: Project) -> JSONValue {
        [
            "name": .string(project.name),
            "bundleID": JSONValue(project.bundleID),
            "devices": .array(project.devices.map { .string($0.argument) }),
            "targets": .array(project.targets.map(JSONValue.string)),
            "sourceLocale": .string(project.sourceLocale),
            "listingLocales": .array(project.listingLocales.map(JSONValue.string)),
            "appLocales": .array(project.appLocales.map(JSONValue.string)),
            "templateSet": .string(project.style.name),
            "templates": .array(project.style.templates.map(template)),
            "slides": .array(project.slides(in: project.mainLineup).enumerated().map { slide($1, number: $0 + 1, in: project) }),
            "drafts": .array(project.drafts.map { slide($0, number: nil, in: project) }),
            "pages": .array(project.sets.dropFirst().map { page($0, in: project) }),
            "isLinked": .bool(project.appLink != nil),
        ]
    }
    
    static func template(_ template: Template) -> JSONValue {
        [
            "id": .string(template.id.rawValue),
            "name": .string(template.name),
            "devices": .array(DeviceClass.allCases.filter { template.layouts[$0] != nil }.map { .string($0.argument) }),
            "elements": .array(template.elements.map { ["id": .string($0.id), "name": .string($0.name), "kind": .string($0.kind.rawValue)] }),
        ]
    }
    
    static func page(_ page: ShotSet, in project: Project) -> JSONValue {
        [
            "id": .string(page.id.uuidString),
            "name": .string(page.name),
            "pageID": JSONValue(page.customProductPageID.flatMap { $0.isEmpty ? nil : $0 }),
            "slides": .array(project.slides(in: page).map { ["id": .string($0.id.uuidString), "title": .string($0.title)] }),
        ]
    }
    
    /// A slide as each of the project's devices shows it, in the source language.
    static func slide(_ slide: Slide, number: Int?, in project: Project) -> JSONValue {
        var devices: [String: JSONValue] = [:]
        
        for device in project.devices {
            let text = { (role: TextRole) in
                JSONValue(slide.text(role).text(for: device, locale: project.sourceLocale, source: project.sourceLocale)?.text)
            }
            devices[device.argument] = [
                "on": .bool(slide.isOn(device)),
                "template": .string(slide.template[device].rawValue),
                "captureKey": .string(slide.captureKey[device]),
                "primary": text(.primary),
                "secondary": text(.secondary),
                "detached": .bool(slide.detachments[device].map { !$0.isEmpty } ?? false),
            ]
        }
        
        return [
            "id": .string(slide.id.uuidString),
            "number": number.map(JSONValue.int) ?? .null,
            "title": .string(slide.title),
            "slug": .string(slide.slug),
            "devices": .object(devices),
        ]
    }
    
    static func slideLines(_ project: Project) -> [String] {
        let slides = project.slides(in: project.mainLineup)
        
        guard !slides.isEmpty || !project.drafts.isEmpty else {
            return ["  None yet. Add one with `stagehand slide add`."]
        }
        
        return slides.enumerated().map { index, slide in
            let off = project.devices.filter { !slide.isOn($0) }.map(\.argument)
            return "  \(index + 1). \(slide.title)\(off.isEmpty ? "" : " (off for \(off.joined(separator: ", ")))")"
        } + project.drafts.map { "  –  \($0.title) (draft)" }
    }
}
#endif
