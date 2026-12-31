import DependenciesTestSupport
import Foundation
@testable import StagehandCLI
@testable import StagehandCore
import StagehandModel
import Testing

@MainActor
@Suite(.dependencies)
struct EditingCommandTests {
    private let harness = CommandHarness()
    
    private func slides() throws -> [Slide] {
        let project = try harness.project()
        return project.slides(in: project.mainLineup)
    }
    
    // MARK: - Projects
    
    @Test func aNewProjectNeverReplacesOne() async throws {
        await harness.makeProject()
        let before = try harness.bytes()
        #expect(await harness.run("project", "new", harness.path).status == .invalid)
        #expect(try harness.bytes() == before)
        #expect(try harness.project().devices == [.phone, .pad])
    }
    
    @Test func settingAndDerivingProjects() async throws {
        await harness.makeProject()
        await harness.edit("project", "set", "--name", "Trek", "--bundle-id", "com.example.trek")
        await harness.edit("slide", "add", "--title", "One", "--primary", "Hello")
        #expect(try harness.project().name == "Trek")
        #expect(try harness.project().bundleID == "com.example.trek")
        
        await harness.edit("project", "derive", "/work/Other.stagehand", "--slides")
        let shown = await harness.run("project", "show", "-p", "/work/Other.stagehand", "--json")
        #expect(shown.json["data"]?["name"] == "Other")
        #expect(shown.json["data"]?["slides"]?[0]?["title"] == "One")
    }
    
    // MARK: - Slides
    
