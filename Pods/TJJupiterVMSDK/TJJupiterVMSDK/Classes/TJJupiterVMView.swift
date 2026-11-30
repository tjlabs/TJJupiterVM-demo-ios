
import Foundation
import UIKit
import TJLabsCommon
import TJLabsJupiter
import TJLabsJupiterVM

public class TJJupiterVMView: UIView, JupiterVMDelegate {
    public func onInitSuccess(_ isSuccess: Bool, _ code: TJLabsJupiter.InitErrorCode?) {
        delegate?.onInitSuccess(isSuccess, code?.toWrap())
    }
    
    public func onJupiterSuccess(_ isSuccess: Bool, _ code: TJLabsJupiter.JupiterErrorCode?) {
        delegate?.onJupiterSuccess(isSuccess, code?.toWrap())
    }
    
    public func onJupiterResult(_ result: TJLabsJupiter.JupiterResult) {
        delegate?.onJupiterResult(result.toWrap())
    }
    
    public func onWebViewSuccess(_ isSuccess: Bool, _ code: TJLabsJupiterVM.VMErrorCode?) {
        delegate?.onWebViewSuccess(isSuccess, code?.toWrap())
    }
    
    public func didWebViewRemoved() {
        delegate?.didWebViewRemoved()
    }
    
    public func isEnteringWardDetected(info: TJLabsJupiterVM.EnteringInfo) {
        delegate?.isEnteringWardDetected(info: info.toWrap())
    }
    
    public func isParkingLocationTapped(levelId: String, parkingLocationId: String) {
        delegate?.isParkingLocationTapped(levelId: levelId, parkingLocationId: parkingLocationId)
    }
    
    public func isMyLocationTapped() {
        delegate?.isMyLocationTapped()
    }
    
    private var vmView = JupiterVMView()
    public weak var delegate: TJJupiterVMDelegate?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        // configureFrame 이 initialize 이전에 호출되어도 하위 뷰가 방출하는
        // onWebViewSuccess(false) 콜백이 래퍼(그리고 호스트)로 전달되도록,
        // 내부 뷰의 delegate 를 생성 시점에 연결해 둔다.
        self.vmView.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 단일 섹터 초기화. `initialize(userId:sectorIds: [sectorId])` 와 같다.
    public func initialize(userId: String, sectorId: Int, debugOption: Bool = true) {
        self.initialize(userId: userId, sectorIds: [sectorId], debugOption: debugOption)
    }

    /// 멀티 섹터 초기화. `sectorIds` 의 리소스를 한 번에 로드한다. 사용할 섹터는 `configureFrame` / `startService` 에서 지정한다.
    /// 하나라도 로드에 실패하면 init 실패(`onInitSuccess(false, .LOAD_RESOURCE_FAIL)`)다.
    public func initialize(userId: String, sectorIds: [Int], debugOption: Bool = true) {
        let dev = tjBranch == .DEV
        JupiterLogger.setDebugOption(set: false)
        JupiterVMLogger.setDebugOption(set: false)
        self.vmView.initialize(userId: userId, region: tjRegion.rawValue, sectorIds: sectorIds, debugOption: debugOption, uploadOption: debugOption, dev: dev)
    }

    /// 서비스를 시작한다. `sectorId` 는 필수이며 초기화 때 로드한 섹터 중 하나여야 한다.
    /// `configureFrame` 이 먼저 섹터를 고정했다면 그 섹터와 같아야 하며, 다르거나 로드되지 않은 섹터면
    /// `onJupiterSuccess(false, .INVALID_SECTOR)` 로 실패한다.
    public func startService(sectorId: Int) {
        let suffix = tjBranch == .DEV ? "dev" : "prod"
        let appName = JupiterReplayer.shared.replayMode ? "ios_vm_replay" : "ios_vm_\(suffix)"
        self.vmView.setLSEAppName(name: appName)
        self.vmView.startService(sectorId: sectorId)
    }
    
    public func stopService(completion: @escaping (Bool, String) -> Void) {
        self.vmView.stopService(completion: completion)
    }
    
