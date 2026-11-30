
import UIKit
import CoreBluetooth
import CoreLocation
import CoreMotion
import TJLabsJupiter
import TJJupiterVMSDK

class MainViewController: UIViewController, TJJupiterVMDelegate, CLLocationManagerDelegate, CBCentralManagerDelegate {
    private let enabledButtonColor = UIColor(hex: "#E47325")
    private let pressedButtonColor = UIColor(hex: "#C95D17")
    private let loadingButtonColor = UIColor(hex: "#A64E17")
    private let disabledButtonColor = UIColor(hex: "#D3D7DC")
    private let disabledTitleColor = UIColor(hex: "#7E8792")
    private let panelBorderColor = UIColor(hex: "#E7DED3")
    private let frameIdleBorderColor = UIColor(hex: "#D6DCE3")
    private let frameActiveBorderColor = UIColor(hex: "#E47325")
    // 단일 섹터: Sector ID 하나로 initialize/configureFrame/startService 를 수행한다.
    // 다중 섹터: Init Sectors 의 리소스를 한 번에 로드하고, configureFrame/startService 는 그중 Active Sector 로 수행한다.
    enum SectorMode {
        case single
        case multi
    }

    var sectorMode: SectorMode = .single

    // 모드별로 입력값 의미가 달라 캐시 키를 분리한다.
    private var sectorIdDefaultsKey: String {
        sectorMode == .single ? "cachedSectorId" : "cachedActiveSectorId"
    }
    private let defaultSectorId = 112
    private let initSectorIdsDefaultsKey = "cachedInitSectorIds"
    private let defaultInitSectorIds = [111, 112, 113]
    private let motionUsageKey = "NSMotionUsageDescription"
    private let locationWhenInUseUsageKey = "NSLocationWhenInUseUsageDescription"
    private let bluetoothUsageKey = "NSBluetoothAlwaysUsageDescription"
    private let bluetoothPeripheralUsageKey = "NSBluetoothPeripheralUsageDescription"

    private enum PermissionValidationIssue: Equatable {
        case missingPlistKeys([String])
        case motionDenied
        case motionRestricted
        case locationDenied
        case bluetoothDenied
    }

    private let locationManager = CLLocationManager()
    private let motionActivityManager = CMMotionActivityManager()
    private var bluetoothManager: CBCentralManager?
    private var hasRequiredPermissions = false
    private var hasInitializedMap = false
    private var isInitializingMap = false
    private var isFrameConfigured = false
    private var isConfiguringFrame = false
    private var isClosingFrame = false
    private var isServiceRunning = false
    private var isStoppingService = false
    private var isApplyingMockMode = false
    private var isRequestingMotionPermission = false
    private var lastPresentedPermissionIssue: PermissionValidationIssue?
    private var mockModeRequestID = 0
    private var selectedMockMode: JupiterMockMode = .NONE
    private let availableMockModes: [JupiterMockMode] = [
        .NONE,
        .VEHICLE_OUTDOOR_PARKING,
        .VEHICLE_INDOOR_OUTDOOR,
        .PEDESTRIAN_INDOOR_PARKING,
        .PEDESTRIAN_PARKING_INDOOR
    ]

    func onInitSuccess(_ isSuccess: Bool, _ code: TJJupiterVMSDK.InitErrorCode?) {
        if let start = initVMViewStartTime {
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            print(String(format: "(MainViewController) [TIMING] initVMView -> 종료, 경과: %.3f초", elapsed))
            initVMViewStartTime = nil
        }
        isInitializingMap = false
        print("(MainViewController) onInitSuccess isSuccess:\(isSuccess), code:\(code)")
        if isSuccess {
            hasInitializedMap = true
            setSavedParkingLocations()
            setParkingLocationStates()
        } else {
            hasInitializedMap = false
            isApplyingMockMode = false
            mockModeRequestID += 1
            selectedMockMode = .NONE
        }

        refreshMockModeMenu()
        refreshButtonAvailability()
    }
    
    func onJupiterSuccess(_ isSuccess: Bool, _ code: TJJupiterVMSDK.JupiterErrorCode?) {
        if !isSuccess {
            isServiceRunning = false
        }

        print("(MainViewController) onJupiterSuccess -> isSuccess: \(isSuccess), code: \(code)")
        refreshButtonAvailability()
    }
    
    func onJupiterResult(_ result: TJJupiterVMSDK.JupiterResult) {
        print("(MainViewController) onJupiterResult -> result: \(result)")
    }
    
    func onWebViewSuccess(_ isSuccess: Bool, _ code: TJJupiterVMSDK.VMErrorCode?) {
        // configureFrame 이 웹뷰 예열·부착을 마치면 이 콜백으로 결과가 전달된다.
        if let start = configureFrameStartTime {
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            print(String(format: "(MainViewController) [TIMING] configureFrame -> 종료, 경과: %.3f초", elapsed))
            configureFrameStartTime = nil
        }
        isConfiguringFrame = false
        isFrameConfigured = isSuccess

        print("(MainViewController) onWebViewSuccess -> isSuccess: \(isSuccess), code: \(code)")
        refreshButtonAvailability()
    }

    func didWebViewRemoved() {
        isClosingFrame = false
        isConfiguringFrame = false
        isFrameConfigured = false
        removeSelectVehicleView()
        removeSavedParkingListView()
        refreshButtonAvailability()
    }
    
    func isEnteringWardDetected(info: TJJupiterVMSDK.EnteringInfo) {
        // TODO
    }

    func isMyLocationTapped() {
        print("(MainViewController) isMyLocationTapped")
        showSavedParkingListView()
    }
    
