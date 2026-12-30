import CoreBluetooth
import Foundation
import PlayerCore

/// CoreBluetooth の実物。状態は queue（CBCentralManager の queue と同じ）の上だけで触る。
final class BLEDeviceLink: NSObject, DeviceLinkPort {
    private static let restoreIdentifier = "com.hhll.cueplayer.central"
    /// 名前がこれを含むのに定義と一致しない機器は、記録に残す（実機の名前が違った時の手がかり）
    private static let familiarNameParts = ["UFO", "Cyc", "Vorze", "A10"]

    private enum Phase: Equatable {
        case idle
        case connecting
        case discovering
        case ready
        /// 自分から切り、didDisconnect を待っている。reported は disconnected を出し終えたか
        case closing(reported: Bool)
    }

    private final class Device {
        /// 手放すと接続も切れるので、必ず持ち続ける
        var peripheral: CBPeripheral?
        /// 広告名。peripheral.name は違う名前や nil になることがあるので、こちらを優先する
        var name: String?
        var profile: DeviceProfile?
        var characteristic: CBCharacteristic?
        var phase: Phase = .idle
        var hasLoggedNoResponseMode = false
    }

    private let catalog: DeviceCatalog
    private let callbackQueue: DispatchQueue
    private let log: LogPort
    private let queue = DispatchQueue(label: "com.hhll.cueplayer.ble", qos: .userInitiated)

    private var central: CBCentralManager!
    private var eventHandler: ((DeviceLinkEvent) -> Void)?
    private var lastStateName: String?
    private var devices: [UUID: Device] = [:]
    /// つなぎたい id。切れたら、ここにある物だけつなぎ直す
    private var wantedIDs: Set<UUID> = []
    private var wantsScan = false
    private var loggedDiscoveries: Set<UUID> = []
    private var loggedUnknownNames: Set<String> = []

