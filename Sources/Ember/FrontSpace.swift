import AppKit

/// A private space that stays in front of every desktop. While macOS slides between desktops it
/// draws them on top of ordinary windows, even ones that join all spaces, so the filter would
/// drop out for the length of the slide. Windows in here stay above it.
@MainActor
enum FrontSpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let skyLight, let symbol = dlsym(skyLight, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    /// nil if a macOS update removed the functions. The filter then still works, except
    /// during slides.
    private static let addToSpace: ((Int) -> Void)? = {
        guard let connection = function("SLSMainConnectionID", as: Connection.self)?(),
              let create = function("SLSSpaceCreate", as: Create.self),
              let setLevel = function("SLSSpaceSetAbsoluteLevel", as: SetLevel.self),
              let show = function("SLSShowSpaces", as: Show.self),
              let addWindows = function("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindows.self) else { return nil }
        let id = create(connection, 1, nil)
        guard id != 0 else { return nil }
        // Desktops are at 0 and the lock screen at 300.
        _ = setLevel(connection, id, 100)
        _ = show(connection, [id] as CFArray)
        return { window in _ = addWindows(connection, id, [window] as CFArray, 7) }
    }()

    /// Call after ordering the window in.
    static func add(_ window: NSWindow) {
        guard window.windowNumber > 0 else { return }
        addToSpace?(window.windowNumber)
    }
}
