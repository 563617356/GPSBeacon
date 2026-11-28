import Foundation

/// Shared wire protocol between the GPS beacon (iPhone) and Reloc (iPad).
/// One notification carries 20 bytes: five little-endian Float32 values.
/// This fits the default BLE ATT MTU (23 bytes -> 20 byte payload) without negotiation.
public enum BLEGPSProtocol {
    public static let serviceUUID = UUID(uuidString: "A1B2C3D4-0001-4E5F-9A7B-1234567890AB")!
    public static let coordinateUUID = UUID(uuidString: "A1B2C3D4-0002-4E5F-9A7B-1234567890AB")!
    public static let localName = "GPSBeacon"
    public static let packetSize = 20
}

public struct GPSPacket: Equatable, Sendable {
    public var latitude: Float
    public var longitude: Float
    public var altitude: Float
    public var speedKnots: Float
    public var courseDegrees: Float

    public init(
        latitude: Float,
        longitude: Float,
        altitude: Float,
        speedKnots: Float,
        courseDegrees: Float
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.speedKnots = speedKnots
        self.courseDegrees = courseDegrees
    }

    public init?(data: Data) {
        guard data.count == BLEGPSProtocol.packetSize else { return nil }
        self.latitude = Self.float(at: 0, in: data)
        self.longitude = Self.float(at: 4, in: data)
        self.altitude = Self.float(at: 8, in: data)
        self.speedKnots = Self.float(at: 12, in: data)
        self.courseDegrees = Self.float(at: 16, in: data)
    }

    public var data: Data {
        var out = Data()
        out.reserveCapacity(BLEGPSProtocol.packetSize)
        append(Float(latitude), to: &out)
        append(Float(longitude), to: &out)
        append(Float(altitude), to: &out)
        append(Float(speedKnots), to: &out)
        append(Float(courseDegrees), to: &out)
        return out
    }

    private func append(_ value: Float, to data: inout Data) {
        var bits = value.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
    }

    private static func float(at offset: Int, in data: Data) -> Float {
        let raw = data.subdata(in: offset..<(offset + 4)).withUnsafeBytes {
            $0.load(as: UInt32.self)
        }
        return Float(bitPattern: UInt32(littleEndian: raw))
    }
}
