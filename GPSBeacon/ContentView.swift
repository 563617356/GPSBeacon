import CoreLocation
import SwiftUI

struct ContentView: View {
    @StateObject private var beacon = BeaconViewModel()

    var body: some View {
        NavigationStack {
            Form {
                Section("Status") {
                    LabeledContent("Bluetooth", value: beacon.bluetoothStateText)
                    LabeledContent("Location permission", value: beacon.authorizationText)
                    LabeledContent("Broadcasting", value: beacon.isBroadcasting ? "Yes" : "No")
                    LabeledContent("Subscribers", value: "\(beacon.subscriberCount)")
                    Text(beacon.statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    if beacon.isBroadcasting {
                        Button(role: .destructive) {
                            beacon.stop()
                        } label: {
                            Text("Stop broadcasting")
                        }
                    } else {
                        Button {
                            beacon.start()
                        } label: {
                            Text("Start broadcasting")
                        }
                    }
                    if beacon.authorizationStatus == .notDetermined {
                        Button("Request location permission") {
                            beacon.requestLocationPermission()
                        }
                    }
                } footer: {
                    Text("Keeps this iPhone's real GPS on the BLE service \(BLEGPSProtocol.serviceUUID.uuidString). Reloc on the iPad subscribes to it.")
                }

                Section("Latest GPS") {
                    if let location = beacon.latestLocation {
                        LabeledContent("Latitude", value: String(format: "%.6f", location.coordinate.latitude))
                        LabeledContent("Longitude", value: String(format: "%.6f", location.coordinate.longitude))
                        LabeledContent("Altitude", value: String(format: "%.1f m", location.altitude))
                        LabeledContent("Accuracy", value: String(format: "± %.1f m", location.horizontalAccuracy))
                        LabeledContent("Speed", value: String(format: "%.1f kn", max(0, location.speed) * 1.943844))
                    } else {
                        Text("Waiting for GPS fix…")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("GPS Beacon")
        }
    }
}
