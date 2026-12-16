import AppKit
import CoreLocation
import IOKit.ps
import ServiceManagement
import WebKit

// Sage Dial — live clock wallpaper with a menu bar item.
// The colour list lives in ONE place: `const palette=[...]` in SageDial.html. This app and the screensaver read it from there.

// MARK: - Palette (read from the page)

struct Swatch { let name: String; let hex: String }

enum Palette {
    static func load(from html: String) -> [Swatch] {
        guard let start = html.range(of: "const palette="),
              let end = html.range(of: "]];", range: start.upperBound..<html.endIndex) else { return [] }
        let json = String(html[start.upperBound..<end.upperBound].dropLast())
        guard let data = json.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String]] else { return [] }
        return rows.compactMap { $0.count == 2 ? Swatch(name: $0[0], hex: $0[1].uppercased()) : nil }
    }
}

extension Palette {
    /// Reads `const colourGroups=[["Title", ["Name", ...]], ...];`. Colours not named in any group go into a last group "Other".
    static func groups(from html: String, palette: [Swatch]) -> [(title: String, indices: [Int])] {
        var result: [(title: String, indices: [Int])] = []
        if let start = html.range(of: "const colourGroups="),
           let end = html.range(of: "]]];", range: start.upperBound..<html.endIndex),
           let data = String(html[start.upperBound..<end.upperBound].dropLast()).data(using: .utf8),
           let rows = try? JSONSerialization.jsonObject(with: data) as? [[Any]] {
            for row in rows {
                guard row.count == 2, let title = row[0] as? String, let names = row[1] as? [String] else { continue }
                let indices = names.compactMap { n in palette.firstIndex { $0.name == n } }
                if !indices.isEmpty { result.append((title, indices)) }
            }
        }
        let used = Set(result.flatMap { $0.indices })
        let rest = palette.indices.filter { !used.contains($0) }
        if !rest.isEmpty { result.append((result.isEmpty ? "Colours" : "Other", Array(rest))) }
        return result
    }
}

func colour(hex: String) -> NSColor? {
    guard hex.count == 6, let v = Int(hex, radix: 16) else { return nil }
    return NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                   blue: CGFloat(v & 255) / 255, alpha: 1)
}

func hex(of colour: NSColor) -> String {
    let c = colour.usingColorSpace(.sRGB) ?? colour
    let r = Int((c.redComponent * 255).rounded()), g = Int((c.greenComponent * 255).rounded()), b = Int((c.blueComponent * 255).rounded())
    return String(format: "%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
}

func isHex(_ s: String) -> Bool { s.count == 6 && Int(s, radix: 16) != nil }

/// A small round colour dot for menu items. nil colour draws an empty ring (= Default).
func dot(_ fill: NSColor?) -> NSImage {
    let image = NSImage(size: NSSize(width: 14, height: 14))
    image.lockFocus()
    let path = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 11, height: 11))
    if let fill = fill { fill.setFill(); path.fill() }
    NSColor.gray.withAlphaComponent(fill == nil ? 0.9 : 0.6).setStroke()
    path.lineWidth = 1
    path.stroke()
    image.unlockFocus()
    image.isTemplate = false
    return image
}

// MARK: - Settings (UserDefaults, com.sagedial.wallpaper)

enum Settings {
    static let d = UserDefaults.standard

    /// Clock parts that can be coloured. Value: "default", "numbers" (same as numbers) or a colour RRGGBB.
    static let parts: [(key: String, title: String, defaultTitle: String, canMatchNumbers: Bool)] = [
        ("numbers", "Numbers", "Default (automatic)", false),
        ("ticks", "Minute Ticks", "Default (same as numbers)", false),
        ("markers", "Hour Markers", "Default (silver)", true),
        ("hands", "Hands", "Default (silver)", true),
        ("seconds", "Seconds Hand", "Default (silver)", true),
        ("centre", "Centre", "Default (silver)", true),
    ]
    static let strengths = [("Eighth", "eighth"), ("Quarter", "quarter"), ("Half", "half"),
                            ("Full", "full"), ("Double", "double"), ("Triple", "triple")]

    /// Themes: one per colour in the palette (keyed by its name). Picking one sets everything:
    /// background = that colour, night background, silver or coloured markers/hands, seconds-hand accent and dial style.
    /// The look field is kept for reference but NOT applied.
    /// night / seconds are palette names ("black" = near-black night, "" = seconds hand follows the other hands).
    /// Change any line freely.
    static let themes: [String: (night: String, coloured: Bool, seconds: String, look: String, dial: String)] = [
        "Chalk":        ("Midnight", false, "Terracotta",      "raised", "fine"),
        "Sage":           ("Spruce",      false, "",             "raised", "classic"),
        "Eucalyptus":         ("Lagoon",        false, "",             "dome",   "fine"),
        "Moss":          ("black",            true,  "",             "raised", "classic"),
        "Harbour":          ("Navy",          false, "Amber", "step",   "classic"),
        "Spruce":      ("Midnight", true,  "",             "raised", "minimal"),
        "Chestnut":          ("Damson",          false, "Chalk",    "dome",   "roman"),
        "Walnut":           ("black",            true,  "",             "raised", "quarters"),
        "Terracotta":          ("Mocha",        false, "",             "flat",   "classic"),
        "Amber":     ("Walnut",           false, "",             "raised", "fine"),
        "Mulberry":           ("Damson",          true,  "",             "step",   "roman"),
        "Damson":          ("black",            true,  "Terracotta",      "raised", "fine"),
        "Garnet":        ("black",            false, "",             "dome",   "quarters"),
        "Midnight": ("black",            true,  "Amber", "step",   "pilot"),
        "Navy":          ("Midnight", false, "",             "raised", "fine"),
        "Slate":            ("Midnight", true,  "",             "flat",   "minimal"),
        "Mocha":        ("Damson",          false, "Terracotta",      "dome",   "classic"),
        "Lagoon":        ("Midnight", true,  "",             "raised", "classic"),
        "Poppy":            ("Oxblood",          false, "",             "raised", "fine"),
        "Crimson":          ("black",            false, "Chalk",    "raised", "classic"),
        "Brick":            ("Damson",          false, "",             "dome",   "roman"),
        "Burgundy":         ("black",            true,  "",             "step",   "fine"),
        "Oxblood":          ("black",            true,  "Amber", "raised", "minimal"),
    ]

