import Foundation
import SwiftSignalKit

private let holyGhostChanges = ValuePromise<Int64>(0, ignoreRepeated: false)

public extension HolyGhostSettings {
    /// Writes are serialized on the settings screen. Observers always sample their own account.
    func save(_ account: Int64) {
        UserDefaults.standard.set(self.rawValue, forKey: Self.key(account))
        holyGhostChanges.set(account)
    }

    static func updates(_ account: Int64) -> Signal<HolyGhostSettings, NoError> {
        return holyGhostChanges.get()
        |> map { _ in HolyGhostSettings.load(account) }
        |> distinctUntilChanged
    }
}
