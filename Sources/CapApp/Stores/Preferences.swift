import CapCore
import Foundation
import Observation

enum ScreenshotQuality: String, CaseIterable {
    case smaller = "Smaller"
    case standard = "Standard"
    case high = "High"

    var jpeg: Double {
        switch self {
        case .smaller: 0.55
        case .standard: 0.70
        case .high: 0.85
        }
    }
}

@MainActor
@Observable
final class Preferences {
    private let defaults: UserDefaults
    var shortcuts: [CaptureMode: CaptureShortcut] {
        didSet { defaults.set(try? JSONEncoder().encode(shortcuts), forKey: "captureShortcuts") }
    }

    var completedSetup: Bool { didSet { defaults.set(completedSetup, forKey: "completedSetup") } }
    var model: String { didSet { defaults.set(model, forKey: "model") } }
    var endpointID: String { didSet { defaults.set(endpointID, forKey: "endpointID") } }
    var endpoints: [EndpointProfile] {
        didSet { defaults.set(try? JSONEncoder().encode(endpoints), forKey: "endpoints") }
    }

    var deep: Bool { didSet { defaults.set(deep, forKey: "deep") } }
    var ocr: Bool { didSet { defaults.set(ocr, forKey: "ocr") } }
    var imageContext: Bool { didSet { defaults.set(imageContext, forKey: "imageContext") } }
    var imageQuality: ScreenshotQuality { didSet { defaults.set(imageQuality.rawValue, forKey: "imageQuality") } }
    var pulseOn: Double { didSet { defaults.set(pulseOn, forKey: "pulseOn") } }
    var pulseOff: Double { didSet { defaults.set(pulseOff, forKey: "pulseOff") } }
    var imageSize: Int { didSet { defaults.set(imageSize, forKey: "imageSize") } }
    var screenContext: Bool { didSet { defaults.set(screenContext, forKey: "screenContext") } }
    var dropdowns: Bool { didSet { defaults.set(dropdowns, forKey: "dropdowns") } }
    var reviewCaptures: Bool { didSet { defaults.set(reviewCaptures, forKey: "reviewCaptures") } }
    var history: Bool { didSet { defaults.set(history, forKey: "history") } }
    var menuBarAnswer: Bool { didSet { defaults.set(menuBarAnswer, forKey: "menuBarAnswer") } }
    var autoCopy: Bool { didSet { defaults.set(autoCopy, forKey: "autoCopy") } }
    var pulses: Bool { didSet { defaults.set(pulses, forKey: "pulses") } }
    var sound: Bool { didSet { defaults.set(sound, forKey: "sound") } }
    var notifications: Bool { didSet { defaults.set(notifications, forKey: "notifications") } }
    var resultWindow: Bool { didSet { defaults.set(resultWindow, forKey: "resultWindow") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "deep": true, "ocr": true, "imageContext": true,
            "screenContext": true, "dropdowns": true,
            "imageSize": 2400, "imageQuality": ScreenshotQuality.high.rawValue,
            "pulseOn": 300.0, "pulseOff": 350.0,
            "resultWindow": false, "menuBarAnswer": true, "autoCopy": true, "pulses": true
        ])
        shortcuts = defaults.data(forKey: "captureShortcuts").flatMap {
            try? JSONDecoder().decode([CaptureMode: CaptureShortcut].self, from: $0)
        } ?? [:]
        completedSetup = defaults.bool(forKey: "completedSetup")
        model = defaults.string(forKey: "model") ?? ""
        endpointID = defaults.string(forKey: "endpointID") ?? ""
        endpoints = defaults.data(forKey: "endpoints").flatMap {
            try? JSONDecoder().decode([EndpointProfile].self, from: $0)
        } ?? []
        deep = defaults.bool(forKey: "deep")
        ocr = defaults.bool(forKey: "ocr")
        imageContext = defaults.bool(forKey: "imageContext")
        imageQuality = ScreenshotQuality(rawValue: defaults.string(forKey: "imageQuality") ?? "") ?? .high
        let on = defaults.double(forKey: "pulseOn")
        let off = defaults.double(forKey: "pulseOff")
        pulseOn = (100...900).contains(on) ? on : 300
        pulseOff = (100...1000).contains(off) ? off : 350
        let requestedSize = defaults.integer(forKey: "imageSize")
        imageSize = [1200, 1600, 2400].contains(requestedSize) ? requestedSize : 2400
        screenContext = defaults.bool(forKey: "screenContext")
        dropdowns = defaults.bool(forKey: "dropdowns")
        reviewCaptures = defaults.bool(forKey: "reviewCaptures")
        history = defaults.bool(forKey: "history")
        menuBarAnswer = defaults.bool(forKey: "menuBarAnswer")
        autoCopy = defaults.bool(forKey: "autoCopy")
        pulses = defaults.bool(forKey: "pulses")
        sound = defaults.bool(forKey: "sound")
        notifications = defaults.bool(forKey: "notifications")
        resultWindow = defaults.bool(forKey: "resultWindow")
    }
}