    @Test func addingSlidesInOrder() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "Read the Land", "--primary", "Read it", "--secondary", "With maps")
        await harness.edit("slide", "add", "--title", "Offline", "--template", "tilted", "--at", "1", "--capture-key", "no-signal")
        let slides = try slides()
        #expect(slides.map(\.title) == ["Offline", "Read the Land"])
        #expect(slides[0].captureKey.base == "no-signal")
        #expect(slides[0].template.base == "tilted")
        #expect(slides[1].captureKey.base == "read-the-land")
        #expect(slides[1].primary.base == ["en-US": "Read it"])
        #expect(slides[1].secondary.base == ["en-US": "With maps"])
    }
    
    @Test func movingDuplicatingAndRemoving() async throws {
        await harness.makeProject()
        
        for title in ["A", "B", "C"] {
            await harness.edit("slide", "add", "--title", title)
        }
        
        await harness.edit("slide", "move", "3", "--to", "1")
        #expect(try slides().map(\.title) == ["C", "A", "B"])
        await harness.edit("slide", "move", "C", "--to", "2")
        #expect(try slides().map(\.title) == ["A", "C", "B"])
        await harness.edit("slide", "move", "1", "--to", "3")
        #expect(try slides().map(\.title) == ["C", "B", "A"])
        await harness.edit("slide", "duplicate", "2", "--title", "B2")
        #expect(try slides().map(\.title) == ["C", "B", "B2", "A"])
        await harness.edit("slide", "remove", "B2")
        #expect(try harness.project().drafts.map(\.title) == ["B2"])
        await harness.edit("slide", "restore", "B2")
        #expect(try slides().map(\.title) == ["C", "B", "A", "B2"])
        #expect(await harness.run("slide", "move", "1", "--to", "9", "-p", harness.path).status == .invalid)
    }
    
    @Test func textIsSharedUnlessADeviceIsNamed() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "A", "--primary", "Shared")
        await harness.edit("slide", "text", "1", "--primary", "Bigger", "--device", "ipad")
        await harness.edit("slide", "text", "1", "--primary", "New")
        var text = try #require(try slides().first).primary
        #expect(text.base["en-US"] == "New")
        #expect(text.overrides[.pad]?["en-US"] == "Bigger")
        #expect(text.overrides[.phone] == nil)
        
        await harness.edit("slide", "text", "1", "--revert", "--device", "ipad")
        text = try #require(try slides().first).primary
        #expect(text.overrides.isEmpty)
    }
    
    @Test func aSharedEditSaysWhichDevicesKeepTheirOwn() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "A")
        await harness.edit("slide", "template", "1", "Zoomed", "--device", "ipad")
        let output = await harness.run("slide", "template", "1", "Tilted", "-p", harness.path)
        #expect(output.errors.contains("iPad keeps its own template"))
        #expect(try slides()[0].template[.phone] == "tilted")
        #expect(try slides()[0].template[.pad] == "zoomed")
        await harness.edit("slide", "template", "1", "--revert", "--device", "ipad")
        #expect(try slides()[0].template[.pad] == "tilted")
    }
    
    @Test func captureKeysAndDevicesPerSlide() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "A")
        await harness.edit("slide", "capture-key", "1", "map")
        await harness.edit("slide", "capture-key", "1", "map-wide", "--device", "ipad")
        await harness.edit("slide", "off", "1", "--device", "ipad")
        var slide = try slides()[0]
        #expect(slide.captureKey[.phone] == "map")
        #expect(slide.captureKey[.pad] == "map-wide")
        #expect(slide.excludedDevices == [.pad])
        await harness.edit("slide", "on", "1")
        await harness.edit("slide", "capture-key", "1", "--revert", "--device", "ipad")
        slide = try slides()[0]
        #expect(slide.excludedDevices.isEmpty)
        #expect(slide.captureKey[.pad] == "map")
    }
    
    @Test func placingOnASlideNeedsDetaching() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "A")
        let refused = await harness.run("slide", "place", "1", "device", "--y", "50%", "-p", harness.path)
        #expect(refused.status == .invalid)
        #expect(refused.errors.contains("--detach"))
        
        let data = await harness.edit("slide", "place", "1", "device", "--x", "100", "--y", "50%", "--width", "50%", "--rotation", "-10", "--anchor", "topLeading", "--detach")
        let placement = data["placement"]
        #expect(placement?["x"] == 100)
        #expect(placement?["y"] == 1434)
        #expect(placement?["width"] == 660)
        #expect(placement?["rotation"] == -10)
        #expect(try slides()[0].isDetached(.device, on: .phone))
        #expect(try !slides()[0].isDetached(.device, on: .pad))
        
        await harness.edit("slide", "reattach", "1")
        #expect(try slides()[0].detachments.isEmpty)
    }
    
    @Test func deletingAsksOrNeedsYes() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "A")
        #expect(await harness.run("slide", "delete", "1", "-p", harness.path).status == .usage)
        harness.answer = "n"
        #expect(await harness.run("slide", "delete", "1", "-p", harness.path).status == .failure)
        #expect(try slides().count == 1)
        harness.answer = "y"
        #expect(await harness.run("slide", "delete", "1", "-p", harness.path).status == .success)
        #expect(try harness.project().slides.isEmpty)
    }
    
    @Test func anAmbiguousNameListsItsMatches() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "Map")
        await harness.edit("slide", "add", "--title", "Map")
        let output = await harness.run("slide", "rename", "map", "X", "-p", harness.path)
        #expect(output.status == .notFound)
        #expect(output.errors.contains(try slides()[1].id.uuidString))
    }
    
    // MARK: - Pages, devices and languages
    
    @Test func customProductPages() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "A")
        await harness.edit("slide", "add", "--title", "B")
        await harness.edit("page", "add", "Hikers", "--page-id", "abc")
        await harness.edit("page", "move-slide", "Hikers", "2", "--to", "1")
        #expect(try slides().map(\.title) == ["A", "B"])
        await harness.edit("page", "remove-slide", "Hikers", "2")
        await harness.edit("slide", "split", "B", "--page", "Hikers")
        await harness.edit("page", "add-slide", "Hikers", "A")
        await harness.edit("page", "rename", "Hikers", "Climbers")
        let project = try harness.project()
        let page = try #require(project.sets.last)
        #expect(page.name == "Climbers")
        #expect(page.customProductPageID == "abc")
        #expect(page.slideIDs.count == 2)
        #expect(page.slideIDs.first != project.slideOrder[1])
        await harness.edit("page", "remove", "Climbers", "--yes")
        #expect(try harness.project().sets.count == 1)
    }
    
    @Test func devicesSizesAndLanguages() async throws {
        await harness.makeProject("iphone")
        await harness.edit("slide", "add", "--title", "A")
        await harness.edit("device", "add", "ipad", "--without-slides")
        await harness.edit("target", "add", "iphone-dynamic-island-medium")
        await harness.edit("locale", "add", "de-DE")
        await harness.edit("locale", "add", "fr-FR", "--for", "listing")
        await harness.edit("locale", "map", "de-DE", "--language", "de")
        var project = try harness.project()
        #expect(project.devices == [.phone, .pad])
        #expect(try slides()[0].excludedDevices == [.pad])
        #expect(project.targets.contains("iphone-dynamic-island-medium"))
        #expect(project.listingLocales == ["en-US", "de-DE", "fr-FR"])
        #expect(project.appLocales == ["en-US", "de-DE"])
        #expect(project.localeMap["de-DE"]?.language == "de")
        
        await harness.edit("device", "remove", "ipad")
        await harness.edit("target", "remove", "iphone-dynamic-island-medium")
        await harness.edit("locale", "remove", "fr-FR")
        project = try harness.project()
        #expect(project.devices == [.phone])
        #expect(!project.targets.contains("iphone-dynamic-island-medium"))
        #expect(project.listingLocales == ["en-US", "de-DE"])
        #expect(await harness.run("device", "remove", "iphone", "-p", harness.path).status == .invalid)
        #expect(await harness.run("target", "add", "ipad-13", "-p", harness.path).status == .invalid)
    }
    
    // MARK: - Templates
    
    @Test func templatesAndTheirElements() async throws {
        await harness.makeProject()
        await harness.edit("template", "duplicate", "Straight", "Low")
        await harness.edit("template", "move", "Low", "--to", "1")
        await harness.edit("template", "placeholder", "Low", "--primary", "Headline")
        await harness.edit("template", "element", "add", "Low", "Badge", "--kind", "text")
        await harness.edit("template", "element", "text-style", "Low", "Badge", "primary")
        await harness.edit("template", "element", "hide", "Low", "secondary", "--device", "ipad")
        await harness.edit("template", "place", "Low", "device", "--y", "70%")
        await harness.edit("template", "glow", "Low", "--off", "--device", "ipad")
        await harness.edit("template", "bezel", "Low", "none")
        let template = try #require(try harness.project().style.templates.first)
        let badge = try #require(template.elements.first)
        #expect(template.name == "Low")
        #expect(template.placeholder.primary == "Headline")
        #expect(badge.name == "Badge")
        #expect(badge.textStyle == .primary)
        #expect(template.layouts[.phone]?.extras[badge.id] != nil)
        #expect(template.layouts[.pad]?.extras[badge.id] != nil)
        #expect(template.layouts[.pad]?.hiddenElements == [.secondary])
        #expect(template.layouts[.phone]?.hiddenElements == [])
        #expect(abs((template.layouts[.phone]?.device.position.y ?? 0) - 0.7) < 0.0001)
        #expect(template.layouts[.pad]?.device.glow == nil)
        #expect(template.layouts[.phone]?.device.glow != nil)
        #expect(template.layouts[.phone]?.device.bezel == BezelChoice.none)
        
        await harness.edit("slide", "add", "--title", "A", "--template", "Low")
        await harness.edit("slide", "content", "1", "Badge", "--text", "New")
        #expect(try slides()[0].extraContent[badge.id]?.text?.base["en-US"] == "New")
        #expect(await harness.run("slide", "content", "1", "Badge", "--capture-key", "x", "-p", harness.path).status == .invalid)
        
        await harness.edit("template", "layout", "remove", "Low", "ipad", "--yes")
        await harness.edit("template", "layout", "add", "Low", "ipad", "--from", "iphone")
        await harness.edit("template", "element", "remove", "Low", "Badge", "--yes")
        await harness.edit("template", "delete", "Low", "--yes")
        #expect(try harness.project().style.templates.map(\.name) == ["Straight", "Tilted", "Zoomed"])
        #expect(try slides()[0].template.base == "straight")
    }
    
    // MARK: - Styles
    
    @Test func stylingText() async throws {
        await harness.makeProject()
        await harness.edit("style", "color", "brand", "#112233")
        await harness.edit("style", "text", "primary", "--size", "132", "--color", "brand", "--font", "system-bold", "--case", "lowercase")
        await harness.edit("style", "text", "primary", "--size", "5%", "--device", "ipad")
        var style = try harness.project().style
        #expect(style.colors["brand"]?.hex == "#112233")
        #expect(abs(style.primary.size[.phone] - 0.1) < 0.0001)
        #expect(abs(style.primary.size[.pad] - 0.05) < 0.0001)
        #expect(style.primary.colorToken.base == "brand")
        #expect(style.primary.font.base == .systemBold)
        #expect(style.primary.font.overrides.isEmpty)
        #expect(style.primary.letterCase.base == .lowercase)
        
        await harness.edit("style", "background", "brand", "background", "--angle", "45")
        style = try harness.project().style
        #expect(style.background.base == .linearGradient(tokens: ["brand", "background"], angle: 45))
        #expect(await harness.run("style", "color", "brand", "--remove", "-p", harness.path).status == .invalid)
        #expect(await harness.run("style", "text", "primary", "--color", "nope", "-p", harness.path).status == .notFound)
        #expect(await harness.run("style", "text", "primary", "--font", "NoSuchFont-Bold", "-p", harness.path).status == .notFound)
    }
    
    @Test func savingToTheLibraryAndMerging() async throws {
        await harness.makeProject()
        await harness.edit("style", "rename", "Look")
        await harness.edit("style", "save", "--as-new")
        #expect(await harness.run("project", "new", "/work/Two.stagehand", "--template-set", "look").status == .success)
        
        // Both change the same color, and only the library changes another.
        await harness.edit("style", "color", "accent", "#111111")
        await harness.edit("style", "color", "subline", "#222222")
        await harness.edit("style", "save")
        #expect(await harness.run("style", "color", "accent", "#333333", "-p", "/work/Two.stagehand").status == .success)
        #expect(await harness.run("style", "check", "-p", "/work/Two.stagehand", "--json").json["data"]?["newerVersion"] != .null)
        
        let refused = await harness.run("style", "merge", "-p", "/work/Two.stagehand")
        #expect(refused.status == .invalid)
        #expect(refused.errors.contains("accent"))
        #expect(await harness.run("style", "merge", "--take", "project", "-p", "/work/Two.stagehand").status == .success)
        let colors = await harness.run("style", "show", "-p", "/work/Two.stagehand", "--json").json["data"]?["colors"]
        #expect(colors?["accent"] == "#333333")
        #expect(colors?["subline"] == "#222222")
    }
    
    @Test func templateSetFilesAreEditedTheSameWay() async throws {
        let path = "/work/Look.stagehandstyle"
        #expect(await harness.run("style", "new", path, "--starter", "lightClean").status == .success)
        #expect(await harness.run("template", "place", "Straight", "device", "--width", "50%", "-p", path).status == .success)
        #expect(await harness.run("style", "color", "accent", "#010203", "-p", path).status == .success)
        #expect(await harness.run("style", "show", "-p", path, "--json").json["data"]?["colors"]?["accent"] == "#010203")
        #expect(await harness.run("export", "-p", path, "-o", "/work/out").status == .invalid)
    }
    
    // MARK: - Captures and strings
    
    @Test func importingCaptures() async throws {
        await harness.makeProject()
        await harness.edit("slide", "add", "--title", "Map")
        try harness.files.write(CommandHarness.png(width: 1320, height: 2868), to: URL(filePath: "/shots/Map.png"))
        try harness.files.write(CommandHarness.png(width: 2064, height: 2752), to: URL(filePath: "/shots/pad.png"))
        try harness.files.write(CommandHarness.png(width: 10, height: 10), to: URL(filePath: "/bad/tiny.png"))
        await harness.edit("capture", "import", "/shots/Map.png", "/shots/pad.png", "--slide", "1")
        let expected = [CaptureAddress(key: "map", deviceClass: .pad, locale: "en-US"), CaptureAddress(key: "map", deviceClass: .phone, locale: "en-US")]
        #expect(try harness.contents().captures.records.keys.sorted() == expected)
        
        let before = try harness.bytes()
        #expect(await harness.run("capture", "import", "/shots", "/bad", "-p", harness.path).status == .invalid)
        #expect(try harness.bytes() == before)
        await harness.edit("capture", "remove", "map", "--device", "ipad", "--yes")
        #expect(try harness.contents().captures.records.count == 1)
    }
    
    @Test func stringsRoundTrip() async throws {
        await harness.makeProject()
        await harness.edit("locale", "add", "de")
        await harness.edit("slide", "add", "--title", "A", "--primary", "Hello")
        await harness.edit("strings", "export", "-o", "/work/m.xcstrings")
        let catalog = String(decoding: try harness.files.read(URL(filePath: "/work/m.xcstrings")), as: UTF8.self).replacing("Hello", with: "Howdy")
        try harness.files.write(Data(catalog.utf8), to: URL(filePath: "/work/m.xcstrings"))
        await harness.edit("strings", "import", "/work/m.xcstrings")
        #expect(try slides()[0].primary.base["en-US"] == "Howdy")
    }
    
    /// Regression test: a slide added without its second line kept the template's sample text, and nothing said so
    /// before it was exported.
    @Test func sampleTextLeftOnASlideWarns() async throws {
        let harness = CommandHarness()
        await harness.makeProject("iphone")
        let added = await harness.run("slide", "add", "--title", "Land", "--primary", "Read the land", "-p", harness.path)
        #expect(added.errors.contains("Land's secondary text is still the template's sample text"))
        #expect(!added.errors.contains("primary"))
        #expect(await harness.run("project", "validate", "-p", harness.path).errors.contains("sample text"))
        
        let blank = await harness.run("slide", "text", "1", "--secondary", "", "-p", harness.path)
        #expect(blank.status == .success, "\(blank.errors)")
        #expect(await !harness.run("project", "validate", "-p", harness.path).errors.contains("sample text"))
    }
}
