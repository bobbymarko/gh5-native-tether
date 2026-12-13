import AppKit
import Foundation
import ImageCaptureCore

/// Runs PTP commands one at a time, in the order they were requested.
/// Live view frames, captures and downloads interleave through this.
@MainActor
final class PTPQueue {
    private var tail: Task<Void, Never>?

    func run<T>(_ operation: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task { @MainActor () async throws -> T in
            await previous?.value
            return try await operation()
        }
        tail = Task { @MainActor in _ = try? await task.value }
        return try await task.value
    }
}

enum CameraError: LocalizedError {
    case notConnected
    case camera(String)

    var errorDescription: String? {
        switch self {
        case .notConnected: return "No camera connected."
        case .camera(let message): return message
        }
    }
}

/// Talks to a Panasonic LUMIX through macOS's own camera service (ImageCaptureCore),
/// so it coexists with ptpcamerad instead of fighting it.
@MainActor
final class CameraController: NSObject, ObservableObject {
    enum State: Equatable {
        case searching
        case connecting(String)
        case live(String)
    }

    @Published private(set) var state: State = .searching
    @Published private(set) var fps: Int = 0
    @Published private(set) var liveSize: CGSize = .zero
    /// Exposure and white balance as the camera currently reports them.
    @Published private(set) var settings: [SettingKind: SettingState] = [:]

    /// A live view JPEG, delivered on the main thread.
    var onFrame: ((Data) -> Void)?
    var onDownloadBegan: ((String) -> Void)?
    var onDownloaded: ((URL) -> Void)?
    var onDownloadFailed: ((String) -> Void)?
    var onError: ((String) -> Void)?
    var destinationFolder: () -> URL = { FileManager.default.temporaryDirectory }
    /// Renames a download: (camera file name, folder) → file name to save as.
    var fileName: (String, URL) -> String = { name, _ in name }

    private let browser = ICDeviceBrowser()
    private var camera: ICCameraDevice?
    private var queue = PTPQueue()
    private var liveTask: Task<Void, Never>?
    private var settingsTask: Task<Void, Never>?
    /// Settings being changed right now; polling doesn't overwrite them until the change lands.
    private var settingsInFlight = Set<SettingKind>()
    private var whiteBalancePreset: UInt32?
    @Published private(set) var fineTune = FineTune()
    private var fineTuneInFlight = false
    /// Values to hold while settings are locked; nil when unlocked.
    @Published private(set) var lockedSettings: [SettingKind: UInt32]?
    private var lockedFineTune: FineTune?
    private var restoringLock = false
    /// Focus mode from the camera's focus lever (0x02000071): 3 is MF; 4, 5 and 6 are AF-S, AF-C and AF-F.
    @Published private(set) var focusMode: UInt32?
    @Published private(set) var exposureLocked = false
    @Published private(set) var focusLocked = false
    /// Where focus is, in fine steps counted from wherever it was when the app connected (nearer is lower).
    /// The camera doesn't report a focus position, so this is the app's own tally of the moves it made;
    /// turning the focus ring by hand isn't counted.
    @Published private(set) var focusPosition = 0
    /// Battery percentage from the standard PTP property 0x5001 (ImageCaptureCore doesn't report it for the GH5).
    @Published private(set) var batteryLevel: Int?
    /// Called when the battery drops past 20% and again past 10%.
    var onLowBattery: ((Int) -> Void)?
    private var batteryWarned: Set<Int> = []
    private var framesThisSecond = 0
    private var fpsTimer: Timer?

    private var knownHandles: Set<UInt32>?
    private var inFlight = Set<UInt32>()
    private var finished = Set<UInt32>()
    /// "name|size" of files saved or being saved, so one photo announced by two events is saved once.
    private var savedFiles = Set<String>()
    private var lastObjectEvent = Date.distantPast

    private static let chunkSize: UInt32 = 2 * 1024 * 1024
    private static let panasonicVendorID = 0x04DA

    var isLive: Bool { if case .live = state { return true } else { return false } }

