import CoreBluetooth
import CoreLocation
import CoreMotion
import MapKit
import Network
import SwiftUI

struct MotionPage: View {
    @State private var motion = CMMotionManager()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let data = motion.deviceMotion
            Form {
                Section("Angle") {
                    row("Roll", data.map { $0.attitude.roll * 180 / .pi }, "°")
                    row("Pitch", data.map { $0.attitude.pitch * 180 / .pi }, "°")
                    row("Yaw", data.map { $0.attitude.yaw * 180 / .pi }, "°")
                }
                Section("Turning speed") {
                    row("X", data?.rotationRate.x, "")
                    row("Y", data?.rotationRate.y, "")
                    row("Z", data?.rotationRate.z, "")
                }
                Section("Shake strength") {
                    row("Force", data.map { hypot(hypot($0.userAcceleration.x, $0.userAcceleration.y), $0.userAcceleration.z) }, " g")
                }
            }
        }
        .onAppear { motion.startDeviceMotionUpdates() }
        .onDisappear { motion.stopDeviceMotionUpdates() }
    }

    private func row(_ name: String, _ value: Double?, _ unit: String) -> some View {
        LabeledContent(name) {
            Text(value.map { "\($0.formatted(.number.precision(.fractionLength(1))))\(unit)" } ?? "No reading")
                .monospacedDigit()
        }
    }
}

struct StepsPage: View {
    @State private var pedometer = CMPedometer()
    @State private var altimeter = CMAltimeter()
    @State private var steps: Int?
    @State private var height: Double?
    @State private var pressure: Double?
    @State private var message = ""

    var body: some View {
        Form {
            LabeledContent("Steps on this page", value: steps.map(String.init) ?? "Waiting")
            LabeledContent("Height change", value: height.map { "\($0.formatted(.number.precision(.fractionLength(1)))) m" } ?? "Waiting")
            LabeledContent("Air pressure", value: pressure.map { "\($0.formatted(.number.precision(.fractionLength(2)))) kPa" } ?? "Waiting")
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
        }
        .onAppear {
            pedometer.startUpdates(from: .now) { data, error in
                Task { @MainActor in
                    if let data { steps = data.numberOfSteps.intValue }
                    if let error { message = "Steps: \(error.localizedDescription)" }
                }
            }
            altimeter.startRelativeAltitudeUpdates(to: .main) { data, error in
                if let data {
                    height = data.relativeAltitude.doubleValue
                    pressure = data.pressure.doubleValue
                }
                if let error { message = "Altitude: \(error.localizedDescription)" }
            }
        }
        .onDisappear {
            pedometer.stopUpdates()
            altimeter.stopRelativeAltitudeUpdates()
        }
    }
}

struct ProximityPage: View {
    @State private var count = 0
    @State private var isNear = false

    var body: some View {
        VStack(spacing: 12) {
            Text("\(count)").font(.system(size: 90, weight: .bold, design: .rounded))
            Text(isNear ? "Covered" : "Clear").foregroundStyle(.secondary)
        }
        .onAppear { UIDevice.current.isProximityMonitoringEnabled = true }
        .onDisappear { UIDevice.current.isProximityMonitoringEnabled = false }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.proximityStateDidChangeNotification)) { _ in
            isNear = UIDevice.current.proximityState
            if isNear { count += 1 }
        }
    }
}

@Observable
final class LocationModel: NSObject, CLLocationManagerDelegate {
    private(set) var location: CLLocation?
    private(set) var heading: Double?
    private(set) var message = "Finding you…"
    @ObservationIgnored private let manager = CLLocationManager()

    func start() {
        manager.delegate = self
        manager.requestWhenInUseAuthorization()
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .denied {
            message = "Location is off for this app. Turn it on in Settings."
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        location = locations.last
        if let accuracy = location?.horizontalAccuracy { message = "Accurate to about \(Int(accuracy)) m" }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        heading = newHeading.magneticHeading
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if location == nil { message = error.localizedDescription }
    }
}

struct LocationPage: View {
    @State private var model = LocationModel()
    @State private var camera = MapCameraPosition.userLocation(fallback: .automatic)

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $camera) { UserAnnotation() }
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                }
            HStack {
                Text(model.message)
                Spacer()
                if let heading = model.heading {
                    Image(systemName: "location.north.fill").rotationEffect(.degrees(-heading))
                    Text("\(Int(heading))°").monospacedDigit()
                }
            }
            .font(.subheadline)
            .padding()
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }
}

@Observable
final class BluetoothModel: NSObject, CBCentralManagerDelegate {
    struct Device: Identifiable {
        let id: UUID
        var name: String?
        var signal: Int
    }

    private(set) var devices: [UUID: Device] = [:]
    private(set) var message = "Starting…"
    @ObservationIgnored private var manager: CBCentralManager?

    func start() { manager = CBCentralManager(delegate: self, queue: .main) }

    func stop() {
        if manager?.state == .poweredOn { manager?.stopScan() }
        manager = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            message = "Looking…"
            central.scanForPeripherals(withServices: nil)
        case .poweredOff: message = "Bluetooth is off."
        case .unauthorized: message = "Bluetooth is off for this app. Turn it on in Settings."
        case .unsupported: message = "This iPhone has no Bluetooth."
        default: message = "Starting…"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        devices[peripheral.identifier] = Device(id: peripheral.identifier, name: peripheral.name, signal: rssi.intValue)
        message = "Found \(devices.count)"
    }
}

struct BluetoothPage: View {
    @State private var model = BluetoothModel()

    var body: some View {
        List {
            Section(model.message) {
                // Named devices first. Sorting by signal would make rows jump around.
                ForEach(model.devices.values.sorted { ($0.name ?? "~", $0.id.uuidString) < ($1.name ?? "~", $1.id.uuidString) }) { device in
                    LabeledContent(device.name ?? "No name", value: "\(device.signal) dBm")
                }
            }
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }
}

@Observable
final class LocalNetworkModel {
    private(set) var found: [String: Set<String>] = [:]
    private(set) var message = "Looking…"
    @ObservationIgnored private var browsers: [NWBrowser] = []

    func start() {
        for (type, title) in [("_airplay._tcp", "AirPlay"), ("_http._tcp", "Web devices")] {
            let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                self?.found[title] = Set(results.compactMap {
                    if case .service(let name, _, _, _) = $0.endpoint { name } else { nil }
                })
            }
            browser.stateUpdateHandler = { [weak self] state in
                if case .waiting = state { self?.message = "Local Network may be off for this app. Check Settings." }
            }
            browser.start(queue: .main)
            browsers.append(browser)
        }
    }

    func stop() {
        browsers.forEach { $0.cancel() }
        browsers = []
    }
}

struct LocalNetworkPage: View {
    @State private var model = LocalNetworkModel()

    var body: some View {
        List {
            ForEach(model.found.keys.sorted(), id: \.self) { title in
                Section(title) {
                    let names = (model.found[title] ?? []).sorted()
                    if names.isEmpty { Text("None found").foregroundStyle(.secondary) }
                    ForEach(names, id: \.self) { Text($0) }
                }
            }
            if model.found.isEmpty { Text(model.message).foregroundStyle(.secondary) }
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }
}
