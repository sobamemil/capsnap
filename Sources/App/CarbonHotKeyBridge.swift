import Carbon.HIToolbox
import Core
import CoreGraphics
import Darwin
import Foundation

enum CarbonRegistrationError: Error, Equatable, LocalizedError, Sendable {
    case eventTargetUnavailable
    case eventHandlerInstallFailed(OSStatus)
    case hotKeyRegistrationFailed(id: UInt32, status: OSStatus)

    var errorDescription: String? {
        switch self {
        case .eventTargetUnavailable:
            return "Carbon 애플리케이션 이벤트 타깃을 초기화할 수 없습니다."
        case .eventHandlerInstallFailed(let status):
            return "Carbon 이벤트 핸들러 설치에 실패했습니다 (OSStatus \(status))."
        case .hotKeyRegistrationFailed(let id, let status):
            return "Carbon 단축키(ID \(id)) 등록에 실패했습니다 (OSStatus \(status))."
        }
    }
}

@MainActor
final class CarbonHotKeyBridge {
    enum TriggerPhase: Sendable {
        case pressed
        case released
    }

    enum TriggerKind: Sendable {
        case solo
        case shift
    }

    private enum ActiveRegistration: Equatable {
        case none
        case tier0(targetKey: TargetFunctionKey)
        case tier1(triggerKey: TargetFunctionKey)
    }

    private final class WeakBox {
        weak var owner: CarbonHotKeyBridge?
        init(_ owner: CarbonHotKeyBridge) {
            self.owner = owner
        }
    }

    private static let signature: OSType = 0x4350_534E // 'CPSN'
    private static let soloHotKeyID: UInt32 = 1
    private static let shiftHotKeyID: UInt32 = 2

    private static var nextToken: UInt = 1
    private static var registry: [UInt: WeakBox] = [:]

    private let token: UInt
    private var eventHandlerRef: EventHandlerRef?
    private var registeredHotKeys: [EventHotKeyRef] = []
    private var activeRegistration: ActiveRegistration = .none

    var onTriggerEvent: ((TriggerKind, TriggerPhase, UInt64) -> Void)?

    init() {
        let assigned = Self.nextToken
        Self.nextToken &+= 1
        self.token = assigned
        Self.registry[assigned] = WeakBox(self)
    }

    // MARK: - Registration (M2: All-or-nothing with automatic rollback)

    @discardableResult
    func registerTier0(targetKey: TargetFunctionKey) -> Result<Void, CarbonRegistrationError> {
        let desired = ActiveRegistration.tier0(targetKey: targetKey)
        if activeRegistration == desired,
           eventHandlerRef != nil,
           registeredHotKeys.count == 1 {
            return .success(())
        }

        unregisterHotKeysOnly()

        if case .failure(let error) = ensureEventHandlerInstalled() {
            unregisterAll()
            return .failure(error)
        }

        switch registerHotKey(
            keyCode: UInt32(targetKey.virtualKeyCode),
            modifiers: UInt32(shiftKey),
            id: Self.shiftHotKeyID
        ) {
        case .success(let shiftRef):
            registeredHotKeys = [shiftRef]
            activeRegistration = desired
            return .success(())
        case .failure(let error):
            unregisterAll()
            return .failure(error)
        }
    }

    @discardableResult
    func registerTier1(triggerKey: TargetFunctionKey) -> Result<Void, CarbonRegistrationError> {
        let desired = ActiveRegistration.tier1(triggerKey: triggerKey)
        if activeRegistration == desired,
           eventHandlerRef != nil,
           registeredHotKeys.count == 2 {
            return .success(())
        }

        unregisterHotKeysOnly()

        if case .failure(let error) = ensureEventHandlerInstalled() {
            unregisterAll()
            return .failure(error)
        }

        let soloRef: EventHotKeyRef
        switch registerHotKey(
            keyCode: UInt32(triggerKey.virtualKeyCode),
            modifiers: 0,
            id: Self.soloHotKeyID
        ) {
        case .success(let ref):
            soloRef = ref
        case .failure(let error):
            unregisterAll()
            return .failure(error)
        }

        switch registerHotKey(
            keyCode: UInt32(triggerKey.virtualKeyCode),
            modifiers: UInt32(shiftKey),
            id: Self.shiftHotKeyID
        ) {
        case .success(let shiftRef):
            registeredHotKeys = [soloRef, shiftRef]
            activeRegistration = desired
            return .success(())
        case .failure(let error):
            // M2: Roll back partial soloRef and event handler immediately on failure.
            UnregisterEventHotKey(soloRef)
            unregisterAll()
            return .failure(error)
        }
    }

