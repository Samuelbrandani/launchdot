import Foundation
@testable import LaunchdotCore

enum TestDevices {
    static let simulator = Device(id: "A1B2C3D4-0000-4000-8000-000000000016", name: "iPhone 16", platform: .ios, kind: .simulator, state: .booted)
    static let shutdownSimulator = Device(id: "A1B2C3D4-0000-4000-8000-000000000017", name: "iPhone 16 Pro Max", platform: .ios, kind: .simulator, state: .available)
    static let runningEmulator = Device(id: "emulator-5554", name: "Pixel 8", platform: .android, kind: .emulator, state: .booted)
    static let stoppedEmulator = Device(id: "Pixel_8_API_34", name: "Pixel 8 API 34", platform: .android, kind: .emulator, state: .available)
    static let androidPhone = Device(id: "R5CT20ABCDE", name: "Galaxy A54", platform: .android, kind: .physical, state: .booted)
    static let iPhone = Device(id: "00008110-001A2B3C4D5E6F01", name: "Samuel iPhone", platform: .ios, kind: .physical, state: .booted)
    static let chrome = Device(id: "chrome", name: "Chrome", platform: .web, kind: .browser, state: .booted)
}
