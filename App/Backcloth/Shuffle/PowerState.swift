import Foundation
import IOKit.ps

/// Reads the power source of the Mac.
enum PowerState {
    /// `true` if the Mac runs on its battery, or if Low Power Mode is on.
    static var savesPower: Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled || isOnBattery
    }

    /// `true` if the battery supplies the power. A Mac without a battery returns `false`.
    static var isOnBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return (type as String) == kIOPSBatteryPowerValue
    }
}