    func unregisterAll() {
        unregisterHotKeysOnly()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
        activeRegistration = .none
    }

    func shutdown() {
        unregisterAll()
        Self.registry.removeValue(forKey: token)
    }

    // MARK: - Synthetic Pulse & Fallback

    func sendSwitchPulse(keyCode: UInt16, fallback: @MainActor () -> Void) {
        if IsSecureEventInputEnabled() || !CGPreflightPostEventAccess() {
            fallback()
            return
        }

        guard let source = CGEventSource(stateID: .privateState),
              let keyDown = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: CGKeyCode(keyCode),
                  keyDown: true
              ),
              let keyUp = CGEvent(
                  keyboardEventSource: source,
                  virtualKey: CGKeyCode(keyCode),
                  keyDown: false
              ) else {
            fallback()
            return
        }

        // Specify ONLY .maskSecondaryFn so any residual .maskShift is stripped.
        keyDown.flags = .maskSecondaryFn
        keyUp.flags = .maskSecondaryFn
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }

    // MARK: - Private Carbon Helpers

    private func unregisterHotKeysOnly() {
        for ref in registeredHotKeys {
            UnregisterEventHotKey(ref)
        }
        registeredHotKeys.removeAll()
    }

    private func registerHotKey(
        keyCode: UInt32,
        modifiers: UInt32,
        id: UInt32
    ) -> Result<EventHotKeyRef, CarbonRegistrationError> {
        guard let target = GetApplicationEventTarget() else {
            return .failure(.eventTargetUnavailable)
        }
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var outRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode,
            modifiers,
            hotKeyID,
            target,
            0,
            &outRef
        )
        guard status == noErr, let outRef else {
            return .failure(.hotKeyRegistrationFailed(
                id: id,
                status: status == noErr ? OSStatus(paramErr) : status
            ))
        }
        return .success(outRef)
    }

    private func ensureEventHandlerInstalled() -> Result<Void, CarbonRegistrationError> {
        if eventHandlerRef != nil {
            return .success(())
        }
        guard let target = GetApplicationEventTarget() else {
            return .failure(.eventTargetUnavailable)
        }

        var eventSpecs = [
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            ),
            EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyReleased)
            ),
        ]

        var handlerRef: EventHandlerRef?
        let userData = UnsafeMutableRawPointer(bitPattern: token)
        let status = InstallEventHandler(
            target,
            Self.carbonEventCallback,
            eventSpecs.count,
            &eventSpecs,
            userData,
            &handlerRef
        )

        guard status == noErr, let handlerRef else {
            return .failure(.eventHandlerInstallFailed(
                status == noErr ? OSStatus(paramErr) : status
            ))
        }
        eventHandlerRef = handlerRef
        return .success(())
    }

    private static func monotonicNowMs() -> UInt64 {
        clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1_000_000
    }

    private static func eventTimestampMs(from event: EventRef) -> UInt64 {
        // M3: Measure actual hardware event timestamp from HIToolbox EventTime (seconds since boot)
        // so main-thread scheduling latency cannot distort Shift overlap guard timing.
        let seconds = GetEventTime(event)
        if seconds.isFinite && seconds > 0 {
            return UInt64((seconds * 1000.0).rounded())
        }
        return monotonicNowMs()
    }

    private static let carbonEventCallback: EventHandlerUPP = { _, event, userData in
        // Thread defense: verify main thread immediately BEFORE calling any Carbon EventRef API.
        guard Thread.isMainThread, let event else {
            return OSStatus(eventNotHandledErr)
        }

        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )

        guard status == noErr, hotKeyID.signature == CarbonHotKeyBridge.signature else {
            return OSStatus(eventNotHandledErr)
        }

        let eventKind = GetEventKind(event)
        let phase: TriggerPhase
        if eventKind == UInt32(kEventHotKeyPressed) {
            phase = .pressed
        } else if eventKind == UInt32(kEventHotKeyReleased) {
            phase = .released
        } else {
            return OSStatus(eventNotHandledErr)
        }

        let kind: TriggerKind
        switch hotKeyID.id {
        case CarbonHotKeyBridge.soloHotKeyID:
            kind = .solo
        case CarbonHotKeyBridge.shiftHotKeyID:
            kind = .shift
        default:
            return OSStatus(eventNotHandledErr)
        }

        let eventTimeMs = CarbonHotKeyBridge.eventTimestampMs(from: event)
        let token = UInt(bitPattern: userData)

        MainActor.assumeIsolated {
            CarbonHotKeyBridge.registry[token]?.owner?.onTriggerEvent?(kind, phase, eventTimeMs)
        }

        return noErr
    }
}