    static func migrate(paletteCount: Int) {
        // Old "Coloured Markers" switch coloured markers, hands and centre together.
        if d.object(forKey: "part.markers") == nil, let old = d.string(forKey: "markers") {
            let v = old == "colour" ? "numbers" : "default"
            for k in ["markers", "hands", "seconds", "centre"] { d.set(v, forKey: "part." + k) }
        }
        // Old night background was -1 (black) or 0...7 = the last eight colours.
        if d.string(forKey: "nightGround") == nil, let old = d.object(forKey: "nightBackground") as? Int {
            d.set(old >= 0 ? "index:\(10 + old)" : "black", forKey: "nightGround")
        }
    }

    static var colour: Int {
        get { d.integer(forKey: "background") }
        set { d.set(newValue, forKey: "background") }
    }
    static var customBackground: String {
        get { let v = d.string(forKey: "customBackground") ?? ""; return isHex(v) ? v : "" }
        set { d.set(newValue, forKey: "customBackground") }
    }
    static var nightGround: String {   // "black" or RRGGBB (an "index:n" left by migration is resolved by the app)
        get { d.string(forKey: "nightGround") ?? "black" }
        set { d.set(newValue, forKey: "nightGround") }
    }
    static func part(_ key: String) -> String {
        let v = d.string(forKey: "part." + key) ?? "default"
        return v == "default" || v == "numbers" || isHex(v) ? v : "default"
    }
    static func setPart(_ key: String, _ value: String) { d.set(value, forKey: "part." + key) }

    static var movement: String {
        get { d.string(forKey: "movement") == "quartz" ? "quartz" : "mechanical" }
        set { d.set(newValue, forKey: "movement") }
    }
    /// "auto" follows the Mac's Dark Mode; "day" and "night" fix the look.
    static var appearance: String {
        get { let v = d.string(forKey: "appearance") ?? "auto"; return ["day", "night", "solar"].contains(v) ? v : "auto" }
        set { d.set(newValue, forKey: "appearance") }
    }
    static var strength: String {
        get { let v = d.string(forKey: "strength") ?? "full"; return strengths.contains { $0.1 == v } ? v : "full" }
        set { d.set(newValue, forKey: "strength") }
    }
    static func number(_ key: String, _ lo: Int, _ hi: Int, _ fallback: Int) -> Int {
        guard d.object(forKey: key) != nil else { return fallback }
        return max(lo, min(hi, d.integer(forKey: key)))
    }
    static var intensity: Int { get { number("intensity", -40, 40, 0) } set { d.set(newValue, forKey: "intensity") } }
    static var size: Int { get { number("size", 30, 130, 100) } set { d.set(newValue, forKey: "size") } }
    static var posX: Int { get { number("posX", -100, 100, 0) } set { d.set(newValue, forKey: "posX") } }
    static var posY: Int { get { number("posY", -100, 100, 0) } set { d.set(newValue, forKey: "posY") } }
    /// The clock on the wallpaper; off leaves only the colour.
    /// Marker styles: hour markers capsule (default) / bar / dot / none; minute ticks line (default) / dot / none.
    static var hourMarks: String {
        get { let v = d.string(forKey: "hourMarks") ?? "capsule"; return ["bar", "dot", "none"].contains(v) ? v : "capsule" }
        set { d.set(newValue, forKey: "hourMarks") }
    }
    static var minuteMarks: String {
        get { let v = d.string(forKey: "minuteMarks") ?? "line"; return ["dot", "none"].contains(v) ? v : "line" }
        set { d.set(newValue, forKey: "minuteMarks") }
    }
    /// Signature themes: named combinations of existing colours. Silver hands and markers.
    /// They set colours and dial style only, like every theme (not look or shape).
    static let signature: [(name: String, background: String, night: String, numbers: String, seconds: String, dial: String)] = [
        ("Porcelain", "Chalk", "Midnight", "Moss", "Terracotta", "fine"),
        ("Midnight Observatory", "Midnight", "black", "Chalk", "Amber", "astro"),
        ("Vintage Burgundy", "Damson", "black", "Chalk", "Amber", "roman"),
    ]
    /// Hand style (hour and minute hands): skeleton (default), baton, solid or needle.
    static var handStyle: String {
        get { let v = d.string(forKey: "handStyle") ?? "skeleton"; return ["baton", "solid", "needle"].contains(v) ? v : "skeleton" }
        set { d.set(newValue, forKey: "handStyle") }
    }
    /// Whether picking a theme also switches the dial style (default yes). Off: themes change colours only.
    static var themeDial: Bool {
        get { d.object(forKey: "themeDial") as? Bool ?? true }
        set { d.set(newValue, forKey: "themeDial") }
    }
    /// Finish of the whole surface: "matte" (default), "sunray" (brushed sunburst, soft light, raised numbers) or "weather" (follows live weather; uses internet).
    static var finish: String {
        get { let v = d.string(forKey: "finish") ?? "matte"; return ["sunray", "weather"].contains(v) ? v : "matte" }
        set { d.set(newValue, forKey: "finish") }
    }
    /// Place used for sunrise/sunset and for the weather lookups. With "Use Mac Location" on (default) and permission given in macOS,
    /// this is where the Mac is, rounded to two decimals (about 1 km) and kept only on this Mac. Otherwise the fallback place below (Zagreb).
    static let fallbackLatitude = 45.81
    static let fallbackLongitude = 15.98
    static var useLocation: Bool {
        get { d.object(forKey: "useLocation") as? Bool ?? true }
        set { d.set(newValue, forKey: "useLocation") }
    }
    static var hasPlace: Bool { d.object(forKey: "lat") != nil && d.object(forKey: "lon") != nil }
    static var latitude: Double { useLocation && hasPlace ? d.double(forKey: "lat") : fallbackLatitude }
    static var longitude: Double { useLocation && hasPlace ? d.double(forKey: "lon") : fallbackLongitude }
    /// Power saver (default on): on battery or in Low Power Mode the clock ticks once a second and the weather layer rests.
    static var savePower: Bool {
        get { d.object(forKey: "savePower") as? Bool ?? true }
        set { d.set(newValue, forKey: "savePower") }
    }
    /// Shape of the clock: "round" (default) or "square". Works with every dial style.
    static var shape: String {
        get { d.string(forKey: "shape") == "square" ? "square" : "round" }
        set { d.set(newValue, forKey: "shape") }
    }
    /// Live temperature for the Astro dial. Off by default: when on, the app asks open-meteo.com for Zagreb's temperature (the only network use).
    static var liveTemp: Bool {
        get { d.bool(forKey: "liveTemp") }
        set { d.set(newValue, forKey: "liveTemp") }
    }
    /// Look of the dial: "flat" (default), "raised", "step" (raised + inner ring) or "dome".
    static var look: String {
        get { let v = d.string(forKey: "look") ?? "flat"; return ["raised", "step", "dome", "sun"].contains(v) ? v : "flat" }
        set { d.set(newValue, forKey: "look") }
    }
    /// Dial style: "classic" (default), "fine", "minimal", "roman", "quarters" or "pilot".
    static var dial: String {
        get { let v = d.string(forKey: "dial") ?? "classic"; return ["fine", "minimal", "roman", "quarters", "pilot", "bighour", "highlight", "digital", "stack", "ring", "daydate", "sector", "california", "astro"].contains(v) ? v : "classic" }
        set { d.set(newValue, forKey: "dial") }
    }
    static var showDial: Bool {
        get { d.object(forKey: "showDial") as? Bool ?? true }
        set { d.set(newValue, forKey: "showDial") }
    }

