import Foundation
import Observation

@Observable
@MainActor
public final class SettingsStore {
    private let defaults: UserDefaults
    private let key = "com.zerwn.desktoppet.settings.v1"

    public var settings: AppSettings {
        didSet {
            save()
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            self.settings = decoded
        } else {
            self.settings = AppSettings()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }

    public func savePetOrigin(_ origin: CGPoint, forDisplayID displayID: String) {
        settings.savedPetOrigins[displayID] = [Double(origin.x), Double(origin.y)]
    }

    public func savedPetOrigin(forDisplayID displayID: String) -> CGPoint? {
        guard let pair = settings.savedPetOrigins[displayID], pair.count == 2 else {
            return nil
        }
        return CGPoint(x: pair[0], y: pair[1])
    }

    public func isQuietHours(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard settings.quietHoursEnabled else { return false }
        let hour = calendar.component(.hour, from: date)
        let start = settings.quietStartHour
        let end = settings.quietEndHour
        if start == end { return false }
        if start < end {
            return hour >= start && hour < end
        } else {
            return hour >= start || hour < end
        }
    }

    public func isWorkHours(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        let start = settings.workStartHour
        let end = settings.workEndHour
        if start < end {
            return hour >= start && hour < end
        } else {
            return hour >= start || hour < end
        }
    }

    public func resetDefaults() {
        settings = AppSettings()
    }
}
