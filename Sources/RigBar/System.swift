import Foundation
import AppKit
import IOKit.hid
import ApplicationServices

// MARK: - Permissions

enum Permissions {
    /// Input Monitoring: needed to open the Model O's settings interface (macOS
    /// files it under "keyboard") and to see key presses for reactive effects.
    static var inputMonitoringGranted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    /// Shows the system prompt the first time; afterwards macOS only lists the app in Settings.
    @discardableResult
    static func requestInputMonitoring() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    /// Accessibility: needed to change scroll events (scroll direction for the mouse).
    static var accessibilityGranted: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openInputMonitoringSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    static func openAccessibilitySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

// MARK: - Device presence

/// Tells whether the Model O is plugged in, without opening it.
@MainActor
final class DevicePresence: ObservableObject {
    static let shared = DevicePresence()
    @Published private(set) var mouseConnected = false
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

    private init() {
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: GloriousModelO.vendor,
                                                kIOHIDProductIDKey: GloriousModelO.product] as CFDictionary)
        // Polling avoids opening the device (which would need permissions).
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        // Deferred: refresh() reaches back into DevicePresence.shared via the
        // scroll reverser, which would re-enter this initializer.
        DispatchQueue.main.async { self.refresh() }
    }

    func refresh() {
        let n = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>)?.count ?? 0
        if mouseConnected != (n > 0) {
            mouseConnected = n > 0
            ScrollReverser.shared.update()
        }
    }
}

// MARK: - Scroll direction for the mouse

/// Flips scroll-wheel direction while the Model O is plugged in, leaving
/// trackpad and Magic Mouse scrolling (continuous scrolling) untouched.
/// macOS has one "natural scrolling" switch for everything; this gives the
/// wheel its own direction.
@MainActor
final class ScrollReverser: ObservableObject {
    static let shared = ScrollReverser()
    static let enabledKey = "reverseMouseScroll"

    @Published var enabled: Bool = UserDefaults.standard.bool(forKey: ScrollReverser.enabledKey) {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.enabledKey); update() }
    }
    @Published private(set) var active = false
    @Published private(set) var needsPermission = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var permissionTimer: Timer?

    func update() {
        let want = enabled && DevicePresence.shared.mouseConnected
        if want {
            guard Permissions.accessibilityGranted else {
                needsPermission = true
                removeTap()
                waitForPermission()
                return
            }
            needsPermission = false
            installTap()
        } else {
            needsPermission = enabled && !Permissions.accessibilityGranted
            removeTap()
        }
        active = tap != nil
    }

    func requestPermission() {
        Permissions.requestAccessibility()
        waitForPermission()
    }

    private func waitForPermission() {
        guard permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if Permissions.accessibilityGranted {
                    self.permissionTimer?.invalidate()
                    self.permissionTimer = nil
                    self.update()
                }
            }
        }
    }

    private func installTap() {
        guard tap == nil else { return }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: scrollTapCallback, userInfo: nil) else {
            needsPermission = true
            return
        }
        tapPort = t
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        tap = t
        source = src
    }

    private func removeTap() {
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false) }
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        tap = nil
        source = nil
        tapPort = nil
    }
}

nonisolated(unsafe) private var tapPort: CFMachPort?

private func scrollTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                               userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let t = tapPort { CGEvent.tapEnable(tap: t, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    // Only wheel clicks; trackpads and Magic Mouse send continuous events.
    guard type == .scrollWheel, event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else {
        return Unmanaged.passUnretained(event)
    }
    // Read every value first: writing the line delta makes macOS recompute the
    // point and fixed-point deltas, so negating them one by one undoes the flip.
    let axes: [(CGEventField, CGEventField, CGEventField)] = [
        (.scrollWheelEventDeltaAxis1, .scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1),
        (.scrollWheelEventDeltaAxis2, .scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2),
    ]
    let values = axes.map { (event.getIntegerValueField($0.0), event.getIntegerValueField($0.1), event.getDoubleValueField($0.2)) }
    for (axis, v) in zip(axes, values) {
        event.setIntegerValueField(axis.0, value: -v.0)
        event.setDoubleValueField(axis.2, value: -v.2)
        event.setIntegerValueField(axis.1, value: -v.1)
    }
    return Unmanaged.passUnretained(event)
}

/// Turns the keyboard and mouse lights off while the Mac is locked, asleep or
/// has its displays off, and back on when you return.
@MainActor
final class LightsOffWatcher: ObservableObject {
    static let shared = LightsOffWatcher()
    static let key = "lightsOffWhenAway"

    @Published var enabled = UserDefaults.standard.object(forKey: LightsOffWatcher.key) as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: Self.key); update() }
    }
    private var locked = false, screensOff = false, asleep = false
    private var isAway = false
    private weak var keyboard: KeyboardModel?
    private weak var mouse: MouseModel?

    func start(keyboard: KeyboardModel, mouse: MouseModel) {
        self.keyboard = keyboard; self.mouse = mouse
        let ws = NSWorkspace.shared.notificationCenter
        func on(_ c: NotificationCenter, _ name: Notification.Name, _ f: @escaping @MainActor (LightsOffWatcher) -> Void) {
            c.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { f(LightsOffWatcher.shared) } }
        }
        on(ws, NSWorkspace.willSleepNotification) { w in
            w.asleep = true
            w.update()
            // Give the keyboard thread a moment to send black and dim before the Mac stops.
            Thread.sleep(forTimeInterval: 0.3)
        }
        on(ws, NSWorkspace.didWakeNotification) { w in w.asleep = false; w.update() }
        on(ws, NSWorkspace.screensDidSleepNotification) { w in w.screensOff = true; w.update() }
        on(ws, NSWorkspace.screensDidWakeNotification) { w in w.screensOff = false; w.update() }
        let dn = DistributedNotificationCenter.default()
        on(dn, Notification.Name("com.apple.screenIsLocked")) { w in w.locked = true; w.update() }
        on(dn, Notification.Name("com.apple.screenIsUnlocked")) { w in w.locked = false; w.update() }
    }

    func update() {
        let away = enabled && (locked || screensOff || asleep)
        keyboard?.setAway(away, sleeping: enabled && asleep)
        if away != isAway {
            isAway = away
            mouse?.setLightsSuspended(away, wait: asleep)
        }
    }
}