    static var query: String {
        var q = "?desktop&color=\(colour)&custombg=\(customBackground)&movement=\(movement)&intensity=\(intensity)"
        q += "&appearance=\(appearance)&nightbg=\(nightGround)&strength=\(strength)&size=\(size)&x=\(posX)&y=\(posY)&look=\(look)&dial=\(dial)&shape=\(shape)&lat=\(latitude)&lon=\(longitude)&finish=\(finish)&weather=\(d.string(forKey: "lastWeather") ?? "")&handstyle=\(handStyle)&hmarks=\(hourMarks)&mmarks=\(minuteMarks)&temp=\(liveTemp ? (d.string(forKey: "lastTemp") ?? "") : "")"
        for p in parts { q += "&\(p.key)=\(part(p.key))" }
        return q
    }
}

// MARK: - App

final class Wallpaper: NSObject, NSApplicationDelegate, NSMenuDelegate, WKScriptMessageHandler, CLLocationManagerDelegate {
    private var panel: NSPanel?
    private var panelView: WKWebView?
    private var windows: [NSWindow] = []
    private var webViews: [WKWebView] = []
    private var statusItem: NSStatusItem?
    private var palette: [Swatch] = []
    /// Colours grouped by family for display (from `const colourGroups` in SageDial.html). Indices point into `palette`.
    private var groups: [(title: String, indices: [Int])] = []
    private var tempTimer: Timer?
    private let locator = CLLocationManager()
    private var placeTimer: Timer?
    /// Which setting the system colour picker is editing ("custombg", "nightbg" or a part key).
    private var pickerTarget = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let page = Bundle.main.url(forResource: "SageDial", withExtension: "html"),
           let html = try? String(contentsOf: page, encoding: .utf8) {
            palette = Palette.load(from: html)
            groups = Palette.groups(from: html, palette: palette)
        }
        Settings.migrate(paletteCount: palette.count)
        if Settings.nightGround.hasPrefix("index:"), let i = Int(Settings.nightGround.dropFirst(6)), palette.indices.contains(i) {
            Settings.nightGround = palette[i].hex
        }

