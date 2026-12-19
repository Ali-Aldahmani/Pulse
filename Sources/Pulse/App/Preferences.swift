import Foundation
import Observation
import PulseCore

/// User choices, saved in UserDefaults. Nothing else is written to disk.
@MainActor @Observable
final class Preferences {
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Called after any change, so the menu bar and sampling can follow.
    @ObservationIgnored var onChange: (() -> Void)?

    var refreshInterval: Double {
        didSet { defaults.set(refreshInterval, forKey: Keys.refresh); onChange?() }
    }

    var fahrenheit: Bool {
        didSet { defaults.set(fahrenheit, forKey: Keys.fahrenheit); onChange?() }
    }

    var memoryAsPercent: Bool {
        didSet { defaults.set(memoryAsPercent, forKey: Keys.memoryPercent); onChange?() }
    }

    /// Order here is the display order in the menu bar, dropdown and dashboard.
    var readings: [ReadingSetting] {
        didSet {
            if let data = try? JSONEncoder().encode(readings) { defaults.set(data, forKey: Keys.readings) }
            onChange?()
        }
    }

    init() {
        let r = defaults.double(forKey: Keys.refresh)
        refreshInterval = r > 0 ? r : 1
        fahrenheit = defaults.bool(forKey: Keys.fahrenheit)
        memoryAsPercent = defaults.object(forKey: Keys.memoryPercent) as? Bool ?? true
        if let data = defaults.data(forKey: Keys.readings),
           let saved = try? JSONDecoder().decode([ReadingSetting].self, from: data) {
            readings = ReadingSetting.merged(saved: saved)
        } else {
            readings = ReadingSetting.defaults
        }
    }

    func setting(_ r: Reading) -> ReadingSetting? {
        readings.first { $0.reading == r }
    }

    private enum Keys {
        static let refresh = "refreshInterval"
        static let fahrenheit = "fahrenheit"
        static let memoryPercent = "memoryAsPercent"
        static let readings = "readings"
    }
}