    func start() {
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(
            rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)!
        browser.start()
        fpsTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.fps = self.framesThisSecond
                self.framesThisSecond = 0
            }
        }
    }

    // MARK: Commands

    @discardableResult
    private func send(_ op: UInt16, _ params: [UInt32] = [], data: Data? = nil) async throws -> PTPReply {
        guard let camera else { throw CameraError.notConnected }
        return try await queue.run {
            let (inData, response) = try await camera.requestSendPTPCommand(PTP.command(op, params), outData: data)
            return PTPReply(response: response, data: inData)
        }
    }

    /// Retries while the camera reports busy (or the new object isn't ready yet).
    private func sendWhenReady(_ op: UInt16, _ params: [UInt32], timeout: TimeInterval = 8) async throws -> PTPReply {
        let deadline = Date().addingTimeInterval(timeout)
        while true {
            let reply = try await send(op, params)
            let retryable = reply.code == PTPCode.deviceBusy || reply.code == PTPCode.invalidObjectHandle
            if !retryable || Date() > deadline { return reply }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    // MARK: Live view

    private func startLiveView() {
        liveTask?.cancel()
        liveTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.selectLargestLiveViewSize()
                let start = try await self.send(PTPOp.panasonicLiveView, [0x0d00_0010])
                guard start.ok else {
                    self.onError?(String(format: "The camera refused live view (0x%04X).", start.code))
                    return
                }
                try await Task.sleep(nanoseconds: 300_000_000)
                Task { await self.loadKnownHandles() }
                self.startSettingsPolling()
                var misses = 0
                while !Task.isCancelled {
                    let reply = try await self.send(PTPOp.panasonicLiveViewImage)
                    if reply.ok, let jpeg = PTP.extractJPEG(reply.data) {
                        misses = 0
                        self.framesThisSecond += 1
                        self.onFrame?(jpeg)
                    } else {
                        misses += 1
                        if misses % 30 == 0 { _ = try? await self.send(PTPOp.panasonicLiveView, [0x0d00_0010]) }
                        try await Task.sleep(nanoseconds: 33_000_000)
                    }
                }
            } catch is CancellationError {
            } catch {
                if self.camera != nil { self.onError?("Live view stopped: \(error.localizedDescription)") }
            }
        }
    }

    private func selectLargestLiveViewSize() async throws {
        let list = try await send(PTPOp.panasonicGetLiveViewParams, [0x0d80_0012])
        let current = try await send(PTPOp.panasonicGetLiveViewParams, [0x0d80_0011])
        let formats = list.ok ? LiveViewFormat.parseList(list.data) : []
        let now = current.ok ? LiveViewFormat.parseCurrent(current.data) : nil
        guard let best = formats.max(by: { $0.area < $1.area }) else { return }
        if let now, now.width == best.width, now.height == best.height {
            liveSize = CGSize(width: Int(now.width), height: Int(now.height))
            return
        }
        let set = try await send(PTPOp.panasonicSetLiveViewParams, [0x0d80_0011], data: best.setPayload)
        if set.ok { liveSize = CGSize(width: Int(best.width), height: Int(best.height)) }
    }

    func shutdown() async {
        liveTask?.cancel()
        liveTask = nil
        guard let camera else { return }
        _ = try? await send(PTPOp.panasonicLiveView, [0x0d00_0011])
        _ = try? await camera.requestCloseSession()
    }

    // MARK: Settings

    /// Reads settings now, then every 2 seconds so changes made on the camera body show up.
    private func startSettingsPolling() {
        settingsTask?.cancel()
        settingsTask = Task { @MainActor [weak self] in
            await self?.restoreFocusAssist()
            var tick = 0
            while !Task.isCancelled {
                await self?.refreshSettings()
                if tick % 15 == 0 { await self?.refreshBattery() }   // every 30 s
                tick += 1
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    func refreshBattery() async {
        guard let reply = try? await send(PTPOp.getDevicePropValue, [0x5001]), reply.ok, let level = reply.data.first else { return }
        let percent = Int(level)
        batteryLevel = percent
        for threshold in [20, 10] {
            if percent <= threshold, !batteryWarned.contains(threshold) {
                batteryWarned.formUnion([20, 10].filter { $0 >= threshold })
                onLowBattery?(percent)
                break
            }
            // Charged or swapped: warn again next time.
            if percent > threshold + 5 { batteryWarned.remove(threshold) }
        }
    }

    func refreshSettings() async {
        for kind in SettingKind.allCases where !settingsInFlight.contains(kind) {
            guard let reply = try? await send(PTPOp.panasonicListProperty, [kind.listCode, 0, 0]), reply.ok,
                  let parsed = PanasonicProperty.list(reply.data, valueSize: kind.valueSize) else { continue }
            var current = parsed.current
            if kind == .whiteBalance {
                whiteBalancePreset = current
                if WhiteBalance.temperatureSlots.contains(current),
                   let k = try? await send(PTPOp.panasonicGetProperty, [WhiteBalance.kelvinCode]),
                   k.ok, let kelvin = PanasonicProperty.value(k.data) {
                    current = (kelvin & 0xFFFF) | WhiteBalance.kelvinFlag
                }
            }
            guard !settingsInFlight.contains(kind) else { continue }
            let state = SettingState(current: current, options: SettingFormat.options(kind, raw: parsed.options))
            if settings[kind] != state { settings[kind] = state }
        }
        if !fineTuneInFlight,
           let ab = try? await send(PTPOp.panasonicGetProperty, [FineTune.amberBlueCode]), ab.ok, let abValue = PanasonicProperty.value(ab.data),
           let gm = try? await send(PTPOp.panasonicGetProperty, [FineTune.greenMagentaCode]), gm.ok, let gmValue = PanasonicProperty.value(gm.data),
           !fineTuneInFlight {
            let value = FineTune(ab: FineTune.decode(abValue), gm: FineTune.decode(gmValue))
            if fineTune != value { fineTune = value }
        }
        if let reply = try? await send(PTPOp.panasonicGetProperty, [Focus.modeCode]), reply.ok,
           let mode = PanasonicProperty.value(reply.data), focusMode != mode {
            focusMode = mode
        }
        enforceLock()
    }

    /// Changes a setting from the UI. Ignored while settings are locked.
    func set(_ kind: SettingKind, to value: UInt32) {
        guard camera != nil, lockedSettings == nil, settings[kind]?.current != value else { return }
        Task { @MainActor in
            do { try await self.apply(kind, value) } catch { self.onError?(error.localizedDescription) }
            await self.refreshSettings()
        }
    }

    /// Sets a value on the camera and waits for it to be accepted.
    func apply(_ kind: SettingKind, _ value: UInt32) async throws {
        guard camera != nil else { return }
        settings[kind]?.current = value
        settingsInFlight.insert(kind)
        defer { settingsInFlight.remove(kind) }
        if kind == .whiteBalance, value & WhiteBalance.kelvinFlag != 0 {
            // Kelvin lives in a "color temperature" white balance slot; switch to one first if needed.
            if !WhiteBalance.temperatureSlots.contains(whiteBalancePreset ?? 0) {
                try await setProperty(kind.setCode, WhiteBalance.temperatureSlot, size: 2, label: "white balance")
                whiteBalancePreset = WhiteBalance.temperatureSlot
            }
            try await setProperty(WhiteBalance.kelvinCode, value & 0xFFFF, size: 2, label: "color temperature")
        } else {
            try await setProperty(kind.setCode, value, size: kind.valueSize, label: kind.title.lowercased())
            if kind == .whiteBalance { whiteBalancePreset = value }
        }
    }

    /// Changes white balance fine-tune from the UI. Ignored while settings are locked.
    func setFineTune(_ value: FineTune) {
        guard camera != nil, lockedSettings == nil, value != fineTune else { return }
        Task { @MainActor in
            do { try await self.applyFineTune(value) } catch { self.onError?(error.localizedDescription) }
        }
    }

    func applyFineTune(_ value: FineTune) async throws {
        guard camera != nil else { return }
        let old = fineTune
        fineTune = value
        fineTuneInFlight = true
        defer { fineTuneInFlight = false }
        if value.ab != old.ab {
            try await setProperty(FineTune.amberBlueCode, FineTune.encode(value.ab), size: 2, label: "white balance fine-tune")
        }
        if value.gm != old.gm {
            try await setProperty(FineTune.greenMagentaCode, FineTune.encode(value.gm), size: 2, label: "white balance fine-tune")
        }
    }

    // MARK: Focus

    var isManualFocus: Bool { focusMode == Focus.manual }

    /// Runs the camera's own autofocus once, at its current AF area.
    func autofocusOnce() async throws {
        let reply = try await send(PTPOp.panasonicRecControlAFAE, [Focus.oneShotAF])
        guard reply.ok else { throw CameraError.camera(String(format: "The camera didn't autofocus (0x%04X).", reply.code)) }
    }

    /// Moves the focus motor for a short time, then stops it. Only works in MF.
    func driveFocus(_ speed: Focus.Drive, seconds: Double) async throws {
        let reply = try await send(PTPOp.panasonicFocusDrive, [Focus.driveSelector], data: Focus.drivePayload(speed.rawValue))
        guard reply.ok else {
            throw CameraError.camera(String(format: "The camera didn't move focus (0x%04X). Set the focus lever to MF.", reply.code))
        }
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        let stop = try await send(PTPOp.panasonicFocusDrive, [Focus.driveSelector], data: Focus.drivePayload(0))
        focusPosition += Focus.steps(speed, seconds: seconds)
        guard stop.ok else { throw CameraError.camera("The camera may not have stopped moving focus. Check it before moving focus again.") }
    }

    /// Runs `body` with the camera's MF Assist turned off, so its magnified inset doesn't cover live view while focus
    /// moves, then puts the photographer's setting back. The setting is also saved, so if the camera is unplugged
    /// mid-way it's put back on the next connection.
    func withoutFocusAssist<T>(_ body: () async throws -> T) async throws -> T {
        guard let reply = try? await send(PTPOp.panasonicGetProperty, [Focus.assistCode]), reply.ok,
              let original = PanasonicProperty.value(reply.data), original != Focus.assistOff,
              (try? await setProperty(Focus.assistCode, Focus.assistOff, size: 2, label: "MF Assist")) != nil
        else { return try await body() }
        UserDefaults.standard.set(Int(original), forKey: Self.assistRestoreKey)
        let result: Result<T, Error>
        do { result = .success(try await body()) } catch { result = .failure(error) }
        await restoreFocusAssist()
        return try result.get()
    }

    private static let assistRestoreKey = "mfAssistToRestore"

    /// Puts back an MF Assist setting left off by a focus run that was cut short.
    private func restoreFocusAssist() async {
        guard let value = UserDefaults.standard.object(forKey: Self.assistRestoreKey) as? Int else { return }
        if (try? await setProperty(Focus.assistCode, UInt32(value), size: 2, label: "MF Assist")) != nil {
            UserDefaults.standard.removeObject(forKey: Self.assistRestoreKey)
        }
    }

    /// One fine step, the repeatable unit used for focus stacking.
    func stepFocus(near: Bool) async throws {
        try await driveFocus(near ? .nearSlow : .farSlow, seconds: Focus.fineSeconds)
    }

    /// AE lock and AF lock. The camera only has "clear both", so unlocking one re-locks the other.
    func setExposureLock(_ on: Bool) async throws { try await applyAFAELocks(ae: on, af: focusLocked) }
    func setFocusLock(_ on: Bool) async throws { try await applyAFAELocks(ae: exposureLocked, af: on) }

    private func applyAFAELocks(ae: Bool, af: Bool) async throws {
        let code: UInt32 = ae && af ? Focus.lockAFAE : (ae ? Focus.lockAE : (af ? Focus.lockAF : Focus.lockClear))
        if (!ae || !af) && (exposureLocked || focusLocked) {
            let clear = try await send(PTPOp.panasonicRecControlAFAE, [Focus.lockClear])
            guard clear.ok else { throw CameraError.camera(String(format: "The camera didn't clear the lock (0x%04X).", clear.code)) }
        }
        if code != Focus.lockClear {
            let reply = try await send(PTPOp.panasonicRecControlAFAE, [code])
            guard reply.ok else { throw CameraError.camera(String(format: "The camera didn't lock (0x%04X).", reply.code)) }
        }
        exposureLocked = ae
        focusLocked = af
    }

    // MARK: Lock

    var isLocked: Bool { lockedSettings != nil }

    /// Remembers the current values; if they change on the camera body, they're put back.
    func setLocked(_ locked: Bool) {
        guard locked else { lockedSettings = nil; lockedFineTune = nil; return }
        lockedSettings = settings.mapValues(\.current)
        lockedFineTune = fineTune
        var autos: [String] = []
        if let iso = settings[.iso]?.current, iso >= 0xFFFF_FFFE { autos.append("ISO") }
        if let wb = settings[.whiteBalance]?.current, [0x0002, 0x8014, 0x8015].contains(wb) { autos.append("white balance") }
        if !autos.isEmpty {
            onError?("Settings locked, but \(autos.joined(separator: " and ")) \(autos.count > 1 ? "are" : "is") on auto, so the camera can still change \(autos.count > 1 ? "them" : "it").")
        }
    }

    private func enforceLock() {
        guard let locked = lockedSettings, !restoringLock else { return }
        let changed = SettingKind.allCases.filter { kind in
            guard let want = locked[kind], let have = settings[kind]?.current else { return false }
            return want != have && settings[kind]?.isAdjustable == true
        }
        let fineTuneChanged = lockedFineTune.map { $0 != fineTune } ?? false
        guard !changed.isEmpty || fineTuneChanged else { return }
        restoringLock = true
        Task { @MainActor in
            defer { self.restoringLock = false }
            do {
                for kind in changed { try await self.apply(kind, locked[kind]!) }
                if fineTuneChanged, let ft = self.lockedFineTune { try await self.applyFineTune(ft) }
                let names = changed.map { $0.title.lowercased() } + (fineTuneChanged ? ["white balance fine-tune"] : [])
                self.onError?("Settings are locked, so GH5 Tether put back the \(names.joined(separator: ", ")) changed on the camera. Unlock with ⌘L.")
            } catch {
                self.onError?(error.localizedDescription)
            }
        }
    }

    private func setProperty(_ code: UInt32, _ value: UInt32, size: Int, label: String) async throws {
        let payload = PanasonicProperty.setPayload(code: code, value: value, size: size)
        let reply = try await send(PTPOp.panasonicSetProperty, [code], data: payload)
        guard reply.ok else {
            throw CameraError.camera(String(format: "The camera didn't accept that %@ (0x%04X). The mode dial may not allow it.", label, reply.code))
        }
    }

    // MARK: Capture

    func capture() {
        guard camera != nil, isLive else { return }
        let pressed = Date()
        Task { @MainActor in
            do {
                let reply = try await self.send(PTPOp.panasonicInitiateCapture, [0x0300_0011])
                guard reply.ok else {
                    self.onError?(String(format: "The camera didn't take the photo (0x%04X). Check that it isn't in playback or a menu.", reply.code))
                    return
                }
                // Normally the camera announces the new file with an event. If it doesn't, look for it.
                try await Task.sleep(nanoseconds: 6_000_000_000)
                if self.lastObjectEvent < pressed { await self.pollForNewObjects() }
            } catch {
                self.onError?("Couldn't take the photo: \(error.localizedDescription)")
            }
        }
    }

    private func objectHandles() async throws -> Set<UInt32>? {
        let reply = try await send(PTPOp.getObjectHandles, [0xFFFF_FFFF, 0, 0])
        guard reply.ok else { return nil }
        let r = ByteReader(reply.data)
        let n = Int(r.u32(0))
        return Set((0..<n).map { r.u32(4 + $0 * 4) })
    }

    private func loadKnownHandles() async {
        if knownHandles == nil, let handles = try? await objectHandles() { knownHandles = handles }
    }

    private func pollForNewObjects() async {
        guard let known = knownHandles, let now = try? await objectHandles() else {
            await loadKnownHandles()
            return
        }
        for handle in now.subtracting(known).subtracting(inFlight).sorted() {
            download(handle, volatile: false)
        }
    }

    // MARK: Events and downloads

    fileprivate func handle(event data: Data) {
        guard let event = PTPEvent(data) else { return }
        switch event.code {
        case PTPEventCode.panasonicObjectAdded, PTPEventCode.objectAdded, PTPEventCode.panasonicObjectAddedSDRAM:
            guard let handle = event.params.first, handle != 0, handle != .max else { return }
            lastObjectEvent = Date()
            download(handle, volatile: event.code == PTPEventCode.panasonicObjectAddedSDRAM)
        default:
            break
        }
    }

    private func download(_ handle: UInt32, volatile: Bool) {
        guard !inFlight.contains(handle), volatile || !finished.contains(handle) else { return }
        inFlight.insert(handle)
        Task { @MainActor in
            defer { self.inFlight.remove(handle) }
            var name = "photo"
            var shown = "photo"   // the name it's saved as
            do {
                let infoReply = try await self.sendWhenReady(PTPOp.getObjectInfo, [handle])
                guard infoReply.ok, let info = PTPObjectInfo(infoReply.data), !info.isFolder else { return }
                name = info.filename.isEmpty ? String(format: "IMG_%08X", handle) : info.filename
                let key = "\(name)|\(info.size)"
                guard !self.savedFiles.contains(key) else { return }
                self.savedFiles.insert(key)
                self.knownHandles?.insert(handle)
                if !volatile { self.finished.insert(handle) }
                let folder = self.destinationFolder()
                let url = Self.uniqueURL(in: folder, name: self.fileName(name, folder))
                shown = url.lastPathComponent
                self.onDownloadBegan?(shown)

                var bytes = Data(capacity: Int(info.size))
                var offset: UInt32 = 0
                while offset < info.size {
                    let count = min(Self.chunkSize, info.size - offset)
                    let part = try await self.sendWhenReady(PTPOp.getPartialObject, [handle, offset, count])
                    if part.code == PTPCode.operationNotSupported, offset == 0 {
                        let whole = try await self.sendWhenReady(PTPOp.getObject, [handle], timeout: 30)
                        guard whole.ok else { throw CameraError.camera(String(format: "0x%04X", whole.code)) }
                        bytes = whole.data
                        break
                    }
                    guard part.ok, !part.data.isEmpty else {
                        throw CameraError.camera(String(format: "transfer stopped (0x%04X)", part.code))
                    }
                    bytes.append(part.data)
                    offset += UInt32(part.data.count)
                }

                try bytes.write(to: url, options: .atomic)
                self.onDownloaded?(url)
            } catch {
                self.savedFiles = self.savedFiles.filter { !$0.hasPrefix(name + "|") }
                self.onDownloadFailed?(shown)
                self.onError?("Couldn't download \(name): \(error.localizedDescription)")
            }
        }
    }

    private static func uniqueURL(in folder: URL, name: String) -> URL {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var url = folder.appendingPathComponent(name)
        let stem = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(stem)-\(n)").appendingPathExtension(ext)
            n += 1
        }
        return url
    }

    // MARK: Connection lifecycle

    fileprivate func adopt(_ device: ICCameraDevice) {
        guard camera == nil else { return }
        if device.usbVendorID != 0, device.usbVendorID != Self.panasonicVendorID {
            onError?("\(device.name ?? "This camera") isn't a Panasonic LUMIX. GH5 Tether only supports LUMIX cameras.")
            return
        }
        camera = device
        queue = PTPQueue()
        state = .connecting(device.name ?? "camera")
        device.delegate = self
        device.requestOpenSession()
    }

    fileprivate func ready(_ device: ICCameraDevice) {
        guard device == camera else { return }
        state = .live(device.name ?? "LUMIX")
        startLiveView()
    }

    fileprivate func lost(_ device: ICDevice) {
        guard device == camera else { return }
        liveTask?.cancel()
        liveTask = nil
        settingsTask?.cancel()
        settingsTask = nil
        settings = [:]
        whiteBalancePreset = nil
        fineTune = FineTune()
        focusMode = nil
        exposureLocked = false
        focusLocked = false
        focusPosition = 0
        batteryLevel = nil
        batteryWarned = []
        camera = nil
        knownHandles = nil
        finished.removeAll()
        savedFiles.removeAll()
        state = .searching
        fps = 0
    }
}

// MARK: - ImageCaptureCore delegates

extension CameraController: ICDeviceBrowserDelegate, ICCameraDeviceDelegate {
    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let camera = device as? ICCameraDevice else { return }
        onMain { self.adopt(camera) }
    }

    nonisolated func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        onMain { self.lost(device) }
    }

    nonisolated func didRemove(_ device: ICDevice) {
        onMain { self.lost(device) }
    }

    nonisolated func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        guard let error else { return }
        onMain {
            self.onError?("Couldn't open the camera: \(error.localizedDescription). Quit LUMIX Tether or other camera apps and replug the camera.")
            self.lost(device)
        }
    }

    nonisolated func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        onMain { self.ready(device) }
    }

    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {
        onMain { self.handle(event: eventData) }
    }

    nonisolated func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: Error?) {}
    nonisolated func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    nonisolated func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    nonisolated func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    nonisolated func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {}
}

extension CameraController {
    /// ImageCaptureCore normally calls delegates on the main thread; hop there if it doesn't.
    nonisolated fileprivate func onMain(_ body: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(body)
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated(body) }
        }
    }
}
