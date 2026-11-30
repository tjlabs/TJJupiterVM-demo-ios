# TJJupiterVMSDK
### Version 1.0.26

[![Version](https://img.shields.io/cocoapods/v/TJJupiterVMSDK.svg?style=flat)](https://cocoapods.org/pods/TJJupiterVMSDK)
[![License](https://img.shields.io/cocoapods/l/TJJupiterVMSDK.svg?style=flat)](https://cocoapods.org/pods/TJJupiterVMSDK)
[![Platform](https://img.shields.io/cocoapods/p/TJJupiterVMSDK.svg?style=flat)](https://cocoapods.org/pods/TJJupiterVMSDK)

TJJupiterVMSDK is an iOS SDK that provides a Jupiter-based indoor positioning engine together with a VM (WebView) UI.

It provides real-time indoor positioning results, VM screen initialization, ward entry events, parking location selection and focus, My Location button events, and vacant parking space status updates.

---

## ✨ Features

- 📍 Jupiter-based indoor positioning result delivery
- 🖥️ VM (WebView) screen integration
- 🅿️ Parking location save / select / focus / status display
- 🎯 My Location button tap event
- 💡 Ward entry event detection
- 🔄 Real-time positioning result stream

---

## 📦 Requirements

- iOS 16.0+
- Swift 5.0+
- Info.plist
    - Privacy - Motion Usage Description
    - Privacy - Bluetooth Peripheral Usage Description
    - Privacy - Bluetooth Always Usage Description
    - Privacy - Location When In Use Usage Description
    - Required device capabilities
        - item : Accelerometer
        - item : Gyroscope
        - item : Magnetometer
        - item : Bluetooth Low Energy
    - Required background modes
        - App communicates using CoreBluetooth
        - App registers for location updates

---

## 🚀 Installation

### CocoaPods

```ruby
pod 'TJJupiterVMSDK'
```

If you cannot find `TJJupiterVMSDK` in CocoaPods, add the default Specs source to your `Podfile`.

```ruby
source 'https://github.com/CocoaPods/Specs.git'
```

---

## 🏁 Guide

### 1. Import

```swift
import TJJupiterVMSDK
```

### 2. Server Configuration (Optional)

- Sets the service `region` and server `branch` (PROD / DEV) for **all** SDK components (Auth, Jupiter, VM).
- This is the single source of truth: `TJJupiterVMView.initialize` reads the same `region`/`branch`, so you only configure it here.
- If called, it **must** be called **before** `auth` and `initialize`.
- Default is `.SAUDI` region on the `.PROD` branch, so you can skip this step for that configuration.

```swift
TJJupiterVMAuth.shared.setServerConfig(region: .SAUDI, branch: .PROD)
```

### 3. Authentication

- Authentication is required before using the SDK.
- You must authenticate first using your issued `accessKey` and `secretAccessKey`.

```swift
TJJupiterVMAuth.shared.auth(
    accessKey: "YOUR_ACCESS_KEY",
    secretAccessKey: "YOUR_SECRET_ACCESS_KEY"
) { code, success in
    print("Auth:", code, success)
}
```

### 4. Create VM View

```swift
import UIKit
import TJJupiterVMSDK

final class ViewController: UIViewController {
    private let vmView = TJJupiterVMView(frame: .zero)

    override func viewDidLoad() {
        super.viewDidLoad()

        vmView.delegate = self
        vmView.initialize(
            userId: "USER_ID",
            sectorId: 20
        )
        vmView.configureFrame(to: view, sectorId: 20)
    }
}
```

To use multiple sectors, pass all sector IDs at initialization. Resources for every sector are loaded once; the sector to use is chosen in `configureFrame` / `startService`. If any sector fails to load, initialization fails.

```swift
vmView.initialize(
    userId: "USER_ID",
    sectorIds: [20, 21]
)
```

### 5. Remove VM View

```swift
import UIKit
import TJJupiterVMSDK

final class ViewController: UIViewController {
    private let vmView = TJJupiterVMView(frame: .zero)

    override func viewDidLoad() {
        super.viewDidLoad()

        vmView.delegate = self
        vmView.initialize(
            userId: "USER_ID",
            sectorId: 20
        )
        vmView.configureFrame(to: view, sectorId: 20)
    }

    func closeView() {
        vmView.closeFrame()
    }
}
```

### 6. Start Service

```swift
// `sectorId` is required and must be one of the sectors loaded at initialization
vmView.startService(sectorId: 20)
```

### 7. Stop Service

```swift
vmView.stopService { success, message in
    print("Stopped:", success, message)
}
```

### 8. Switch Sectors (Multi-sector)

- The map and positioning always use the same sector.
- `configureFrame(to:sectorId:)` and `startService(sectorId:)` both require a `sectorId`, even when a single sector was loaded.
- Whichever of the two succeeds first fixes the sector. The other must use the same sector:
    - `configureFrame` with a different or unloaded sector fails with `onWebViewSuccess(false, .INVALID_SECTOR)`.
    - `startService` with a different or unloaded sector fails with `onJupiterSuccess(false, .INVALID_SECTOR)`.
- To switch sectors, **stop the service and close the frame**, then configure and start with the new sector. No re-initialization is needed.

```swift
// Sector 20
vmView.configureFrame(to: view, sectorId: 20)
vmView.startService(sectorId: 20)

// Switch to sector 21
vmView.stopService { _, _ in }
vmView.closeFrame()
vmView.configureFrame(to: view, sectorId: 21)
vmView.startService(sectorId: 21)
```

### 9. Mocking Mode

- Jupiter positions with TJLABS BLE beacons, so no indoor result is produced outside the service area. Mocking mode replays predefined results instead.
- Call it after `initialize`. Specify the sector whose simulation data is used; it must be a sector loaded at initialization.
- Set it before `configureFrame` / `startService`. If a sector is already fixed by `configureFrame` / `startService` and differs from `sectorId`, `success` is false.
- `success` is also false when called before `initialize`, when the sector is not loaded, or when Jupiter fails to set up the mock data.
- While mocking mode is on, `configureFrame` and `startService` must be called with the mock sector's `sectorId`; another sector fails with `INVALID_SECTOR`.
- `.NONE` turns mocking mode off; `sectorId` is ignored.

```swift
vmView.setMockMode(mode: .VEHICLE_INDOOR_OUTDOOR, sectorId: 20) { success in
    print("Mock mode:", success)
}
```

---

## 📡 Delegate

```swift
extension ViewController: TJJupiterVMDelegate {

    func onInitSuccess(_ isSuccess: Bool, _ code: InitErrorCode?) {}

    func onJupiterSuccess(_ isSuccess: Bool, _ code: JupiterErrorCode?) {}

    func onJupiterResult(_ result: JupiterResult) {}

    func onWebViewSuccess(_ isSuccess: Bool, _ code: VMErrorCode?) {}

    func didWebViewRemoved() {}

    func isEnteringWardDetected(info: EnteringInfo) {}

    func isParkingLocationTapped(levelId: String, parkingLocationId: String) {}

    // Called when the user taps the My Location button on the map
    func isMyLocationTapped() {}
}
```

---

## 🚗 Parking Location

- Keys are your level identifiers (level_matches, e.g. `"B2"`), and parking location IDs are your matching IDs.
- Levels or IDs that do not match the sector in use are ignored.

### ParkingLocationInfo

```swift
public struct ParkingLocationInfo: Codable, Equatable {
    public let id: String     // parking location ID (matching ID)
    public let name: String   // vehicle number, e.g. "07도3687"
}
```

### Set Saved Parking Locations

- Use before `configureFrame` for the initial setup.

```swift
vmView.setSavedParkingLocations(
    parkingLocations: [
        "B2": [
            ParkingLocationInfo(id: "PARKING-A-101", name: "07도3687"),
            ParkingLocationInfo(id: "PARKING-A-102", name: "123나4567")
        ]
    ]
)
```

### Update Saved Parking Locations

- Use after `configureFrame` to update the map.

```swift
vmView.updateSavedParkingLocations(
    parkingLocations: [
        "B2": [
            ParkingLocationInfo(id: "PARKING-A-103", name: "07도3687")
        ]
    ]
)
```

### Focus Parking Location

- Centers and zooms the map on a parking location.
- Call it after the map is ready (`onWebViewSuccess(true, nil)`). Unknown levels or IDs are ignored.

```swift
vmView.focusParkingLocation(levelId: "B2", parkingLocationId: "PARKING-A-103")
```

### Set Parking Locations States

```swift
vmView.setParkingLocationStates(
    parkingLocationStates: [
        "B2": [
            "PARKING-A-101": .VACANT,
            "PARKING-A-102": .OCCUPIED
        ]
    ]
)
```

### Update Parking Location States

```swift
vmView.updateParkingLocationStates(
    parkingLocationStates: [
        "B2": [
            "PARKING-A-103": .VACANT
        ]
    ]
)
```

---

## 📚 Position Result

### JupiterResult

```swift
public struct JupiterResult: Codable {
    public var mobile_time: Int
    public var index: Int
    public var building_name: String
    public var level_name: String
    public var jupiter_pos: Position
    public var navi_pos: Position?
    public var remaining_distance: Int?   // meters to the destination (vehicle mode with a route only)
    public var llh: LLH?
    public var velocity: Float
    public var is_vehicle: Bool
    public var is_indoor: Bool
    public var validity_flag: Int
}
```

### Position

```swift
public struct Position: Codable {
    public var x: Float
    public var y: Float
    public var heading: Float
}
```

### LLH

```swift
public struct LLH: Codable {
    public var lat: Double
    public var lon: Double
    public var azimuth: Double
}
```

---

## 📚 Core Enums

### JupiterVMRegion

```swift
public enum JupiterVMRegion: String {
    case KOREA = "KOREA"
    case SAUDI = "SAUDI"
}
```

### ServerBranch

```swift
public enum ServerBranch {
    case DEV, PROD
}
```

### JupiterMockMode

```swift
public enum JupiterMockMode: String {
    case NONE = "NONE"
    case VEHICLE_INDOOR_OUTDOOR = "indoor_outdoor"
    case VEHICLE_OUTDOOR_PARKING = "outdoor_parking"
    case PEDESTRIAN_INDOOR_PARKING = "indoor_parking"
    case PEDESTRIAN_PARKING_INDOOR = "parking_indoor"
}
```

### InitErrorCode

```swift
public enum InitErrorCode: Int {
    case UNKNOWN = -1
    case NOT_AUTHORIZED = 0
    case INVALID_ID = 1
    case NETWORK_DISCONNECT = 2
    case LOGIN_FAIL = 3
    case LOAD_RESOURCE_FAIL = 4
}
```

### JupiterErrorCode

```swift
public enum JupiterErrorCode: Int {
    case UNKNOWN = -1
    case NOT_INITIALIZED = 0
    case DUPLICATED_SERVICE = 1
    case GENERATOR_FAIL = 2
    case INVALID_SECTOR = 3   // startService: sector not loaded, or different from the sector fixed by configureFrame
}
```

### VMErrorCode

```swift
public enum VMErrorCode: Int {
    case UNKNOWN = -1
    case NOT_INITIALIZED = 401
    case VM_VIEW_FAIL  = 402
    case INVALID_SECTOR = 403   // configureFrame: sector not loaded, or different from the sector fixed by startService
}
```

### ParkingLocationState

```swift
public enum ParkingLocationState: Int {
    case UNKNOWN = -1
    case VACANT = 0
    case OCCUPIED = 1
}
```

---

## 📌 Example

- For a more detailed example, please refer to the demo project at the link below.
- https://github.com/tjlabs/TJJupiterVM-demo-ios

---

## 📄 License

TJJupiterVMSDK is proprietary software provided by TJLabs under a separate commercial license agreement. Redistribution is not permitted except as agreed in writing.