    func isParkingLocationTapped(levelId: String, parkingLocationId: String) {
        self.showSelectVehicleView(levelId: levelId, parkingLocationId: parkingLocationId)
    }
    
    private let vmView = TJJupiterVMView()
    private var selectVehicleView: SelectVehicleView?
    private var savedParkingListView: SavedParkingListView?
    // 앱이 SDK 에 마지막으로 전달한 저장 주차 위치(층 ID -> 주차 정보). SDK 는 이 값을 돌려주지 않으므로 앱이 직접 보관한다.
    // set/updateSavedParkingLocations 는 전체를 교체하므로 마지막으로 전달한 값과 같게 유지한다.
    private var savedParkingLocations: [String: [ParkingLocationInfo]] = [:]

    private var isPanelExpanded = true
    private var frameTopExpandedConstraint: NSLayoutConstraint!
    private lazy var togglePanelButton: UIButton = {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "chevron.up"), for: .normal)
        button.tintColor = UIColor(hex: "#32404D")
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.addTarget(self, action: #selector(togglePanelTapped), for: .touchUpInside)
        return button
    }()

    // 토글 버튼 옆에 Sector ID 입력 행을 붙인다. 패널이 접혀도 항상 보이며 편집 가능하다.
    private lazy var togglePanelRowStackView: UIStackView = {
        let stackView = UIStackView(arrangedSubviews: [togglePanelButton, sectorIdRowStackView])
        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    // 패널 = [토글 행(항상 표시)] + [컨트롤 묶음(접힘 대상)]
    private let panelStackView: UIStackView = {
        let stackView = UIStackView()
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.distribution = .fill
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    // 각 단계 수행 시작 시각 (경과 시간 측정용)
    private var initVMViewStartTime: CFAbsoluteTime?
    private var configureFrameStartTime: CFAbsoluteTime?
    
    private let statusLabel: UILabel = {
        let label = UILabel()
        label.numberOfLines = 0
        label.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        label.textColor = UIColor(hex: "#32404D")
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let buttonPanelView: UIView = {
        let view = UIView()
        view.backgroundColor = UIColor(hex: "#FAF7F2")
        view.layer.cornerRadius = 18
        view.layer.borderWidth = 1
        view.layer.borderColor = UIColor(hex: "#E7DED3").cgColor
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let frameContainerView: UIView = {
        let view = UIView()
        view.backgroundColor = UIColor(hex: "#F4F6F8")
        view.layer.cornerRadius = 22
        view.layer.borderWidth = 2
        view.layer.borderColor = UIColor(hex: "#D6DCE3").cgColor
        view.clipsToBounds = true
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()
    
    private let framePlaceholderLabel: UILabel = {
        let label = UILabel()
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        label.textColor = UIColor(hex: "#6B7680")
        label.text = "VM Frame Host\nconfigureFrame 버튼으로 연결"
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }()

    private let sectorIdTextField: UITextField = {
        let textField = UITextField()
        textField.borderStyle = .roundedRect
        textField.keyboardType = .numberPad
        textField.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        textField.textColor = UIColor(hex: "#32404D")
        textField.placeholder = "Sector ID"
        textField.clearButtonMode = .whileEditing
        textField.translatesAutoresizingMaskIntoConstraints = false
        return textField
    }()

    // 다중 섹터 모드에서 initialize 로 로드할 섹터 목록 (쉼표 구분).
    private let initSectorIdsTextField: UITextField = {
        let textField = UITextField()
        textField.borderStyle = .roundedRect
        textField.keyboardType = .numbersAndPunctuation
        textField.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        textField.textColor = UIColor(hex: "#32404D")
        textField.placeholder = "111,112,113"
        textField.clearButtonMode = .whileEditing
        textField.translatesAutoresizingMaskIntoConstraints = false
        return textField
    }()

    private lazy var initSectorIdsRowStackView: UIStackView = {
        let label = UILabel()
        label.text = "Init Sectors"
        label.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        label.textColor = UIColor(hex: "#32404D")
        label.setContentHuggingPriority(.required, for: .horizontal)

        let stackView = UIStackView(arrangedSubviews: [label, initSectorIdsTextField])
        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.distribution = .fill
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    private lazy var sectorIdRowStackView: UIStackView = {
        let label = UILabel()
        label.text = sectorMode == .single ? "Sector ID" : "Active Sector"
        label.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        label.textColor = UIColor(hex: "#32404D")
        label.setContentHuggingPriority(.required, for: .horizontal)

        let stackView = UIStackView(arrangedSubviews: [label, sectorIdTextField])
        stackView.axis = .horizontal
        stackView.alignment = .center
        stackView.distribution = .fill
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    private lazy var initializeButton = makeActionButton(title: "initialize")
    private lazy var mockModeButton = makeMockModeButton()
    private lazy var configureFrameButton = makeActionButton(title: "configureFrame")
    private lazy var closeFrameButton = makeActionButton(title: "closeFrame")
    private lazy var startServiceButton = makeActionButton(title: "startService")
    private lazy var stopServiceButton = makeActionButton(title: "stopService")

    private let frameControlStackView: UIStackView = {
        let stackView = UIStackView()
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.distribution = .fillEqually
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    private let serviceControlStackView: UIStackView = {
        let stackView = UIStackView()
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.distribution = .fillEqually
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    private let groupedControlStackView: UIStackView = {
        let stackView = UIStackView()
        stackView.axis = .horizontal
        stackView.alignment = .fill
        stackView.distribution = .fillEqually
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()

    private let buttonStackView: UIStackView = {
        let stackView = UIStackView()
        stackView.axis = .vertical
        stackView.alignment = .fill
        stackView.distribution = .fill
        stackView.spacing = 8
        stackView.translatesAutoresizingMaskIntoConstraints = false
        return stackView
    }()
    
    @objc private func initializeTapped() {
        isInitializingMap = true
        refreshButtonAvailability()
        initVMView()
    }
    
    @objc private func configureFrameTapped() {
        isConfiguringFrame = true
        refreshButtonAvailability()
        configureVMView()
    }
    
    @objc private func closeFrameTapped() {
        isClosingFrame = true
        refreshButtonAvailability()
        closeVMView()
    }
    
    @objc private func startServiceTapped() {
        isServiceRunning = true
        refreshButtonAvailability()
        startService()
    }

    @objc private func stopServiceTapped() {
        isStoppingService = true
        refreshButtonAvailability()
        stopService()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        // configureFrame 을 initialize 이전에 호출하는 오류 시나리오에서도
        // onWebViewSuccess(false) 콜백을 받을 수 있도록 delegate 를 미리 연결한다.
        vmView.delegate = self
        setupLayout()
        configurePermissionManagers()
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(handleAppWillEnterForeground),
                                               name: UIApplication.willEnterForegroundNotification,
                                               object: nil)
        evaluateLaunchRequirements()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    private func setupLayout() {
        view.backgroundColor = .systemBackground
        title = sectorMode == .single ? "단일 섹터" : "다중 섹터"

        view.addSubview(statusLabel)
        view.addSubview(buttonPanelView)
        view.addSubview(frameContainerView)

        buttonPanelView.addSubview(panelStackView)
        frameContainerView.addSubview(framePlaceholderLabel)

        panelStackView.addArrangedSubview(togglePanelRowStackView)
        panelStackView.addArrangedSubview(buttonStackView)

        if sectorMode == .multi {
            buttonStackView.addArrangedSubview(initSectorIdsRowStackView)
            initSectorIdsRowStackView.heightAnchor.constraint(equalToConstant: 42).isActive = true
        }
        buttonStackView.addArrangedSubview(initializeButton)
        buttonStackView.addArrangedSubview(mockModeButton)
        buttonStackView.addArrangedSubview(groupedControlStackView)

        frameControlStackView.addArrangedSubview(configureFrameButton)
        frameControlStackView.addArrangedSubview(closeFrameButton)

        serviceControlStackView.addArrangedSubview(startServiceButton)
        serviceControlStackView.addArrangedSubview(stopServiceButton)

        groupedControlStackView.addArrangedSubview(frameControlStackView)
        groupedControlStackView.addArrangedSubview(serviceControlStackView)

        frameTopExpandedConstraint = frameContainerView.topAnchor.constraint(equalTo: buttonPanelView.bottomAnchor, constant: 14)

        NSLayoutConstraint.activate([
            statusLabel.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),

            buttonPanelView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 14),
            buttonPanelView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            buttonPanelView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),

            panelStackView.topAnchor.constraint(equalTo: buttonPanelView.topAnchor, constant: 12),
            panelStackView.bottomAnchor.constraint(equalTo: buttonPanelView.bottomAnchor, constant: -12),
            panelStackView.leadingAnchor.constraint(equalTo: buttonPanelView.leadingAnchor, constant: 12),
            panelStackView.trailingAnchor.constraint(equalTo: buttonPanelView.trailingAnchor, constant: -12),

            frameTopExpandedConstraint,
            frameContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            frameContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
            frameContainerView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),

            framePlaceholderLabel.centerXAnchor.constraint(equalTo: frameContainerView.centerXAnchor),
            framePlaceholderLabel.centerYAnchor.constraint(equalTo: frameContainerView.centerYAnchor),
            framePlaceholderLabel.leadingAnchor.constraint(greaterThanOrEqualTo: frameContainerView.leadingAnchor, constant: 24),
            framePlaceholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: frameContainerView.trailingAnchor, constant: -24),

            togglePanelButton.heightAnchor.constraint(equalToConstant: 32),
            sectorIdRowStackView.heightAnchor.constraint(equalToConstant: 42),
            initializeButton.heightAnchor.constraint(equalToConstant: 42),
            mockModeButton.heightAnchor.constraint(equalToConstant: 42),
            configureFrameButton.heightAnchor.constraint(equalToConstant: 42),
            closeFrameButton.heightAnchor.constraint(equalToConstant: 42),
            startServiceButton.heightAnchor.constraint(equalToConstant: 42),
            stopServiceButton.heightAnchor.constraint(equalToConstant: 42),
            groupedControlStackView.heightAnchor.constraint(equalToConstant: 92)
        ])

        let dismissKeyboardTap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        dismissKeyboardTap.cancelsTouchesInView = false
        view.addGestureRecognizer(dismissKeyboardTap)

        sectorIdTextField.text = String(cachedSectorId())
        initSectorIdsTextField.text = formatSectorIds(cachedInitSectorIds())

        bindButtonActions()
        refreshButtonAvailability()
    }

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func togglePanelTapped() {
        isPanelExpanded.toggle()

        view.endEditing(true)
        togglePanelButton.setImage(UIImage(systemName: isPanelExpanded ? "chevron.up" : "chevron.down"), for: .normal)

        // 토글 행은 항상 남겨두고 컨트롤 묶음(buttonStackView)만 접는다.
        // 패널 높이가 줄면서 아래 실내지도가 그만큼 위로 확장된다.
        UIView.animate(withDuration: 0.25) {
            self.buttonStackView.isHidden = !self.isPanelExpanded
            self.buttonStackView.alpha = self.isPanelExpanded ? 1.0 : 0.0
            self.view.layoutIfNeeded()
        }
    }

    private func makeActionButton(title: String) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(.white, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .bold)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.8
        button.backgroundColor = enabledButtonColor
        button.layer.cornerRadius = 12
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.clear.cgColor
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.16
        button.layer.shadowOffset = CGSize(width: 0, height: 8)
        button.layer.shadowRadius = 16
        button.isEnabled = false
        return button
    }

    private func makeMockModeButton() -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = disabledButtonColor
        configuration.baseForegroundColor = disabledTitleColor
        configuration.cornerStyle = .medium
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 9, leading: 14, bottom: 9, trailing: 14)
        configuration.image = UIImage(systemName: "chevron.down")
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 8

        let button = UIButton(type: .system)
        button.configuration = configuration
        button.showsMenuAsPrimaryAction = true
        button.layer.cornerRadius = 12
        button.layer.borderWidth = 1
        button.layer.borderColor = panelBorderColor.cgColor
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.16
        button.layer.shadowOffset = CGSize(width: 0, height: 8)
        button.layer.shadowRadius = 16
        button.isEnabled = false
        button.configurationUpdateHandler = { [weak self] actionButton in
            guard let self, var updatedConfiguration = actionButton.configuration else { return }

            let isActive = actionButton.isEnabled || self.isApplyingMockMode
            updatedConfiguration.title = self.isApplyingMockMode
                ? "Mock Mode..."
                : "Mock Mode: \(self.displayName(for: self.selectedMockMode))"
            updatedConfiguration.baseBackgroundColor = isActive ? self.enabledButtonColor : self.disabledButtonColor
            updatedConfiguration.baseForegroundColor = isActive ? .white : self.disabledTitleColor
            updatedConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = UIFont.systemFont(ofSize: 17, weight: .bold)
                return outgoing
            }

            actionButton.configuration = updatedConfiguration
            actionButton.alpha = isActive ? 1.0 : 0.72
            actionButton.layer.shadowOpacity = isActive ? 0.16 : 0.0
            actionButton.layer.borderColor = (isActive ? self.enabledButtonColor : self.panelBorderColor).cgColor
        }
        return button
    }

    private func bindButtonActions() {
        initializeButton.addTarget(self, action: #selector(initializeTapped), for: .touchUpInside)
        configureFrameButton.addTarget(self, action: #selector(configureFrameTapped), for: .touchUpInside)
        closeFrameButton.addTarget(self, action: #selector(closeFrameTapped), for: .touchUpInside)
        startServiceButton.addTarget(self, action: #selector(startServiceTapped), for: .touchUpInside)
        stopServiceButton.addTarget(self, action: #selector(stopServiceTapped), for: .touchUpInside)
        refreshMockModeMenu()

        [
            initializeButton,
            configureFrameButton,
            closeFrameButton,
            startServiceButton,
            stopServiceButton
        ].forEach { button in
            button.addTarget(self, action: #selector(handleButtonPressDown(_:)), for: [.touchDown, .touchDragEnter])
            button.addTarget(self, action: #selector(handleButtonPressUp(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        }
    }

    private func updateActionButton(_ button: UIButton, title: String, isEnabled: Bool, isLoading: Bool = false) {
        button.isEnabled = isEnabled
        button.setTitle(isLoading ? "\(title)..." : title, for: .normal)
        button.backgroundColor = isLoading ? loadingButtonColor : (isEnabled ? enabledButtonColor : disabledButtonColor)
        button.setTitleColor(isEnabled || isLoading ? .white : disabledTitleColor, for: .normal)
        button.transform = .identity
        button.alpha = isEnabled || isLoading ? 1.0 : 0.72
        button.layer.shadowOpacity = isEnabled || isLoading ? 0.16 : 0.0
        button.layer.borderColor = (isEnabled || isLoading ? enabledButtonColor : panelBorderColor).cgColor
    }

    @objc private func handleButtonPressDown(_ sender: UIButton) {
        guard sender.isEnabled else { return }

        UIView.animate(withDuration: 0.12,
                       delay: 0,
                       options: [.beginFromCurrentState, .curveEaseOut]) {
            sender.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
            sender.backgroundColor = self.pressedButtonColor
        }
    }

    @objc private func handleButtonPressUp(_ sender: UIButton) {
        let targetColor: UIColor
        if sender === initializeButton && isInitializingMap {
            targetColor = loadingButtonColor
        } else if sender === configureFrameButton && isConfiguringFrame {
            targetColor = loadingButtonColor
        } else if sender === closeFrameButton && isClosingFrame {
            targetColor = loadingButtonColor
        } else if sender === stopServiceButton && isStoppingService {
            targetColor = loadingButtonColor
        } else {
            targetColor = sender.isEnabled ? enabledButtonColor : disabledButtonColor
        }

        UIView.animate(withDuration: 0.18,
                       delay: 0,
                       usingSpringWithDamping: 0.72,
                       initialSpringVelocity: 0.5,
                       options: [.beginFromCurrentState, .curveEaseOut]) {
            sender.transform = .identity
            sender.backgroundColor = targetColor
        }
    }

    private func configurePermissionManagers() {
        locationManager.delegate = self
    }

    private func logPermissionSnapshot(context: String) {
        let motionAvailable = CMMotionActivityManager.isActivityAvailable()
        let motionStatus = describeMotionAuthorizationStatus(CMMotionActivityManager.authorizationStatus())
        let locationStatus = describeLocationAuthorizationStatus(locationManager.authorizationStatus)
        let bluetoothAuthorization = describeBluetoothAuthorizationStatus(CBCentralManager.authorization)
        let bluetoothState = bluetoothManager.map { describeBluetoothManagerState($0.state) } ?? "uninitialized"

        print("""
        [Permissions][\(context)] \
        motionAvailable=\(motionAvailable) \
        motionStatus=\(motionStatus) \
        locationStatus=\(locationStatus) \
        bluetoothAuthorization=\(bluetoothAuthorization) \
        bluetoothState=\(bluetoothState) \
        hasRequiredPermissions=\(hasRequiredPermissions) \
        isRequestingMotionPermission=\(isRequestingMotionPermission)
        """)
    }

    private func describeMotionAuthorizationStatus(_ status: CMAuthorizationStatus) -> String {
        switch status {
        case .authorized:
            return "authorized"
        case .notDetermined:
            return "notDetermined"
        case .restricted:
            return "restricted"
        case .denied:
            return "denied"
        @unknown default:
            return "unknown(\(status.rawValue))"
        }
    }

    private func describeLocationAuthorizationStatus(_ status: CLAuthorizationStatus) -> String {
        switch status {
        case .authorizedAlways:
            return "authorizedAlways"
        case .authorizedWhenInUse:
            return "authorizedWhenInUse"
        case .notDetermined:
            return "notDetermined"
        case .restricted:
            return "restricted"
        case .denied:
            return "denied"
        @unknown default:
            return "unknown"
        }
    }

    private func describeBluetoothAuthorizationStatus(_ status: CBManagerAuthorization) -> String {
        switch status {
        case .allowedAlways:
            return "allowedAlways"
        case .notDetermined:
            return "notDetermined"
        case .restricted:
            return "restricted"
        case .denied:
            return "denied"
        @unknown default:
            return "unknown"
        }
    }

    private func describeBluetoothManagerState(_ state: CBManagerState) -> String {
        switch state {
        case .unknown:
            return "unknown"
        case .resetting:
            return "resetting"
        case .unsupported:
            return "unsupported"
        case .unauthorized:
            return "unauthorized"
        case .poweredOff:
            return "poweredOff"
        case .poweredOn:
            return "poweredOn"
        @unknown default:
            return "unknown"
        }
    }

    @objc private func handleAppWillEnterForeground() {
        evaluateLaunchRequirements()
    }

    private func evaluateLaunchRequirements() {
        logPermissionSnapshot(context: "evaluateLaunchRequirements:start")

        let missingKeys = missingRequiredUsageDescriptionKeys()
        if !missingKeys.isEmpty {
            hasRequiredPermissions = false
            refreshButtonAvailability()
            print("[Permissions][evaluateLaunchRequirements] missingPlistKeys=\(missingKeys)")
            presentPermissionIssueIfNeeded(.missingPlistKeys(missingKeys))
            return
        }

        let permissionState = evaluatePermissions()
        hasRequiredPermissions = permissionState.allGranted
        refreshButtonAvailability()
        print("[Permissions][evaluateLaunchRequirements] allGranted=\(permissionState.allGranted) isPending=\(permissionState.isPending) issue=\(String(describing: permissionState.issue))")
        logPermissionSnapshot(context: "evaluateLaunchRequirements:afterEvaluation")

        if let issue = permissionState.issue {
            presentPermissionIssueIfNeeded(issue)
            return
        }

        if permissionState.isPending {
            return
        }

        lastPresentedPermissionIssue = nil
    }

    private func refreshButtonAvailability() {
        // 인증은 이전 화면(ButtonSetViewController)에서 완료된 상태로 진입한다.
        let isReadyAfterInitialize = hasRequiredPermissions
            && hasInitializedMap
        // TEMP: init 없이 auth만으로 아래 버튼들을 활성화하기 위한 임시 조건.
        // 원복 시 configureFrame/closeFrame/startService/stopService 게이트를
        // 다시 isReadyAfterInitialize 로 되돌리면 됩니다.
        let isReadyAfterAuth = hasRequiredPermissions
        // 반복 테스트할 수 있도록, 초기화 성공 이후에도 (초기화 진행 중이 아니라면)
        // initialize 를 다시 호출할 수 있게 한다. 다중 섹터 모드의 섹터 전환은 재초기화 없이 Active Sector 만 바꾸면 된다.
        let canInit = hasRequiredPermissions
            && !isInitializingMap
        // configureFrame 은 웹뷰 예열(initializeWebView)과 컨테이너 부착(attachView)을
        // 한 번에 수행한다. 로드가 끝나면 onWebViewSuccess 로 완료가 전달된다.
        let canConfigureFrame = isReadyAfterAuth
            && !isFrameConfigured
            && !isConfiguringFrame
            && !isClosingFrame
        let canCloseFrame = isReadyAfterAuth
            && isFrameConfigured
            && !isConfiguringFrame
            && !isClosingFrame
        let canSelectMockMode = isReadyAfterInitialize
            && !isApplyingMockMode
        let canStartService = isReadyAfterAuth
            && !isServiceRunning
            && !isStoppingService
            && !isApplyingMockMode
        let canStopService = isReadyAfterAuth
            && isServiceRunning
            && !isStoppingService

        updateActionButton(initializeButton, title: "initialize", isEnabled: canInit, isLoading: isInitializingMap)
        mockModeButton.isEnabled = canSelectMockMode
        mockModeButton.setNeedsUpdateConfiguration()
        updateActionButton(configureFrameButton, title: "configureFrame", isEnabled: canConfigureFrame, isLoading: isConfiguringFrame)
        updateActionButton(closeFrameButton, title: "closeFrame", isEnabled: canCloseFrame, isLoading: isClosingFrame)
        updateActionButton(startServiceButton, title: "startService", isEnabled: canStartService)
        updateActionButton(stopServiceButton, title: "stopService", isEnabled: canStopService, isLoading: isStoppingService)
        updateStatusDisplay()
    }

    private func updateStatusDisplay() {
        let permissionText = hasRequiredPermissions ? "권한 준비됨" : "권한 대기"
        let modeText = sectorMode == .single ? "단일 섹터" : "다중 섹터"

        let initializeText = isInitializingMap ? "초기화 중" : (hasInitializedMap ? "초기화 완료" : "초기화 전")
        let frameText: String
        if isClosingFrame {
            frameText = "프레임 해제 중"
        } else if isConfiguringFrame {
            frameText = "프레임 연결 중"
        } else if isFrameConfigured {
            frameText = "프레임 연결됨"
        } else {
            frameText = "프레임 미연결"
        }

        let serviceText: String
        if isStoppingService {
            serviceText = "서비스 중지 중"
        } else if isServiceRunning {
            serviceText = "서비스 실행 중"
        } else {
            serviceText = "서비스 중지됨"
        }

        let mockModeText = isApplyingMockMode
            ? "Mock Mode 적용 중"
            : "Mock Mode: \(displayName(for: selectedMockMode))"

        statusLabel.text = "\(permissionText)  |  \(modeText)\n\(initializeText)  |  \(mockModeText)\n\(frameText)  |  \(serviceText)"
        frameContainerView.layer.borderColor = (isFrameConfigured || isConfiguringFrame ? frameActiveBorderColor : frameIdleBorderColor).cgColor
        framePlaceholderLabel.isHidden = isFrameConfigured || isConfiguringFrame
    }

    private func missingRequiredUsageDescriptionKeys() -> [String] {
        var missingKeys: [String] = []

        if requiresMotionPermission,
           infoDictionaryString(forKey: motionUsageKey) == nil {
            missingKeys.append(motionUsageKey)
        }

        if requiresLocationPermission {
            if infoDictionaryString(forKey: locationWhenInUseUsageKey) == nil {
                missingKeys.append(locationWhenInUseUsageKey)
            }
        }

        if requiresBluetoothPermission {
            if infoDictionaryString(forKey: bluetoothUsageKey) == nil {
                missingKeys.append(bluetoothUsageKey)
            }

            if infoDictionaryString(forKey: bluetoothPeripheralUsageKey) == nil {
                missingKeys.append(bluetoothPeripheralUsageKey)
            }
        }

        return missingKeys
    }

    private var requiresMotionPermission: Bool {
        true
    }

    private var requiresLocationPermission: Bool {
        true
    }

    private var requiresBluetoothPermission: Bool {
        true
    }

    private func infoDictionaryString(forKey key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            return nil
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func evaluatePermissions() -> (allGranted: Bool, isPending: Bool, issue: PermissionValidationIssue?) {
        let motionPermission = evaluateMotionPermission()
        if case .denied = motionPermission {
            let issue: PermissionValidationIssue
            switch CMMotionActivityManager.authorizationStatus() {
            case .restricted:
                issue = .motionRestricted
            case .denied:
                issue = .motionDenied
            case .authorized, .notDetermined:
                issue = .motionDenied
            @unknown default:
                issue = .motionDenied
            }
            return (false, false, issue)
        }

        if motionPermission == .pending {
            return (false, true, nil)
        }

        let locationPermission = evaluateLocationPermission()
        if case .denied = locationPermission {
            return (false, false, .locationDenied)
        }

        if locationPermission == .pending {
            return (false, true, nil)
        }

        let bluetoothPermission = evaluateBluetoothPermission()
        if case .denied = bluetoothPermission {
            return (false, false, .bluetoothDenied)
        }

        let allGranted = motionPermission == .granted
            && locationPermission == .granted
            && bluetoothPermission == .granted
        let isPending = bluetoothPermission == .pending
        return (allGranted, isPending, nil)
    }

    private enum PermissionState: Equatable {
        case granted
        case pending
        case denied
    }

    private func evaluateMotionPermission() -> PermissionState {
        guard requiresMotionPermission else { return .granted }

        guard CMMotionActivityManager.isActivityAvailable() else {
            return .granted
        }

        switch CMMotionActivityManager.authorizationStatus() {
        case .authorized:
            return .granted
        case .notDetermined:
            requestMotionPermissionIfNeeded()
            return .pending
        case .restricted, .denied:
            return .denied
        @unknown default:
            return .pending
        }
    }

    private func evaluateLocationPermission() -> PermissionState {
        guard requiresLocationPermission else { return .granted }

        let authorizationStatus = locationManager.authorizationStatus
        switch authorizationStatus {
        case .authorizedAlways:
            return .granted
        case .authorizedWhenInUse:
            return .granted
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
            return .pending
        case .restricted, .denied:
            return .denied
        @unknown default:
            return .pending
        }
    }

    private func evaluateBluetoothPermission() -> PermissionState {
        guard requiresBluetoothPermission else { return .granted }

        if bluetoothManager == nil {
            bluetoothManager = CBCentralManager(delegate: self,
                                                queue: .main,
                                                options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }

        switch CBCentralManager.authorization {
        case .allowedAlways:
            return .granted
        case .notDetermined:
            return .pending
        case .restricted, .denied:
            return .denied
        @unknown default:
            return .pending
        }
    }

    private func requestMotionPermissionIfNeeded() {
        guard !isRequestingMotionPermission else { return }
        guard CMMotionActivityManager.isActivityAvailable() else { return }

        isRequestingMotionPermission = true
        logPermissionSnapshot(context: "requestMotionPermissionIfNeeded:beforeQuery")

        let now = Date()
        let startDate = now.addingTimeInterval(-60)

        motionActivityManager.queryActivityStarting(from: startDate, to: now, to: .main) { [weak self] _, _ in
            guard let self else { return }
            self.isRequestingMotionPermission = false
            self.logPermissionSnapshot(context: "requestMotionPermissionIfNeeded:completion")
            self.evaluateLaunchRequirements()
        }
    }

    private func presentPermissionIssueIfNeeded(_ issue: PermissionValidationIssue) {
        guard presentedViewController == nil else { return }
        guard issue != lastPresentedPermissionIssue else { return }

        lastPresentedPermissionIssue = issue

        let title: String
        let message: String

        switch issue {
        case .missingPlistKeys(let keys):
            title = "권한 설정 필요"
            message = "Info.plist에 필요한 권한 설명이 없습니다.\n\(keys.joined(separator: "\n"))"
        case .motionDenied:
            title = "모션 권한 필요"
            message = "실내지도 기능을 사용하려면 모션 및 피트니스 권한을 허용해야 합니다. 설정에서 권한을 허용해 주세요."
        case .motionRestricted:
            title = "모션 사용 제한됨"
            message = "이 기기에서는 모션 및 피트니스 접근이 제한되어 있습니다. 앱 설정에서 켜는 문제가 아니라 기기의 개인정보 보호 설정, 스크린 타임 제한, 또는 관리 정책(MDM) 때문에 막힌 상태일 수 있습니다."
        case .locationDenied:
            title = "위치 권한 필요"
            message = "실내지도 기능을 사용하려면 위치 권한을 허용해야 합니다. 설정에서 위치 권한을 허용해 주세요."
        case .bluetoothDenied:
            title = "블루투스 권한 필요"
            message = "실내지도 기능을 사용하려면 블루투스 권한을 허용해야 합니다. 설정에서 블루투스 권한을 허용해 주세요."
        }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "확인", style: .default))

        switch issue {
        case .motionDenied, .locationDenied, .bluetoothDenied:
            alert.addAction(UIAlertAction(title: "설정으로 이동", style: .default) { _ in
                self.openAppSettings()
            })
        case .missingPlistKeys, .motionRestricted:
            break
        }

        present(alert, animated: true)
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        logPermissionSnapshot(context: "locationManagerDidChangeAuthorization")
        evaluateLaunchRequirements()
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        logPermissionSnapshot(context: "centralManagerDidUpdateState")
        evaluateLaunchRequirements()
    }
    
    func initVMView() {
        initVMViewStartTime = CFAbsoluteTimeGetCurrent()
        switch sectorMode {
        case .single:
            let sectorId = resolvedSectorId()
            print("(MainViewController) [TIMING] initVMView -> 시작, sectorId: \(sectorId)")
            vmView.initialize(userId: "vm-test", sectorId: sectorId)
        case .multi:
            let sectorIds = resolvedInitSectorIds()
            print("(MainViewController) [TIMING] initVMView -> 시작, sectorIds: \(sectorIds)")
            vmView.initialize(userId: "vm-test", sectorIds: sectorIds)
        }
    }

    private func resolvedInitSectorIds() -> [Int] {
        let parsed = parseSectorIds(initSectorIdsTextField.text ?? "")
        let sectorIds = parsed.isEmpty ? cachedInitSectorIds() : parsed
        UserDefaults.standard.set(sectorIds, forKey: initSectorIdsDefaultsKey)
        initSectorIdsTextField.text = formatSectorIds(sectorIds)
        return sectorIds
    }

    private func cachedInitSectorIds() -> [Int] {
        let cached = UserDefaults.standard.array(forKey: initSectorIdsDefaultsKey) as? [Int] ?? []
        return cached.isEmpty ? defaultInitSectorIds : cached
    }

    // "111, 112,113" -> [111, 112, 113] (숫자가 아닌 값은 무시, 중복 제거, 입력 순서 유지)
    private func parseSectorIds(_ text: String) -> [Int] {
        var seen = Set<Int>()
        return text
            .split(separator: ",")
            .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            .filter { seen.insert($0).inserted }
    }

    private func formatSectorIds(_ sectorIds: [Int]) -> String {
        sectorIds.map(String.init).joined(separator: ",")
    }

    private func resolvedSectorId() -> Int {
        let text = sectorIdTextField.text?.trimmingCharacters(in: .whitespaces) ?? ""
        let sectorId = Int(text) ?? cachedSectorId()
        cacheSectorId(sectorId)
        return sectorId
    }

    private func cachedSectorId() -> Int {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: sectorIdDefaultsKey) != nil else { return defaultSectorId }
        return defaults.integer(forKey: sectorIdDefaultsKey)
    }

    private func cacheSectorId(_ sectorId: Int) {
        UserDefaults.standard.set(sectorId, forKey: sectorIdDefaultsKey)
    }

    func configureVMView() {
        configureFrameStartTime = CFAbsoluteTimeGetCurrent()
        let sectorId = resolvedSectorId()
        print("(MainViewController) [TIMING] configureFrame -> 시작, sectorId: \(sectorId)")
        // configureFrame 은 웹뷰 예열(initializeWebView)과 컨테이너 부착(attachView)을
        // 한 번에 수행한다. 웹뷰 로드가 끝나면 onWebViewSuccess 로 완료가 전달된다.
        vmView.configureFrame(to: self.frameContainerView, sectorId: sectorId)
    }

    func closeVMView() {
        vmView.closeFrame()
    }
    
    func startService() {
        let sectorId = resolvedSectorId()
        print("(MainViewController) startService -> sectorId: \(sectorId)")
        vmView.startService(sectorId: sectorId)
    }

    func stopService() {
        vmView.stopService { [weak self] isSuccess, message in
            guard let self else { return }

            self.isStoppingService = false
            if isSuccess {
                self.isServiceRunning = false
            }

            print("(MainViewController) stopService -> isSuccess: \(isSuccess), message: \(message)")
            self.refreshButtonAvailability()
        }
    }

    private func refreshMockModeMenu() {
        let actions = availableMockModes.map { mode in
            UIAction(
                title: displayName(for: mode),
                state: selectedMockMode == mode ? .on : .off
            ) { [weak self] _ in
                self?.applyMockMode(mode)
            }
        }

        mockModeButton.menu = UIMenu(title: "", children: actions)
        mockModeButton.setNeedsUpdateConfiguration()
    }

    private func applyMockMode(_ mode: JupiterMockMode) {
        guard hasRequiredPermissions,
              hasInitializedMap else {
            return
        }

        isApplyingMockMode = true
        mockModeRequestID += 1
        let requestID = mockModeRequestID
        refreshButtonAvailability()

        vmView.setMockMode(mode: mode, sectorId: resolvedSectorId()) { [weak self] isSuccess in
            DispatchQueue.main.async {
                guard let self, self.mockModeRequestID == requestID else { return }

                self.isApplyingMockMode = false
                if isSuccess {
                    self.selectedMockMode = mode
                }

                print("(MainViewController) setMockMode -> isSuccess: \(isSuccess), mode: \(mode.rawValue)")
                self.refreshMockModeMenu()
                self.refreshButtonAvailability()
            }
        }
    }

    private func displayName(for mode: JupiterMockMode) -> String {
        switch mode {
        case .NONE:
            return "None"
        case .VEHICLE_OUTDOOR_PARKING:
            return "Vehicle Outdoor Start"
        case .VEHICLE_INDOOR_OUTDOOR:
            return "Vehicle Indoor Start"
        case .PEDESTRIAN_INDOOR_PARKING:
            return "Pedestrian Indoor Start"
        case .PEDESTRIAN_PARKING_INDOOR:
            return "Pedestrian POI Start"
        @unknown default:
            return mode.rawValue
        }
    }
    
    func setSavedParkingLocations() {
        let levelId = "2"
        // name 은 차량 번호. 데모용 고정 값.
        let infoList = [
            ParkingLocationInfo(id: "2022", name: "07도3687"),
            ParkingLocationInfo(id: "2129", name: "1234ATH")
        ]
        print("(MainViewController) setSavedParkingLocations -> levelId: \(levelId), infoList: \(infoList)")
        savedParkingLocations = [levelId: infoList]
        vmView.setSavedParkingLocations(parkingLocations: savedParkingLocations)
    }
    
    func setParkingLocationStates() {
        let levelId = "2"
        let idList = ["2170", "2171", "2172", "2046", "2047", "2048", "2110", "2111", "2112"]
        var states = [String: ParkingLocationState]()
        for id in idList {
            states[id] = .OCCUPIED
        }
        vmView.setParkingLocationStates(parkingLocationStates: [levelId: states])
    }
        
    func showSelectVehicleView(levelId: String, parkingLocationId: String) {
        removeSelectVehicleView()

        let selectVehicleView = SelectVehicleView(levelId: levelId, parkingLocationId: parkingLocationId)
        selectVehicleView.translatesAutoresizingMaskIntoConstraints = false

        selectVehicleView.onTapOK = { [weak self] in
            print("(MainViewController) SelectVehicleView OK tapped")
            // 데모: 선택한 주차면에 차량 번호를 저장하고 그 주차면으로 지도를 포커스한다.
            let saved = [levelId: [ParkingLocationInfo(id: parkingLocationId, name: "07도3687")]]
            self?.savedParkingLocations = saved
            self?.vmView.updateSavedParkingLocations(parkingLocations: saved)
            self?.vmView.focusParkingLocation(levelId: levelId, parkingLocationId: parkingLocationId)
            self?.selectVehicleView?.removeFromSuperview()
            self?.selectVehicleView = nil
        }

        selectVehicleView.onTapClose = { [weak self] in
            print("(MainViewController) SelectVehicleView closed")
            self?.selectVehicleView?.removeFromSuperview()
            self?.selectVehicleView = nil
        }

        view.addSubview(selectVehicleView)
        NSLayoutConstraint.activate([
            selectVehicleView.topAnchor.constraint(equalTo: view.topAnchor),
            selectVehicleView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            selectVehicleView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            selectVehicleView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        self.selectVehicleView = selectVehicleView
    }

    private func removeSelectVehicleView() {
        if let existingView = selectVehicleView {
            existingView.removeFromSuperview()
            selectVehicleView = nil
        }
    }

    // My Location 탭: 앱이 보유한 저장 주차 위치를 리스트로 보여 주고, 고른 주차면으로 지도를 포커스한다.
    func showSavedParkingListView() {
        removeSavedParkingListView()

        let items = savedParkingLocations.keys.sorted().flatMap { levelId in
            (savedParkingLocations[levelId] ?? []).map { SavedParkingListView.Item(levelId: levelId, info: $0) }
        }
        let listView = SavedParkingListView(items: items)
        listView.translatesAutoresizingMaskIntoConstraints = false

        listView.onSelect = { [weak self] item in
            print("(MainViewController) SavedParkingListView selected -> levelId: \(item.levelId), parkingLocationId: \(item.info.id), name: \(item.info.name)")
            self?.vmView.focusParkingLocation(levelId: item.levelId, parkingLocationId: item.info.id)
            self?.savedParkingListView = nil
        }

        listView.onClose = { [weak self] in
            print("(MainViewController) SavedParkingListView closed")
            self?.savedParkingListView = nil
        }

        view.addSubview(listView)
        NSLayoutConstraint.activate([
            listView.topAnchor.constraint(equalTo: view.topAnchor),
            listView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            listView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            listView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        self.savedParkingListView = listView
    }

    private func removeSavedParkingListView() {
        savedParkingListView?.removeFromSuperview()
        savedParkingListView = nil
    }
}