    init(catalog: DeviceCatalog, callbackQueue: DispatchQueue, log: LogPort) {
        self.catalog = catalog
        self.callbackQueue = callbackQueue
        self.log = log
        super.init()
        // queue の上で作る。代入が終わるまで delegate は呼ばれない。
        queue.sync {
            central = CBCentralManager(
                delegate: self, queue: queue,
                options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier])
        }
    }

    // MARK: DeviceLinkPort

    /// 設定した時に Bluetooth の状態が分かっていれば、すぐ1回知らせる（最初の通知の取りこぼしを防ぐ）。
    var onEvent: ((DeviceLinkEvent) -> Void)? {
        get { queue.sync { eventHandler } }
        set {
            queue.sync {
                eventHandler = newValue
                if let lastStateName { emit(.bluetoothState(lastStateName)) }
            }
        }
    }

    func startScan() {
        queue.async {
            self.wantsScan = true
            self.loggedDiscoveries.removeAll()
            self.beginScanIfPossible()
        }
    }

    func stopScan() {
        queue.async {
            self.wantsScan = false
            if self.isPoweredOn { self.central.stopScan() }
        }
    }

    /// 保存してある機器の名前を教える。connect より先に呼ぶ（profile は名前から引く）。
    func remember(id: UUID, name: String) {
        queue.async { self.device(id).name = name }
    }

    func connect(_ id: UUID) {
        queue.async {
            self.wantedIDs.insert(id)
            // closing なら didDisconnect の後でつなぎ直す。
            if self.device(id).phase == .idle { self.openConnection(id, code: "CONNECTING") }
        }
    }

    func disconnect(_ id: UUID) {
        queue.async {
            self.wantedIDs.remove(id)
            guard let device = self.devices[id], let peripheral = device.peripheral, self.isPoweredOn else { return }
            switch device.phase {
            case .idle:
                // 復元しただけで、まだ connect されていない接続も切る。
                self.central.cancelPeripheralConnection(peripheral)
            case .connecting:
                // つながる前の取り消しは didDisconnect が来るとは限らないので、待たずに終える。
                device.phase = .idle
                self.central.cancelPeripheralConnection(peripheral)
                self.reportDisconnected(id, reason: nil)
            case .discovering, .ready:
                device.phase = .closing(reported: false)
                device.characteristic = nil
                self.central.cancelPeripheralConnection(peripheral)
            case .closing:
                break
            }
        }
    }

    func write(_ bytes: [UInt8], to id: UUID, withResponse: Bool) {
        queue.async {
            guard let device = self.devices[id], device.phase == .ready,
                  let peripheral = device.peripheral, let characteristic = device.characteristic
            else {
                self.reportWriteFailed(id, reason: "NOT_READY")
                return
            }
            let data = Data(bytes)
            let supportsResponse = characteristic.properties.contains(.write)
            let supportsNoResponse = characteristic.properties.contains(.writeWithoutResponse)
            if supportsResponse && (withResponse || !supportsNoResponse) {
                peripheral.writeValue(data, for: characteristic, type: .withResponse)
                return
            }
            if withResponse && !device.hasLoggedNoResponseMode {
                device.hasLoggedNoResponseMode = true
                self.log.log("WRITE_NO_RESPONSE_MODE", self.label(id))
            }
            peripheral.writeValue(data, for: characteristic, type: .withoutResponse)
            self.emit(.writeCompleted(id: id))
        }
    }

    // MARK: queue の上

    private var isPoweredOn: Bool { central.state == .poweredOn }

    private func device(_ id: UUID) -> Device {
        if let device = devices[id] { return device }
        let device = Device()
        devices[id] = device
        return device
    }

    private func adopt(_ peripheral: CBPeripheral) {
        peripheral.delegate = self
        device(peripheral.identifier).peripheral = peripheral
    }

    private func emit(_ event: DeviceLinkEvent) {
        let handler = eventHandler
        callbackQueue.async { handler?(event) }
    }

    private func label(_ id: UUID) -> String {
        "\(devices[id]?.name ?? "?") \(id.uuidString)"
    }

    private func reportDisconnected(_ id: UUID, reason: String?) {
        log.log("DISCONNECTED", "\(label(id)) \(reason ?? "requested")")
        emit(.disconnected(id: id, reason: reason))
    }

    private func reportWriteFailed(_ id: UUID, reason: String) {
        log.log("WRITE_FAILED", "\(label(id)) \(reason)")
        emit(.writeFailed(id: id, reason: reason))
    }

    private func beginScanIfPossible() {
        guard wantsScan, isPoweredOn else { return }
        log.log("SCAN_START", "")
        central.scanForPeripherals(
            withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    /// 期限なしでつなぐ。poweredOn でなければ、なった時にここへ戻る。
    private func openConnection(_ id: UUID, code: String) {
        guard isPoweredOn, wantedIDs.contains(id) else { return }
        if let known = central.retrievePeripherals(withIdentifiers: [id]).first { adopt(known) }
        let device = self.device(id)
        guard let peripheral = device.peripheral else {
            log.log(code, "\(label(id)) waiting for scan")
            return
        }
        log.log(code, label(id))
        if peripheral.state == .connected {
            // 復元した接続。didConnect はもう来ない。
            discover(peripheral, of: device)
        } else {
            device.phase = .connecting
            central.connect(peripheral, options: nil)
        }
    }

    private func discover(_ peripheral: CBPeripheral, of device: Device) {
        let id = peripheral.identifier
        if device.name == nil { device.name = peripheral.name }
        device.phase = .discovering
        guard let name = device.name, let profile = catalog.profile(advertisedName: name) else {
            wantedIDs.remove(id)  // つなぎ直しても変わらない
            abandon(peripheral, of: device, reason: "PROFILE_NOT_FOUND")
            return
        }
        device.profile = profile
        peripheral.discoverServices([CBUUID(string: profile.serviceUUID)])
    }

    /// つながったが使えない機器を切る。集合に残っていれば、切れた後でつなぎ直す。
    private func abandon(_ peripheral: CBPeripheral, of device: Device, reason: String) {
        device.phase = .closing(reported: true)
        device.characteristic = nil
        reportDisconnected(peripheral.identifier, reason: reason)
        central.cancelPeripheralConnection(peripheral)
    }

    private func abandonForMissingService(_ peripheral: CBPeripheral, of device: Device) {
        wantedIDs.remove(peripheral.identifier)  // 残すと、つなぐ・切るが終わりなく続く
        abandon(peripheral, of: device, reason: "SERVICE_NOT_FOUND")
    }

    /// 切断と接続の失敗に共通の後始末。集合にあれば同じ機器へすぐつなぎ直す。
    private func finishConnection(_ peripheral: CBPeripheral, reason: String?) {
        let id = peripheral.identifier
        let device = self.device(id)
        let phase = device.phase
        device.phase = .idle
        device.characteristic = nil
        if phase != .idle && phase != .closing(reported: true) {
            reportDisconnected(id, reason: reason)
        }
        openConnection(id, code: "RECONNECTING")
    }

    /// Bluetooth が使えなくなった時は didDisconnect が来るとは限らないので、自分で切れた扱いにする。
    private func dropAllConnections(stateName: String, invalidatesPeripherals: Bool) {
        for (id, device) in devices {
            let phase = device.phase
            device.phase = .idle
            device.characteristic = nil
            if phase != .idle && phase != .closing(reported: true) {
                reportDisconnected(id, reason: "BLUETOOTH_\(stateName)")
            }
            if invalidatesPeripherals { device.peripheral = nil }
        }
    }

    private static func name(of state: CBManagerState) -> String {
        switch state {
        case .unknown: return "unknown"
        case .resetting: return "resetting"
        case .unsupported: return "unsupported"
        case .unauthorized: return "unauthorized"
        case .poweredOff: return "poweredOff"
        case .poweredOn: return "poweredOn"
        @unknown default: return "unknown"
        }
    }
}

// MARK: CBCentralManagerDelegate（queue の上で呼ばれる）

extension BLEDeviceLink: CBCentralManagerDelegate {
    /// centralManagerDidUpdateState より先に呼ばれる。ここでは持つだけにして、つなぐのは connect を待つ。
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let peripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        for peripheral in peripherals {
            adopt(peripheral)
            log.log("RESTORED", label(peripheral.identifier))
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let stateName = Self.name(of: central.state)
        lastStateName = stateName
        log.log("BLE_STATE", stateName)
        emit(.bluetoothState(stateName))

        guard central.state == .poweredOn else {
            // poweredOff より下の状態では、持っている CBPeripheral が無効になる。
            dropAllConnections(stateName: stateName, invalidatesPeripherals: central.state != .poweredOff)
            return
        }
        beginScanIfPossible()
        for id in wantedIDs where device(id).phase == .idle {
            openConnection(id, code: "CONNECTING")
        }
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard let name = advertised ?? peripheral.name else { return }
        guard catalog.profile(advertisedName: name) != nil else {
            if Self.familiarNameParts.contains(where: { name.contains($0) }),
               loggedUnknownNames.insert(name).inserted {
                log.log("SCAN_UNKNOWN_NAME", name)
            }
            return
        }
        let id = peripheral.identifier
        adopt(peripheral)
        let device = self.device(id)
        device.name = name
        if loggedDiscoveries.insert(id).inserted { log.log("DISCOVERED", label(id)) }
        emit(.discovered(id: id, name: name))
        if device.phase == .idle { openConnection(id, code: "CONNECTING") }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let id = peripheral.identifier
        // 集合に無い物は、復元した接続（connect を待つ）か、取り消しと入れ違いの物。
        guard wantedIDs.contains(id) else { return }
        adopt(peripheral)
        discover(peripheral, of: device(id))
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finishConnection(peripheral, reason: error?.codeLabel ?? "CONNECT_FAILED")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        finishConnection(peripheral, reason: error?.codeLabel)
    }
}

// MARK: CBPeripheralDelegate（queue の上で呼ばれる）

extension BLEDeviceLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let device = self.device(peripheral.identifier)
        guard device.phase == .discovering, let profile = device.profile else { return }
        if let error {
            abandon(peripheral, of: device, reason: error.codeLabel)
            return
        }
        let serviceUUID = CBUUID(string: profile.serviceUUID)
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            abandonForMissingService(peripheral, of: device)
            return
        }
        peripheral.discoverCharacteristics([CBUUID(string: profile.writeCharacteristicUUID)], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let id = peripheral.identifier
        let device = self.device(id)
        guard device.phase == .discovering, let profile = device.profile else { return }
        if let error {
            abandon(peripheral, of: device, reason: error.codeLabel)
            return
        }
        let writeUUID = CBUUID(string: profile.writeCharacteristicUUID)
        guard let characteristic = service.characteristics?.first(where: { $0.uuid == writeUUID }),
              !characteristic.properties.isDisjoint(with: [.write, .writeWithoutResponse])
        else {
            abandonForMissingService(peripheral, of: device)
            return
        }
        device.characteristic = characteristic
        device.phase = .ready
        log.log("READY", label(id))
        emit(.ready(id: id, name: device.name ?? profile.displayName))
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        let id = peripheral.identifier
        guard devices[id]?.phase == .ready else { return }
        if let error {
            reportWriteFailed(id, reason: error.codeLabel)
        } else {
            emit(.writeCompleted(id: id))
        }
    }
}
