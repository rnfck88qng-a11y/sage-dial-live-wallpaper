import AppKit
import ScreenSaver
import WebKit

// Sage Dial screensaver. Shows the same SageDial.html page as the desktop app.
// Settings are set in System Settings → Screen Saver → Options. Per-part colours, size and position are app-only for now.
@objc(SageDialView)
final class SageDialView: ScreenSaverView {
    private var webView: WKWebView?
    private var sheet: NSWindow?
    private var colourPopup: NSPopUpButton?
    private var movementPopup: NSPopUpButton?
    private var intensitySlider: NSSlider?
    private var appearancePopup: NSPopUpButton?
    private var markersBox: NSButton?
    private var nightPopup: NSPopUpButton?
    private var strengthPopup: NSPopUpButton?
    private static let strengths = ["eighth", "quarter", "half", "full", "double", "triple"]

    /// The colour list comes from SageDial.html (`const palette=[...]`), the one place it is kept.
    private static let palette: [(name: String, hex: String)] = {
        guard let page = Bundle(for: SageDialView.self).url(forResource: "SageDial", withExtension: "html"),
              let html = try? String(contentsOf: page, encoding: .utf8),
              let start = html.range(of: "const palette="),
              let end = html.range(of: "]];", range: start.upperBound..<html.endIndex),
              let data = String(html[start.upperBound..<end.upperBound].dropLast()).data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String]] else { return [] }
        return rows.compactMap { r -> (name: String, hex: String)? in r.count == 2 ? (name: r[0], hex: r[1].uppercased()) : nil }
    }()
    private static var colours: [String] { palette.map { $0.name } }

    /// Night background: "black" or a colour RRGGBB. Older settings stored -1...7 (black or one of the last eight colours).
    private func nightGround(_ d: UserDefaults) -> String {
        if let v = d.string(forKey: "nightGround"), v == "black" || (v.count == 6 && Int(v, radix: 16) != nil) { return v }
        let old = d.integer(forKey: "nightBackground"), i = 10 + old
        return old >= 0 && SageDialView.palette.indices.contains(i) ? SageDialView.palette[i].hex : "black"
    }

    private var defaults: UserDefaults {
        let d: UserDefaults = ScreenSaverDefaults(forModuleWithName: "com.sagedial.saver") ?? UserDefaults.standard
        d.register(defaults: ["background": 0, "movement": "mechanical", "intensity": 0, "appearance": "auto", "markers": "silver", "nightBackground": -1, "strength": "full"])
        return d
    }

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        animationTimeInterval = 1
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.757, green: 0.8, blue: 0.69, alpha: 1).cgColor
        let view = WKWebView(frame: bounds)
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        webView = view
        load()
    }

    private func load() {
        guard let page = Bundle(for: SageDialView.self).url(forResource: "SageDial", withExtension: "html"),
              let html = try? String(contentsOf: page, encoding: .utf8) else { return }
        let d = defaults
        let colour = d.integer(forKey: "background")
        let movement = d.string(forKey: "movement") == "quartz" ? "quartz" : "mechanical"
        let intensity = max(-40, min(40, d.integer(forKey: "intensity")))
        let appearance = ["day", "night"].contains(d.string(forKey: "appearance") ?? "") ? d.string(forKey: "appearance")! : "auto"
        var query = "?desktop&color=\(colour)&movement=\(movement)&intensity=\(intensity)&appearance=\(appearance)&markers=\(d.string(forKey: "markers") == "colour" ? "colour" : "silver")&nightbg=\(nightGround(d))&strength=\(SageDialView.strengths.contains(d.string(forKey: "strength") ?? "") ? d.string(forKey: "strength")! : "full")"
        let configured = html.replacingOccurrences(of: "location.search", with: "\"\(query)\"")
        webView?.loadHTMLString(configured, baseURL: page.deletingLastPathComponent())
    }

    override func animateOneFrame() {
        // The page animates itself.
    }

    // MARK: Options sheet

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        if let sheet = sheet { syncControls(); return sheet }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 340, height: 330),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let content = NSView(frame: window.contentRect(forFrameRect: window.frame))

        func label(_ text: String, y: CGFloat) {
            let field = NSTextField(labelWithString: text)
            field.frame = NSRect(x: 20, y: y, width: 90, height: 20)
            content.addSubview(field)
        }

        label("Colour", y: 280)
        let colour = NSPopUpButton(frame: NSRect(x: 110, y: 275, width: 210, height: 28))
        colour.addItems(withTitles: SageDialView.colours)
        content.addSubview(colour)

        label("Strength", y: 246)
        let strength = NSPopUpButton(frame: NSRect(x: 110, y: 241, width: 210, height: 28))
        strength.addItems(withTitles: ["Eighth", "Quarter", "Half", "Full", "Double", "Triple"])
        content.addSubview(strength)

        label("Intensity", y: 206)
        let slider = NSSlider(value: 0, minValue: -40, maxValue: 40, target: nil, action: nil)
        slider.frame = NSRect(x: 110, y: 204, width: 210, height: 24)
        content.addSubview(slider)

        label("Movement", y: 166)
        let movement = NSPopUpButton(frame: NSRect(x: 110, y: 161, width: 210, height: 28))
        movement.addItems(withTitles: ["Mechanical (smooth sweep)", "Quartz (ticks every second)"])
        content.addSubview(movement)

        label("Night", y: 126)
        let appearance = NSPopUpButton(frame: NSRect(x: 110, y: 121, width: 210, height: 28))
        appearance.addItems(withTitles: ["Follow Mac Dark Mode", "Always Day", "Always Night"])
        content.addSubview(appearance)

        label("Night bg", y: 90)
        let nightBg = NSPopUpButton(frame: NSRect(x: 110, y: 85, width: 210, height: 28))
        nightBg.addItems(withTitles: ["Black"] + SageDialView.colours)
        content.addSubview(nightBg)

        let markers = NSButton(checkboxWithTitle: "Coloured markers", target: nil, action: nil)
        markers.frame = NSRect(x: 108, y: 55, width: 210, height: 22)
        content.addSubview(markers)

        let ok = NSButton(title: "OK", target: self, action: #selector(closeSheet(_:)))
        ok.frame = NSRect(x: 240, y: 12, width: 80, height: 30)
        ok.keyEquivalent = "\r"
        content.addSubview(ok)

        window.contentView = content
        colourPopup = colour
        movementPopup = movement
        intensitySlider = slider
        appearancePopup = appearance
        markersBox = markers
        nightPopup = nightBg
        strengthPopup = strength
        sheet = window
        syncControls()
        return window
    }

    private func syncControls() {
        let d = defaults
        colourPopup?.selectItem(at: d.integer(forKey: "background"))
        intensitySlider?.doubleValue = Double(d.integer(forKey: "intensity"))
        movementPopup?.selectItem(at: d.string(forKey: "movement") == "quartz" ? 1 : 0)
        strengthPopup?.selectItem(at: SageDialView.strengths.firstIndex(of: d.string(forKey: "strength") ?? "full") ?? 3)
        let ng = nightGround(d)
        nightPopup?.selectItem(at: ng == "black" ? 0 : (SageDialView.palette.firstIndex { $0.hex == ng } ?? -1) + 1)
        markersBox?.state = d.string(forKey: "markers") == "colour" ? .on : .off
        appearancePopup?.selectItem(at: ["auto", "day", "night"].firstIndex(of: d.string(forKey: "appearance") ?? "auto") ?? 0)
    }

    @objc private func closeSheet(_ sender: Any?) {
        let d = defaults
        d.set(colourPopup?.indexOfSelectedItem ?? 0, forKey: "background")
        d.set(Int((intensitySlider?.doubleValue ?? 0).rounded()), forKey: "intensity")
        d.set(movementPopup?.indexOfSelectedItem == 1 ? "quartz" : "mechanical", forKey: "movement")
        d.set(["auto", "day", "night"][max(0, min(2, appearancePopup?.indexOfSelectedItem ?? 0))], forKey: "appearance")
        d.set(markersBox?.state == .on ? "colour" : "silver", forKey: "markers")
        let n = (nightPopup?.indexOfSelectedItem ?? 0) - 1
        d.set(SageDialView.palette.indices.contains(n) ? SageDialView.palette[n].hex : "black", forKey: "nightGround")
        d.set(SageDialView.strengths[max(0, min(5, strengthPopup?.indexOfSelectedItem ?? 3))], forKey: "strength")
        d.synchronize()
        load()
        if let sheet = sheet {
            if let parent = sheet.sheetParent { parent.endSheet(sheet) } else { sheet.close() }
        }
    }
}