    public func setReplayMode(flag: Bool, rfdFileName: String, uvdFileName: String, eventFileName: String) {
        self.vmView.setReplayMode(flag: flag, rfdFileName: rfdFileName, uvdFileName: uvdFileName, eventFileName: eventFileName)
    }
    
    /// `sectorId` 섹터의 시뮬레이션 데이터로 목업을 설정한다. `initialize` 이후에 호출한다.
    /// `.NONE` 은 목업 해제이며 `sectorId` 를 확인하지 않는다.
    /// 다음 경우 `completion(false)`: `initialize` 이전, 로드되지 않은 섹터,
    /// `configureFrame`/`startService` 가 이미 다른 섹터를 고정함, Jupiter 목업 설정 실패.
    /// 목업이 설정된 동안 `configureFrame`/`startService` 는 같은 `sectorId` 로 호출해야 하며, 다르면 `INVALID_SECTOR` 로 실패한다.
    public func setMockMode(mode: JupiterMockMode, sectorId: Int, completion: @escaping (Bool) -> Void) {
        self.vmView.setMockMode(mode: mode, sectorId: sectorId, completion: { isSuccess in
            completion(isSuccess)
        })
    }
    
    private func initializeWebView() {
        self.vmView.initializeWebView()
    }

    private func attachView(to matchView: UIView, sectorId: Int) {
        self.vmView.configureFrame(to: matchView, sectorId: sectorId)
    }

    /// `sectorId` 섹터의 지도를 표출한다. `sectorId` 는 필수이며 초기화 때 로드한 섹터 중 하나여야 한다.
    /// `startService` 가 먼저 섹터를 고정했다면 그 섹터와 같아야 하며, 다르거나 로드되지 않은 섹터면
    /// `onWebViewSuccess(false, .INVALID_SECTOR)` 로 실패한다.
    public func configureFrame(to matchView: UIView, sectorId: Int) {
        self.initializeWebView()
        self.attachView(to: matchView, sectorId: sectorId)
    }

    public func closeFrame() {
        self.vmView.closeFrame()
    }
    
    /// 층별 사용자 주차 위치를 설정한다. configureFrame 이전 초기 설정용.
    public func setSavedParkingLocations(parkingLocations: [String: [ParkingLocationInfo]]) {
        self.vmView.setSavedParkingLocations(parkingLocations.toJupiterVM())
    }
    
    /// 층별 사용자 주차 위치를 갱신한다. configureFrame 이후 갱신용.
    public func updateSavedParkingLocations(parkingLocations: [String: [ParkingLocationInfo]]) {
        self.vmView.updateSavedParkingLocations(parkingLocations.toJupiterVM())
    }
    
    /// 특정 주차면이 지도 중앙에 오도록 포커스한다. 지도(웹뷰)가 준비된 이후에 호출한다.
    public func focusParkingLocation(levelId: String, parkingLocationId: String) {
        self.vmView.focusParkingLocation(levelId: levelId, parkingLocationId: parkingLocationId)
    }
    
    public func setParkingLocationStates(parkingLocationStates: [String: [String: ParkingLocationState]]) {
        var statesInput = [String : [String: TJLabsJupiterVM.ParkingLocationState]]()
        
        for (levelId, data) in parkingLocationStates {
            var wrapped = [String: TJLabsJupiterVM.ParkingLocationState]()
            for (pId, pState) in data {
                wrapped[pId] = pState.toJupiterVM()
            }
            statesInput[levelId] = wrapped
        }

        self.vmView.setParkingLocationStates(parkingLocationStates: statesInput)
    }

    public func updateParkingLocationStates(parkingLocationStates: [String: [String: ParkingLocationState]]) {
        var statesInput = [String : [String: TJLabsJupiterVM.ParkingLocationState]]()
        
        for (levelId, data) in parkingLocationStates {
            var wrapped = [String: TJLabsJupiterVM.ParkingLocationState]()
            for (pId, pState) in data {
                wrapped[pId] = pState.toJupiterVM()
            }
            statesInput[levelId] = wrapped
        }
        self.vmView.updateParkingLocationStates(parkingLocationStates: statesInput)
    }
}