        let centre = DistributedNotificationCenter.default()
        centre.addObserver(self, selector: #selector(deskColour(_:)), name: .init("com.sagedial.setColour"), object: nil, suspensionBehavior: .deliverImmediately)
        centre.addObserver(self, selector: #selector(deskDial(_:)), name: .init("com.sagedial.setDial"), object: nil, suspensionBehavior: .deliverImmediately)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "Sage Dial"
        let menu = NSMenu()
        menu.delegate = self          // rebuilt each time it opens, so dots and ticks are always current
        item.menu = menu
        statusItem = item
        startPowerWatch()   // before the pages load, so they start in the right power state
        refresh()
        startTemperature()
        startLocation()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { refresh() }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusItem?.menu else { return }
        menu.removeAllItems()

        let settings = NSMenuItem(title: "Open Settings Window…", action: #selector(openSettings(_:)), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        // Theme: one click recolours the whole clock (background + every part back to automatic).
        menu.addItem(header("Theme"))
        let signatureMenu = NSMenu()
        for (n, s) in Settings.signature.enumerated() {
            signatureMenu.addItem(swatchItem(s.name, key: "signature", value: "\(n)", image: dot(colour(hex: hexNamed(s.background))), current: ""))
        }
        menu.addItem(parent("Signature", image: nil, submenu: signatureMenu))
        for group in groups {
            let sub = NSMenu()
            for i in group.indices {
                let item = swatchItem(palette[i].name, key: "theme", value: "\(i)", image: dot(colour(hex: palette[i].hex)), current: "")
                item.state = Settings.customBackground.isEmpty && i == Settings.colour ? .on : .off
                sub.addItem(item)
            }
            let holder = parent(group.title, image: dot(colour(hex: palette[group.indices[0]].hex)), submenu: sub)
            if Settings.customBackground.isEmpty && group.indices.contains(Settings.colour) {
                holder.state = .on
                holder.image = dot(colour(hex: palette[Settings.colour].hex))
            }
            menu.addItem(holder)
        }
        let themeDial = NSMenuItem(title: "Themes Also Change Dial Style", action: #selector(toggleThemeDial(_:)), keyEquivalent: "")
        themeDial.target = self
        themeDial.state = Settings.themeDial ? .on : .off
        menu.addItem(themeDial)
        menu.addItem(.separator())
        menu.addItem(header("Customise"))
        let custom = NSMenu()
        let coloured = NSMenuItem(title: "Coloured Markers & Hands", action: #selector(toggleMetal(_:)), keyEquivalent: "")
        coloured.target = self
        coloured.state = metalColoured ? .on : .off
        custom.addItem(coloured)
        custom.addItem(.separator())
        custom.addItem(backgroundItem())
        custom.addItem(nightBackgroundItem())
        for p in Settings.parts { custom.addItem(partItem(p)) }
        custom.addItem(.separator())
        let reset = NSMenuItem(title: "Reset Clock Colours to Default", action: #selector(resetParts(_:)), keyEquivalent: "")
        reset.target = self
        custom.addItem(reset)
        menu.addItem(parent("Colours", image: nil, submenu: custom))
        menu.addItem(sizeItem())
        menu.addItem(choiceItem("Dial Style", key: "dial", current: Settings.dial,
                                options: [("Classic", "classic"), ("Fine", "fine"), ("Minimal", "minimal"),
                                          ("Roman", "roman"), ("Quarters", "quarters"), ("Pilot", "pilot"),
                                          ("Big Hour", "bighour"), ("Highlighted Hour", "highlight"),
                                          ("Digital", "digital"), ("Digital Stacked", "stack"), ("Digital Ring", "ring"),
                                          ("Day & Date", "daydate"), ("Sector", "sector"), ("California", "california"), ("Astro", "astro")]))
        menu.addItem(choiceItem("Hand Style", key: "handstyle", current: Settings.handStyle,
                                options: [("Skeleton", "skeleton"), ("Baton", "baton"), ("Solid", "solid"), ("Needle", "needle")]))
        menu.addItem(choiceItem("Hour Marker Style", key: "hmarks", current: Settings.hourMarks,
                                options: [("Capsules", "capsule"), ("Bars", "bar"), ("Dots", "dot"), ("None", "none")]))
        menu.addItem(choiceItem("Minute Tick Style", key: "mmarks", current: Settings.minuteMarks,
                                options: [("Lines", "line"), ("Dots", "dot"), ("None", "none")]))
        menu.addItem(choiceItem("Shape", key: "shape", current: Settings.shape, options: [("Round", "round"), ("Square", "square")]))
        menu.addItem(choiceItem("Finish", key: "finish", current: Settings.finish, options: [("Matte", "matte"), ("Sunray", "sunray"), ("Weather (uses internet)", "weather")]))
        menu.addItem(choiceItem("Look", key: "look", current: Settings.look,
                                options: [("Flat", "flat"), ("Raised", "raised"), ("Raised + Step", "step"), ("Raised, Soft Dome", "dome"), ("Raised, Sun-following", "sun")]))
        menu.addItem(choiceItem("Movement", key: "movement", current: Settings.movement,
                                options: [("Mechanical (smooth sweep)", "mechanical"), ("Quartz (ticks every second)", "quartz")]))
        menu.addItem(choiceItem("Day / Night", key: "appearance", current: Settings.appearance,
                                options: [("Follow Mac Dark Mode", "auto"), ("Always Day", "day"), ("Always Night", "night"), ("Sunrise to Sunset", "solar")]))
        let temp = NSMenuItem(title: "Live Temperature for Astro (uses internet)", action: #selector(toggleTemp(_:)), keyEquivalent: "")
        temp.target = self
        temp.state = Settings.liveTemp ? .on : .off
        menu.addItem(temp)
        let saver = NSMenuItem(title: "Save Power on Battery", action: #selector(toggleSavePower(_:)), keyEquivalent: "")
        saver.target = self
        saver.state = Settings.savePower ? .on : .off
        menu.addItem(saver)
        let place = NSMenuItem(title: "Use Mac Location (sun and weather)", action: #selector(toggleLocation(_:)), keyEquivalent: "")
        place.target = self
        place.state = Settings.useLocation ? .on : .off
        menu.addItem(place)
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        login.state = opensAtLogin ? .on : .off
        menu.addItem(login)
        let show = NSMenuItem(title: "Show Clock", action: #selector(toggleDial(_:)), keyEquivalent: "")
        show.target = self
        show.state = Settings.showDial ? .on : .off
        menu.addItem(show)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Sage Dial", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        // Small system icons beside the menu items (skipped quietly where a symbol is not available).
        let symbols: [String: String] = [
            "Open Settings Window…": "slider.horizontal.3", "Signature": "sparkles", "Themes Also Change Dial Style": "clock.badge.checkmark",
            "Colours": "paintpalette", "Size & Position": "arrow.up.left.and.arrow.down.right", "Dial Style": "clock",
            "Hand Style": "line.diagonal", "Hour Marker Style": "circle.grid.2x2", "Minute Tick Style": "ellipsis",
            "Shape": "square.on.circle", "Look": "cube", "Finish": "sun.max", "Movement": "metronome", "Day / Night": "circle.lefthalf.filled",
            "Live Temperature for Astro (uses internet)": "thermometer", "Show Clock": "eye", "Open at Login": "power.circle", "Use Mac Location (sun and weather)": "location", "Save Power on Battery": "battery.75", "Quit Sage Dial": "power",
        ]
        for item in menu.items where item.image == nil {
            if let name = symbols[item.title], let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
                item.image = image
            }
        }
    }

    private func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func parent(_ title: String, image: NSImage?, submenu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = image
        item.submenu = submenu
        return item
    }

    /// A colour choice inside a submenu. representedObject = [settingKey, value].
    private func swatchItem(_ title: String, key: String, value: String, image: NSImage?, current: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: "")
        item.target = self
        item.image = image
        item.representedObject = [key, value]
        item.state = value == current ? .on : .off
        return item
    }

    private func addPalette(to menu: NSMenu, key: String, current: String) {
        for group in groups {
            menu.addItem(header(group.title))
            for i in group.indices {
                menu.addItem(swatchItem(palette[i].name, key: key, value: palette[i].hex, image: dot(colour(hex: palette[i].hex)), current: current))
            }
        }
        let custom = NSMenuItem(title: "Custom Colour…", action: #selector(openPicker(_:)), keyEquivalent: "")
        custom.target = self
        custom.representedObject = key
        if isHex(current) && !palette.contains(where: { $0.hex == current }) {
            custom.state = .on
            custom.image = dot(colour(hex: current))
        }
        menu.addItem(custom)
    }

    private var currentBackgroundHex: String {
        if !Settings.customBackground.isEmpty { return Settings.customBackground }
        return palette.indices.contains(Settings.colour) ? palette[Settings.colour].hex : "F2F0E6"
    }

    private static let metalParts = ["markers", "hands", "seconds", "centre"]
    /// True when markers, hands, seconds hand and centre all follow the numbers (the old "Coloured Markers").
    private var metalColoured: Bool { Wallpaper.metalParts.allSatisfy { Settings.part($0) == "numbers" } }

    /// One click, as before: pick a colour and the whole clock follows it automatically.
    private func wholeClockItem() -> NSMenuItem {
        let sub = NSMenu()
        for (i, s) in palette.enumerated() {
            let item = swatchItem(s.name, key: "theme", value: "\(i)", image: dot(colour(hex: s.hex)), current: "")
            item.state = Settings.customBackground.isEmpty && i == Settings.colour ? .on : .off
            sub.addItem(item)
        }
        sub.addItem(.separator())
        let coloured = NSMenuItem(title: "Coloured Markers & Hands", action: #selector(toggleMetal(_:)), keyEquivalent: "")
        coloured.target = self
        coloured.state = metalColoured ? .on : .off
        sub.addItem(coloured)
        return parent("Whole Clock Colour", image: dot(colour(hex: currentBackgroundHex)), submenu: sub)
    }

    @objc private func toggleMetal(_ sender: Any?) {
        let v = metalColoured ? "default" : "numbers"
        for k in Wallpaper.metalParts { Settings.setPart(k, v); send(k, "'\(v)'") }
    }

    private func backgroundItem() -> NSMenuItem {
        let sub = NSMenu()
        let current = currentBackgroundHex
        for group in groups {
            sub.addItem(header(group.title))
            for i in group.indices {
                let item = swatchItem(palette[i].name, key: "colour", value: "\(i)", image: dot(colour(hex: palette[i].hex)), current: "")
                item.state = Settings.customBackground.isEmpty && i == Settings.colour ? .on : .off
                sub.addItem(item)
            }
        }
        let custom = NSMenuItem(title: "Custom Colour…", action: #selector(openPicker(_:)), keyEquivalent: "")
        custom.target = self
        custom.representedObject = "custombg"
        if !Settings.customBackground.isEmpty { custom.state = .on; custom.image = dot(colour(hex: current)) }
        sub.addItem(custom)

        sub.addItem(.separator())
        sub.addItem(header("Shade"))
        sub.addItem(slider(key: "intensity", left: "Darker", right: "Brighter", value: Settings.intensity, min: -40, max: 40))
        let strength = NSMenu()
        for (title, value) in Settings.strengths {
            strength.addItem(swatchItem(title, key: "strength", value: value, image: nil, current: Settings.strength))
        }
        sub.addItem(parent("Strength", image: nil, submenu: strength))
        let reset = NSMenuItem(title: "Reset Shade", action: #selector(resetShade(_:)), keyEquivalent: "")
        reset.target = self
        sub.addItem(reset)
        return parent("Background", image: dot(colour(hex: current)), submenu: sub)
    }

    private func nightBackgroundItem() -> NSMenuItem {
        let sub = NSMenu()
        let current = Settings.nightGround
        sub.addItem(swatchItem("Black (default)", key: "nightbg", value: "black", image: dot(NSColor.black), current: current))
        sub.addItem(.separator())
        addPalette(to: sub, key: "nightbg", current: current)
        return parent("Night Background", image: dot(current == "black" ? NSColor.black : colour(hex: current)), submenu: sub)
    }

    private func partItem(_ p: (key: String, title: String, defaultTitle: String, canMatchNumbers: Bool)) -> NSMenuItem {
        let sub = NSMenu()
        let current = Settings.part(p.key)
        sub.addItem(swatchItem(p.defaultTitle, key: p.key, value: "default", image: dot(nil), current: current))
        if p.canMatchNumbers {
            let numbers = Settings.part("numbers")
            sub.addItem(swatchItem("Same as Numbers", key: p.key, value: "numbers",
                                   image: isHex(numbers) ? dot(colour(hex: numbers)) : dot(nil), current: current))
        }
        sub.addItem(.separator())
        addPalette(to: sub, key: p.key, current: current)
        var image = dot(nil)
        if isHex(current) { image = dot(colour(hex: current)) }
        if current == "numbers", isHex(Settings.part("numbers")) { image = dot(colour(hex: Settings.part("numbers"))) }
        return parent(p.title, image: image, submenu: sub)
    }

    private func sizeItem() -> NSMenuItem {
        let sub = NSMenu()
        sub.addItem(header("Size"))
        sub.addItem(slider(key: "size", left: "Smaller", right: "Bigger", value: Settings.size, min: 30, max: 130))
        sub.addItem(header("Position"))
        sub.addItem(slider(key: "x", left: "Left", right: "Right", value: Settings.posX, min: -100, max: 100))
        sub.addItem(slider(key: "y", left: "Up", right: "Down", value: Settings.posY, min: -100, max: 100))
        sub.addItem(.separator())
        let centre = NSMenuItem(title: "Centre on Screen", action: #selector(centreDial(_:)), keyEquivalent: "")
        centre.target = self
        sub.addItem(centre)
        let normal = NSMenuItem(title: "Normal Size", action: #selector(normalSize(_:)), keyEquivalent: "")
        normal.target = self
        sub.addItem(normal)
        return parent("Size & Position", image: nil, submenu: sub)
    }

    private func choiceItem(_ title: String, key: String, current: String, options: [(String, String)]) -> NSMenuItem {
        let sub = NSMenu()
        for (t, v) in options { sub.addItem(swatchItem(t, key: key, value: v, image: nil, current: current)) }
        return parent(title, image: nil, submenu: sub)
    }

    /// A labelled slider inside a menu. Its identifier is the setting key.
    private func slider(key: String, left: String, right: String, value: Int, min: Int, max: Int) -> NSMenuItem {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 30))
        let l = NSTextField(labelWithString: left)
        l.font = .systemFont(ofSize: 11)
        l.alignment = .right
        l.frame = NSRect(x: 4, y: 8, width: 58, height: 14)
        let s = NSSlider(value: Double(value), minValue: Double(min), maxValue: Double(max),
                         target: self, action: #selector(sliderChanged(_:)))
        s.isContinuous = true
        s.identifier = NSUserInterfaceItemIdentifier(key)
        s.frame = NSRect(x: 66, y: 5, width: 128, height: 20)
        let r = NSTextField(labelWithString: right)
        r.font = .systemFont(ofSize: 11)
        r.frame = NSRect(x: 198, y: 8, width: 58, height: 14)
        container.addSubview(l)
        container.addSubview(s)
        container.addSubview(r)
        let item = NSMenuItem()
        item.view = container
        return item
    }

    // MARK: Actions

    @objc private func pick(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        apply(key: pair[0], value: pair[1])
        pushState()
    }

    // MARK: Settings window (stays open beside the clock; Settings.html talks to the app through the "sage" message handler)

    @objc private func openSettings(_ sender: Any?) {
        if panel == nil {
            guard let url = Bundle.main.url(forResource: "Settings", withExtension: "html"),
                  let html = try? String(contentsOf: url, encoding: .utf8) else { return }
            let config = WKWebViewConfiguration()
            config.userContentController.add(self, name: "sage")
            let size = NSSize(width: 600, height: 700)
            let view = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: config)
            let p = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
            p.title = "Sage Dial Settings"
            p.isFloatingPanel = true
            p.hidesOnDeactivate = false
            p.isReleasedWhenClosed = false
            p.contentView = view
            if let screen = NSScreen.main?.visibleFrame {
                p.setFrameOrigin(NSPoint(x: screen.maxX - size.width - 24, y: screen.maxY - size.height - 48))
            }
            view.loadHTMLString(html.replacingOccurrences(of: "/*STATE*/null", with: stateJSON()), baseURL: url.deletingLastPathComponent())
            panel = p
            panelView = view
        } else {
            pushState()
        }
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    private func hexNamed(_ name: String) -> String { name == "black" ? "0D0F0C" : (palette.first { $0.name == name }?.hex ?? "888888") }

    private func stateJSON() -> String {
        var state: [String: Any] = [
            "colour": palette.indices.contains(Settings.colour) ? Settings.colour : 0,
            "custombg": Settings.customBackground, "nightbg": isHex(Settings.nightGround) ? Settings.nightGround : "black",
            "intensity": Settings.intensity, "strength": Settings.strength, "size": Settings.size, "x": Settings.posX, "y": Settings.posY,
            "look": Settings.look, "dial": Settings.dial, "shape": Settings.shape, "hmarks": Settings.hourMarks, "handstyle": Settings.handStyle, "finish": Settings.finish, "mmarks": Settings.minuteMarks, "liveTemp": Settings.liveTemp, "movement": Settings.movement, "appearance": Settings.appearance,
            "showDial": Settings.showDial, "openAtLogin": opensAtLogin, "savePower": Settings.savePower, "themeDial": Settings.themeDial, "useLocation": Settings.useLocation,
        ]
        for p in Settings.parts { state[p.key] = Settings.part(p.key) }
        var themes: [String: Any] = [:]
        for (name, t) in Settings.themes {
            themes[name] = ["night": t.night, "coloured": t.coloured, "seconds": t.seconds, "look": t.look, "dial": t.dial] as [String: Any]
        }
        let all: [String: Any] = ["palette": palette.map { ["name": $0.name, "hex": $0.hex] }, "themes": themes, "state": state,
                                  "signature": Settings.signature.map { s in ["name": s.name, "bg": hexNamed(s.background), "night": hexNamed(s.night), "seconds": hexNamed(s.seconds), "dial": s.dial] },
                                  "groups": groups.map { ["title": $0.title, "indices": $0.indices] as [String: Any] }]
        guard let data = try? JSONSerialization.data(withJSONObject: all), let s = String(data: data, encoding: .utf8) else { return "null" }
        return s
    }

    /// Keep the settings window in step with the real settings.
    private func pushState() {
        guard let view = panelView, panel?.isVisible == true else { return }
        view.evaluateJavaScript("window.setState && setState(\(stateJSON()))")
    }

    private static let choices: [String: [String]] = [
        "strength": ["eighth", "quarter", "half", "full", "double", "triple"],
        "look": ["flat", "raised", "step", "dome", "sun"],
        "dial": ["classic", "fine", "minimal", "roman", "quarters", "pilot", "bighour", "highlight", "digital", "stack", "ring", "daydate", "sector", "california", "astro"],
        "shape": ["round", "square"], "hmarks": ["capsule", "bar", "dot", "none"], "handstyle": ["skeleton", "baton", "solid", "needle"], "finish": ["matte", "sunray", "weather"], "mmarks": ["line", "dot", "none"],
        "movement": ["mechanical", "quartz"], "appearance": ["auto", "day", "night", "solar"],
    ]

    /// A change made in the settings window. Every value is checked before it is used.
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "sage", let body = message.body as? [String: Any],
              let key = body["key"] as? String, let value = body["value"] as? String,
              value.count <= 16, value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return }
        switch key {
        case "intensity", "size", "x", "y":
            guard let v = Int(value) else { return }
            setNumber(key, v)
        case "showDial": setDial(value == "on")
        case "themeDial": Settings.themeDial = value == "on"
        case "savePower": Settings.savePower = value == "on"; updatePower()
        case "openAtLogin": if (value == "on") != opensAtLogin { toggleLogin(nil) }
        case "liveTemp": Settings.liveTemp = value == "on"; startTemperature()
        case "useLocation": if (value == "on") != Settings.useLocation { toggleLocation(nil) }
        case "resetParts": resetParts(nil)
        case "metal": toggleMetal(nil)
        case "recentre": centreDial(nil)
        case "normalSize": normalSize(nil)
        case "signature":
            guard let n = Int(value), Settings.signature.indices.contains(n) else { return }
            apply(key: key, value: value)
        case "theme", "colour":
            guard let i = Int(value), palette.indices.contains(i) else { return }
            apply(key: key, value: value)
        case "custombg":
            guard isHex(value) else { return }
            apply(key: key, value: value)
        case "nightbg":
            guard value == "black" || isHex(value) else { return }
            apply(key: key, value: value)
        default:
            if let allowed = Wallpaper.choices[key] {
                guard allowed.contains(value) else { return }
            } else if let part = Settings.parts.first(where: { $0.key == key }) {
                guard value == "default" || isHex(value) || (value == "numbers" && part.canMatchNumbers) else { return }
            } else { return }
            apply(key: key, value: value)
        }
        pushState()
    }

    // MARK: Live temperature (Astro dial). Only runs when the user turns it on.

    // MARK: Mac location, for sunrise, sunset and weather. macOS asks the user once. Only a position rounded to about 1 km is kept,
    // on this Mac. It leaves the Mac only inside the open-meteo.com weather lookup, and only while a weather feature is on.

    private func startLocation() {
        placeTimer?.invalidate()
        placeTimer = nil
        guard Settings.useLocation else { return }
        locator.delegate = self
        locator.desiredAccuracy = kCLLocationAccuracyKilometer
        locator.requestWhenInUseAuthorization()
        locator.requestLocation()
        placeTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            if Settings.useLocation { self?.locator.requestLocation() }
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if Settings.useLocation { manager.requestLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard Settings.useLocation, let c = locations.last?.coordinate else { return }
        let lat = (c.latitude * 100).rounded() / 100, lon = (c.longitude * 100).rounded() / 100
        if Settings.hasPlace && lat == Settings.latitude && lon == Settings.longitude { return }
        Settings.d.set(lat, forKey: "lat")
        Settings.d.set(lon, forKey: "lon")
        applyPlace()
    }

    /// No permission or no fix: the clock keeps the last known place, or the fallback place.
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func applyPlace() {
        send("lat", "\(Settings.latitude)")
        send("lon", "\(Settings.longitude)")
        startTemperature()
        pushState()
    }

    @objc private func toggleLocation(_ sender: Any?) {
        Settings.useLocation.toggle()
        startLocation()
        applyPlace()
        if Settings.useLocation, [.denied, .restricted].contains(locator.authorizationStatus) {
            let alert = NSAlert()
            alert.messageText = "Sage Dial is not allowed to use this Mac's location"
            alert.informativeText = "Open System Settings → Privacy & Security → Location Services and switch on Sage Dial. Until then the clock uses its fixed place."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    // MARK: Open at Login (macOS 13 or later). macOS keeps the setting; it also appears in System Settings → General → Login Items.

    private var opensAtLogin: Bool {
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }

    @objc private func toggleLogin(_ sender: Any?) {
        guard #available(macOS 13.0, *) else { loginHelp("Open at Login needs macOS 13 or later."); return }
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch {
            loginHelp("macOS did not accept the change (\(error.localizedDescription)).")
        }
        pushState()
    }

    private func loginHelp(_ reason: String) {
        let alert = NSAlert()
        alert.messageText = "Open at Login could not be changed"
        alert.informativeText = reason + "\n\nYou can add it by hand: System Settings → General → Login Items → + → choose Sage Dial.app."
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: Power. The clock rests while the screens sleep or the Mac is locked, and (optionally) runs calmer on battery.

    private var screensAsleep = false
    private var power = "full"          // "full", "save" or "sleep" — what the pages were last told
    private var powerTimer: Timer?

    private var onBattery: Bool {
        guard let type = IOPSGetProvidingPowerSourceType(nil)?.takeUnretainedValue() else { return false }
        return (type as String) == "Battery Power"
    }

    private func startPowerWatch() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(wentToSleep(_:)), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(wokeUp(_:)), name: NSWorkspace.screensDidWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(wentToSleep(_:)), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        ws.addObserver(self, selector: #selector(wokeUp(_:)), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        let dn = DistributedNotificationCenter.default()
        dn.addObserver(self, selector: #selector(wentToSleep(_:)), name: .init("com.apple.screenIsLocked"), object: nil)
        dn.addObserver(self, selector: #selector(wokeUp(_:)), name: .init("com.apple.screenIsUnlocked"), object: nil)
        powerTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.updatePower() }
        updatePower()
    }

    @objc private func wentToSleep(_ n: Notification) { screensAsleep = true; updatePower() }
    @objc private func wokeUp(_ n: Notification) { screensAsleep = false; updatePower() }

    private func updatePower() {
        let low = Settings.savePower && (onBattery || ProcessInfo.processInfo.isLowPowerModeEnabled)
        let now = screensAsleep ? "sleep" : (low ? "save" : "full")
        guard now != power else { return }
        power = now
        webViews.forEach { $0.evaluateJavaScript("window.sageSet && sageSet('power', '\(now)')") }
    }

    @objc private func toggleSavePower(_ sender: Any?) {
        Settings.savePower.toggle()
        updatePower()
        pushState()
    }

    @objc private func toggleThemeDial(_ sender: Any?) {
        Settings.themeDial.toggle()
        pushState()
    }

    @objc private func toggleTemp(_ sender: Any?) {
        Settings.liveTemp.toggle()
        startTemperature()
        pushState()
    }

    /// Starts or stops the weather lookups. They run only while Live Temperature is on or the Weather finish is chosen.
    private func startTemperature() {
        tempTimer?.invalidate()
        tempTimer = nil
        if !Settings.liveTemp {
            Settings.d.removeObject(forKey: "lastTemp")
            send("temp", "''")
        }
        guard Settings.liveTemp || Settings.finish == "weather" else { return }
        fetchTemperature()
        tempTimer = Timer.scheduledTimer(withTimeInterval: 1200, repeats: true) { [weak self] _ in self?.fetchTemperature() }
    }

    /// WMO weather code -> the page's six weather looks.
    private static func weatherName(_ code: Int) -> String {
        switch code {
        case 0, 1: return "clear"
        case 2, 3: return "cloud"
        case 45, 48: return "fog"
        case 71...77, 85, 86: return "snow"
        case 95...99: return "storm"
        case 51...67, 80...82: return "rain"
        default: return "cloud"
        }
    }

    /// For the current place (the Mac's location, or the fallback place): current air temperature in °C and weather code from open-meteo.com. Nothing else is sent.
    private func fetchTemperature() {
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(Settings.latitude)&longitude=\(Settings.longitude)&current=temperature_2m,weather_code") else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any] else { return }
            let temperature = (current["temperature_2m"] as? NSNumber)?.doubleValue
            let code = (current["weather_code"] as? NSNumber)?.intValue
            DispatchQueue.main.async {
                if Settings.liveTemp, let t = temperature {
                    let v = String(format: "%.1f", t)
                    Settings.d.set(v, forKey: "lastTemp")
                    self?.send("temp", v)
                }
                if let code = code {
                    let name = Wallpaper.weatherName(code)
                    Settings.d.set(name, forKey: "lastWeather")
                    self?.send("weather", "'\(name)'")
                }
            }
        }.resume()
    }

    private func setNumber(_ key: String, _ v: Int) {
        switch key {
        case "intensity": Settings.intensity = v; send("intensity", "\(Settings.intensity)")
        case "size": Settings.size = v; send("size", "\(Settings.size)")
        case "x": Settings.posX = v; send("x", "\(Settings.posX)")
        case "y": Settings.posY = v; send("y", "\(Settings.posY)")
        default: break
        }
    }

    /// Save one setting and update the running clock. Values are already validated by the menu.
    private func apply(key: String, value: String) {
        switch key {
        case "theme":
            // One click sets everything: background, shade, night background, part colours, look and dial style.
            guard let i = Int(value), palette.indices.contains(i) else { return }
            let preset = Settings.themes[palette[i].name]
            func named(_ n: String) -> String? { palette.first { $0.name == n }?.hex }
            // Every theme colours markers, hands and centre to match the numbers. The coloured flag in the table is no longer used.
            let metal = "numbers"
            Settings.colour = i
            Settings.customBackground = ""
            Settings.intensity = 0
            Settings.strength = "full"
            send("colour", "\(i)")
            send("intensity", "0")
            send("strength", "'full'")
            for k in ["numbers", "ticks"] { Settings.setPart(k, "default"); send(k, "'default'") }
            for k in Wallpaper.metalParts { Settings.setPart(k, metal); send(k, "'\(metal)'") }
            // Every theme colours the hour markers to match the numbers (minute ticks already follow the numbers).
            Settings.setPart("markers", "numbers")
            send("markers", "'numbers'")
            if let p = preset {
                let night = named(p.night) ?? "black"
                Settings.nightGround = night
                send("nightbg", "'\(night)'")
                if let s = named(p.seconds) { Settings.setPart("seconds", s); send("seconds", "'\(s)'") }
                if Settings.themeDial {
                    Settings.dial = p.dial
                    send("dial", "'\(p.dial)'")
                }
            }
            DistributedNotificationCenter.default().postNotificationName(.init("com.sagedial.colourChanged"), object: value, userInfo: nil, deliverImmediately: true)
        case "colour":
            guard let i = Int(value) else { return }
            Settings.colour = i
            Settings.customBackground = ""
            send("colour", "\(i)")
            // Tell any other local app that listens (a distributed notification, local to this Mac only).
            DistributedNotificationCenter.default().postNotificationName(.init("com.sagedial.colourChanged"), object: value, userInfo: nil, deliverImmediately: true)
        case "custombg":
            Settings.customBackground = value
            send("custombg", "'\(value)'")
        case "nightbg":
            Settings.nightGround = value
            send("nightbg", "'\(value)'")
        case "strength":
            Settings.strength = value
            send("strength", "'\(value)'")
        case "movement":
            Settings.movement = value
            send("movement", "'\(value)'")
        case "dial":
            Settings.dial = value
            send("dial", "'\(value)'")
        case "finish":
            Settings.finish = value
            send("finish", "'\(value)'")
            startTemperature()
        case "handstyle":
            Settings.handStyle = value
            send("handstyle", "'\(value)'")
        case "hmarks":
            Settings.hourMarks = value
            send("hmarks", "'\(value)'")
        case "mmarks":
            Settings.minuteMarks = value
            send("mmarks", "'\(value)'")
        case "signature":
            guard let n = Int(value), Settings.signature.indices.contains(n) else { return }
            let s = Settings.signature[n]
            func named(_ name: String) -> String? { palette.first { $0.name == name }?.hex }
            guard let i = palette.firstIndex(where: { $0.name == s.background }) else { return }
            Settings.colour = i
            Settings.customBackground = ""
            Settings.intensity = 0
            Settings.strength = "full"
            send("colour", "\(i)")
            send("intensity", "0")
            send("strength", "'full'")
            let night = named(s.night) ?? "black"
            Settings.nightGround = night
            send("nightbg", "'\(night)'")
            let parts: [(String, String)] = [("numbers", named(s.numbers) ?? "default"), ("ticks", "default"), ("markers", "default"),
                                             ("hands", "default"), ("centre", "default"), ("seconds", named(s.seconds) ?? "default")]
            for (k, v) in parts { Settings.setPart(k, v); send(k, "'\(v)'") }
            if Settings.themeDial {
                Settings.dial = s.dial
                send("dial", "'\(s.dial)'")
            }
            DistributedNotificationCenter.default().postNotificationName(.init("com.sagedial.colourChanged"), object: "\(i)", userInfo: nil, deliverImmediately: true)
        case "shape":
            Settings.shape = value
            send("shape", "'\(value)'")
        case "look":
            Settings.look = value
            send("look", "'\(value)'")
        case "appearance":
            Settings.appearance = value
            send("appearance", "'\(value)'")
        default:
            guard Settings.parts.contains(where: { $0.key == key }) else { return }
            Settings.setPart(key, value)
            send(key, "'\(value)'")
        }
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        let v = Int(sender.doubleValue.rounded())
        switch sender.identifier?.rawValue {
        case "intensity": Settings.intensity = v; send("intensity", "\(v)")
        case "size": Settings.size = v; send("size", "\(v)")
        case "x": Settings.posX = v; send("x", "\(v)")
        case "y": Settings.posY = v; send("y", "\(v)")
        default: break
        }
    }

    @objc private func resetShade(_ sender: Any?) {
        Settings.intensity = 0
        Settings.strength = "full"
        send("intensity", "0")
        send("strength", "'full'")
    }

    @objc private func resetParts(_ sender: Any?) {
        for p in Settings.parts { Settings.setPart(p.key, "default"); send(p.key, "'default'") }
    }

    @objc private func centreDial(_ sender: Any?) {
        Settings.posX = 0; Settings.posY = 0
        send("x", "0"); send("y", "0")
    }

    @objc private func normalSize(_ sender: Any?) {
        Settings.size = 100
        send("size", "100")
    }

    /// Opens the system colour picker for one setting; every change is applied live.
    @objc private func openPicker(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        pickerTarget = key
        let start: String
        switch key {
        case "custombg": start = currentBackgroundHex
        case "nightbg": start = isHex(Settings.nightGround) ? Settings.nightGround : "0D0F0C"
        default: start = isHex(Settings.part(key)) ? Settings.part(key) : "8D9789"
        }
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.color = colour(hex: start) ?? .gray
        panel.setTarget(self)
        panel.setAction(#selector(pickerChanged(_:)))
        panel.isContinuous = true
        panel.title = "Sage Dial – " + (Settings.parts.first { $0.key == key }?.title ?? (key == "nightbg" ? "Night Background" : "Background"))
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFront(nil)
    }

    @objc private func pickerChanged(_ sender: NSColorPanel) {
        guard !pickerTarget.isEmpty else { return }
        apply(key: pickerTarget, value: hex(of: sender.color))
    }

    /// Another local app can ask for a background colour by its number in the palette. Same as picking it, without echoing back.
    @objc private func deskColour(_ n: Notification) {
        guard let s = n.object as? String, let i = Int(s), palette.indices.contains(i),
              i != Settings.colour || !Settings.customBackground.isEmpty else { return }
        Settings.colour = i
        Settings.customBackground = ""
        send("colour", "\(i)")
    }

    @objc private func toggleDial(_ sender: NSMenuItem) { setDial(!Settings.showDial) }
    /// Another local app can ask for the wallpaper clock on ("on") or off ("off").
    @objc private func deskDial(_ n: Notification) {
        guard let s = n.object as? String, s == "on" || s == "off", (s == "on") != Settings.showDial else { return }
        setDial(s == "on")
    }
    private func setDial(_ on: Bool) {
        Settings.showDial = on
        webViews.forEach { $0.evaluateJavaScript("(d=>d&&(d.style.visibility='\(on ? "visible" : "hidden")'))(document.getElementById('dial'))") }
        DistributedNotificationCenter.default().postNotificationName(.init("com.sagedial.dialChanged"), object: on ? "on" : "off", userInfo: nil, deliverImmediately: true)
    }

    /// Change a setting in the running pages without reloading them.

    private func send(_ key: String, _ value: String) {
        webViews.forEach { $0.evaluateJavaScript("window.sageSet && sageSet('\(key)', \(value))") }
    }

    // MARK: Windows

    private func refresh() {
        guard let page = Bundle.main.url(forResource: "SageDial", withExtension: "html"),
              let html = try? String(contentsOf: page, encoding: .utf8) else {
            NSApp.terminate(nil)
            return
        }
        var configured = html.replacingOccurrences(of: "location.search", with: "\"\(Settings.query)&power=\(power)\"")
        // Hidden from the first frame: a rule at the top of the page's first stylesheet (nothing else sets its visibility).
        if !Settings.showDial, let r = configured.range(of: "<style>") { configured.replaceSubrange(r, with: "<style>#dial{visibility:hidden}") }
        windows.forEach { $0.close() }
        webViews = []
        windows = NSScreen.screens.map { screen in
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.setFrame(screen.frame, display: false)
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.ignoresMouseEvents = true
            window.hasShadow = false
            window.backgroundColor = NSColor(srgbRed: 0.757, green: 0.8, blue: 0.69, alpha: 1)
            let view = WKWebView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.autoresizingMask = [.width, .height]
            window.contentView = view
            view.loadHTMLString(configured, baseURL: page.deletingLastPathComponent())
            webViews.append(view)
            window.orderFrontRegardless()
            return window
        }
    }
}

let app = NSApplication.shared
let wallpaper = Wallpaper()
app.setActivationPolicy(.accessory)
app.delegate = wallpaper
app.run()
