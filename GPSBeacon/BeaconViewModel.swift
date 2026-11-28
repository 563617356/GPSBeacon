import CoreBluetooth
import CoreLocation
import Foundation
import SwiftUI

@MainActor
public final class BeaconViewModel: NSObject, ObservableObject {
    @Published public private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published public private(set) var bluetoothState: CBManagerState = .unknown
    @Published public private(set) var isBroadcasting = false
    @Published public private(set) var subscriberCount = 0
    @Published public private(set) var latestLocation: CLLocation?
    @Published public private(set) var lastSentAt: Date?
    @Published public var statusMessage = "Not started"

    private let locationManager = CLLocationManager()
    private var peripheralManager: CBPeripheralManager!
    private var coordinateCharacteristic: CBMutableCharacteristic?
    private var pendingPackets: [Data] = []
    private var isDraining = false

    public override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.activityType = .otherNavigation
        locationManager.distanceFilter = kCLDistanceFilterNone
        authorizationStatus = locationManager.authorizationStatus
        peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
    }

    public func requestLocationPermission() {
        locationManager.requestAlwaysAuthorization()
    }

    public func start() {
        guard peripheralManager.state == .poweredOn else {
            statusMessage = "Bluetooth is not powered on (\(bluetoothStateText))."
            return
        }
        guard authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse else {
            requestLocationPermission()
            statusMessage = "Location permission required."
            return
        }

        let characteristic = CBMutableCharacteristic(
            type: CBUUID(nsuuid: BLEGPSProtocol.coordinateUUID),
            properties: [.notify],
            value: nil,
            permissions: []
        )
        let service = CBMutableService(type: CBUUID(nsuuid: BLEGPSProtocol.serviceUUID), primary: true)
        service.characteristics = [characteristic]
        coordinateCharacteristic = characteristic

        peripheralManager.removeAllServices()
        peripheralManager.add(service)
        locationManager.startUpdatingLocation()
        statusMessage = "Publishing service…"
    }

    public func stop() {
        peripheralManager.stopAdvertising()
        peripheralManager.removeAllServices()
        coordinateCharacteristic = nil
        pendingPackets.removeAll()
        subscriberCount = 0
        locationManager.stopUpdatingLocation()
        isBroadcasting = false
        statusMessage = "Stopped"
    }

    private func publish(_ packet: GPSPacket) {
        guard let characteristic = coordinateCharacteristic else { return }
        let data = packet.data
        if peripheralManager.updateValue(data, for: characteristic, onSubscribedCentrals: nil) {
            lastSentAt = Date()
            return
        }
        pendingPackets.append(data)
        if pendingPackets.count > 8 {
            pendingPackets.removeFirst(pendingPackets.count - 8)
        }
    }

    private func drainPendingPackets() {
        guard let characteristic = coordinateCharacteristic, !isDraining else { return }
        isDraining = true
        while let next = pendingPackets.first {
            if peripheralManager.updateValue(next, for: characteristic, onSubscribedCentrals: nil) {
                pendingPackets.removeFirst()
                lastSentAt = Date()
            } else {
                break
            }
        }
        isDraining = false
    }

    public var bluetoothStateText: String {
        switch bluetoothState {
        case .poweredOn: return "On"
        case .poweredOff: return "Off"
        case .resetting: return "Resetting"
        case .unauthorized: return "Unauthorized"
        case .unsupported: return "Unsupported"
        case .unknown: return "Unknown"
        @unknown default: return "Unknown"
        }
    }

    public var authorizationText: String {
        switch authorizationStatus {
        case .authorizedAlways: return "Always"
        case .authorizedWhenInUse: return "While in use"
        case .denied, .restricted: return "Denied"
        case .notDetermined: return "Not determined"
        @unknown default: return "Unknown"
        }
    }
}

extension BeaconViewModel: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.authorizationStatus = manager.authorizationStatus
        }
    }

    nonisolated public func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard let location = locations.last else { return }
        let packet = GPSPacket(
            latitude: Float(location.coordinate.latitude),
            longitude: Float(location.coordinate.longitude),
            altitude: Float(location.altitude),
            speedKnots: Float(max(0, location.speed) * 1.943844),
            courseDegrees: Float(location.course >= 0 ? location.course : 0)
        )
        Task { @MainActor in
            self.latestLocation = location
            self.publish(packet)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.statusMessage = "Location error: \(error.localizedDescription)"
        }
    }
}

extension BeaconViewModel: CBPeripheralManagerDelegate {
    nonisolated public func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        Task { @MainActor in
            self.bluetoothState = peripheral.state
            if peripheral.state != .poweredOn {
                self.isBroadcasting = false
                self.statusMessage = "Bluetooth \(self.bluetoothStateText)."
            }
        }
    }

    nonisolated public func peripheralManager(
        _ peripheral: CBPeripheralManager,
        didAdd service: CBService,
        error: Error?
    ) {
        Task { @MainActor in
            if let error {
                self.statusMessage = "Service error: \(error.localizedDescription)"
                return
            }
            peripheral.startAdvertising([
                CBAdvertisementDataServiceUUIDsKey: [BLEGPSProtocol.serviceUUID],
                CBAdvertisementDataLocalNameKey: BLEGPSProtocol.localName
            ])
            self.isBroadcasting = true
            self.statusMessage = "Advertising as \(BLEGPSProtocol.localName)"
        }
    }

    nonisolated public func peripheralManager(
        _ peripheral: CBPeripheralManager,
        central: CBCentral,
        didSubscribeTo characteristic: CBCharacteristic
    ) {
        Task { @MainActor in
            self.subscriberCount += 1
            self.statusMessage = "Subscriber connected (\(self.subscriberCount))"
        }
    }

    nonisolated public func peripheralManager(
        _ peripheral: CBPeripheralManager,
        central: CBCentral,
        didUnsubscribeFrom characteristic: CBCharacteristic
    ) {
        Task { @MainActor in
            self.subscriberCount = max(0, self.subscriberCount - 1)
            self.statusMessage = "Subscriber disconnected (\(self.subscriberCount))"
        }
    }

    nonisolated public func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        Task { @MainActor in
            self.drainPendingPackets()
        }
    }
}
