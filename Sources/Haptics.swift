import AppKit

/// Löst ein Tippen der Taptic Engine im Trackpad aus.
/// NSHapticFeedbackManager wirkt nur für die aktive App – Notch läuft aber im Hintergrund.
/// Deshalb wird der Trackpad-Aktuator direkt über MultitouchSupport angesprochen.
enum Haptics {
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias GetDeviceID = @convention(c) (UnsafeRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias CreateActuator = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias OpenActuator = @convention(c) (CFTypeRef) -> Int32
    private typealias Actuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private static var actuators: [CFTypeRef] = []
    private static var actuate: Actuate?
    private static var prepared = false

    private static func prepare() {
        prepared = true
        guard let h = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW),
              let a = dlsym(h, "MTDeviceCreateList"),
              let b = dlsym(h, "MTDeviceGetDeviceID"),
              let c = dlsym(h, "MTActuatorCreateFromDeviceID"),
              let d = dlsym(h, "MTActuatorOpen"),
              let e = dlsym(h, "MTActuatorActuate") else { return }
        let createList = unsafeBitCast(a, to: CreateList.self)
        let getID = unsafeBitCast(b, to: GetDeviceID.self)
        let create = unsafeBitCast(c, to: CreateActuator.self)
        let open = unsafeBitCast(d, to: OpenActuator.self)
        actuate = unsafeBitCast(e, to: Actuate.self)

        guard let list = createList()?.takeRetainedValue() as? [AnyObject] else { return }
        for device in list {
            var id: UInt64 = 0
            let ptr = UnsafeRawPointer(Unmanaged.passUnretained(device).toOpaque())
            guard getID(ptr, &id) == 0, id != 0,
                  let act = create(id)?.takeRetainedValue(),
                  open(act) == 0 else { continue }
            actuators.append(act)
        }
    }

    static func tap() {
        if !prepared { prepare() }
        guard let actuate, !actuators.isEmpty else {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            return
        }
        // 3 = schwach, 4 = mittel, 6 = kräftig
        for act in actuators { _ = actuate(act, 4, 0, 0, 0) }
    }
}
