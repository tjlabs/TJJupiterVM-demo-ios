import UIKit
import TJJupiterVMSDK

/// 앱이 보유한 저장 주차 위치를 리스트로 보여 주는 바텀시트.
/// 항목을 누르면 `onSelect` 로 (층 ID, 주차 정보)를 전달하고 시트를 닫는다.
class SavedParkingListView: UIView {

    struct Item {
        let levelId: String
        let info: ParkingLocationInfo
    }

    var onSelect: ((Item) -> Void)?
    var onClose: (() -> Void)?

    private let items: [Item]

    private let containerView: UIView = {
        let view = UIView()
        view.backgroundColor = .black
        view.alpha = 0.0
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let bottomSheetView: UIView = {
        let view = UIView()
        view.backgroundColor = .white
        view.translatesAutoresizingMaskIntoConstraints = false
        view.layer.cornerRadius = 16
        view.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        view.clipsToBounds = true
        return view
    }()

    private var bottomSheetBottomConstraint: NSLayoutConstraint?

    // 리스트 스크롤과 겹치지 않도록 드래그로 닫기는 상단 헤더 영역에서만 받는다.
    private let headerView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }()

    private let grabberView: UIView = {
        let view = UIView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.backgroundColor = .systemGray4
        view.layer.cornerRadius = 2.5
        return view
    }()

    private let titleLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = "Saved Parking Locations"
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 20, weight: .semibold)
        label.textColor = .black
        return label
    }()

    private let tableView: UITableView = {
        let tableView = UITableView(frame: .zero, style: .plain)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = .white
        tableView.rowHeight = 64
        return tableView
    }()

    private let emptyLabel: UILabel = {
        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = "저장된 주차 위치가 없습니다."
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 16, weight: .regular)
        label.textColor = .darkGray
        return label
    }()

    private let closeButton: UIButton = {
        let button = UIButton(type: .system)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle("Close", for: .normal)
        button.setTitleColor(.label, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 17, weight: .medium)
        button.backgroundColor = .systemGray5
        button.layer.cornerRadius = 12
        button.clipsToBounds = true
        return button
    }()

    private let cellIdentifier = "SavedParkingCell"
    private let bottomSheetHeightRatio: CGFloat = 0.5
    private var bottomSheetHeight: CGFloat {
        bounds.height * bottomSheetHeightRatio
    }

    init(items: [Item]) {
        self.items = items
        super.init(frame: .zero)
        setupLayout()
        bindActions()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayout() {
        addSubview(containerView)
        NSLayoutConstraint.activate([
            containerView.topAnchor.constraint(equalTo: topAnchor),
            containerView.bottomAnchor.constraint(equalTo: bottomAnchor),
            containerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])

        addSubview(bottomSheetView)
        bottomSheetBottomConstraint = bottomSheetView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: 1000)
        NSLayoutConstraint.activate([
            bottomSheetView.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomSheetView.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomSheetBottomConstraint!,
            bottomSheetView.heightAnchor.constraint(equalTo: heightAnchor, multiplier: bottomSheetHeightRatio)
        ])

        bottomSheetView.addSubview(headerView)
        headerView.addSubview(grabberView)
        headerView.addSubview(titleLabel)
        bottomSheetView.addSubview(tableView)
        bottomSheetView.addSubview(emptyLabel)
        bottomSheetView.addSubview(closeButton)

        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: bottomSheetView.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: bottomSheetView.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: bottomSheetView.trailingAnchor),

            grabberView.topAnchor.constraint(equalTo: headerView.topAnchor, constant: 10),
            grabberView.centerXAnchor.constraint(equalTo: headerView.centerXAnchor),
            grabberView.widthAnchor.constraint(equalToConstant: 40),
            grabberView.heightAnchor.constraint(equalToConstant: 5),

            titleLabel.topAnchor.constraint(equalTo: grabberView.bottomAnchor, constant: 16),
            titleLabel.leadingAnchor.constraint(equalTo: headerView.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: headerView.trailingAnchor, constant: -20),
            titleLabel.bottomAnchor.constraint(equalTo: headerView.bottomAnchor, constant: -12),

            closeButton.leadingAnchor.constraint(equalTo: bottomSheetView.leadingAnchor, constant: 30),
            closeButton.trailingAnchor.constraint(equalTo: bottomSheetView.trailingAnchor, constant: -30),
            closeButton.bottomAnchor.constraint(equalTo: bottomSheetView.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            closeButton.heightAnchor.constraint(equalToConstant: 52),

            tableView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: bottomSheetView.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: bottomSheetView.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: closeButton.topAnchor, constant: -12),

            emptyLabel.centerXAnchor.constraint(equalTo: tableView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: tableView.centerYAnchor)
        ])

        tableView.register(UITableViewCell.self, forCellReuseIdentifier: cellIdentifier)
        tableView.dataSource = self
        tableView.delegate = self
        emptyLabel.isHidden = !items.isEmpty
        tableView.isHidden = items.isEmpty
    }

    private func bindActions() {
        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handleBottomSheetPan(_:)))
        headerView.addGestureRecognizer(panGesture)
        closeButton.addTarget(self, action: #selector(handleCloseButtonTap), for: .touchUpInside)

        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleContainerTap))
        containerView.addGestureRecognizer(tapGesture)
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        if superview != nil {
            layoutIfNeeded()
            bottomSheetBottomConstraint?.constant = bottomSheetHeight
            layoutIfNeeded()
            presentBottomSheet()
        }
    }

    private func presentBottomSheet() {
        bottomSheetBottomConstraint?.constant = 0
        UIView.animate(withDuration: 0.3,
                       delay: 0,
                       usingSpringWithDamping: 0.9,
                       initialSpringVelocity: 0.8,
                       options: [.curveEaseOut]) {
            self.containerView.alpha = 0.6
            self.layoutIfNeeded()
        }
    }

    /// 시트를 내리고 뷰를 제거한다. 완료 후 `completion` 을 호출한다.
    private func dismissBottomSheet(completion: (() -> Void)? = nil) {
        bottomSheetBottomConstraint?.constant = bottomSheetHeight
        UIView.animate(withDuration: 0.25,
                       delay: 0,
                       options: [.curveEaseIn],
                       animations: {
            self.containerView.alpha = 0.0
            self.layoutIfNeeded()
        }, completion: { _ in
            self.removeFromSuperview()
            completion?()
        })
    }

    @objc private func handleCloseButtonTap() {
        dismissBottomSheet { [weak self] in self?.onClose?() }
    }

    @objc private func handleContainerTap() {
        dismissBottomSheet { [weak self] in self?.onClose?() }
    }

    @objc private func handleBottomSheetPan(_ gesture: UIPanGestureRecognizer) {
        let translation = gesture.translation(in: self)
        let velocity = gesture.velocity(in: self)
        let proposedConstant = max(0, translation.y)

        switch gesture.state {
        case .changed:
            bottomSheetBottomConstraint?.constant = proposedConstant
            let progress = min(1.0, proposedConstant / max(bottomSheetHeight, 1))
            containerView.alpha = 0.6 * (1.0 - progress)

        case .ended, .cancelled, .failed:
            let shouldDismiss = proposedConstant > bottomSheetHeight * 0.3 || velocity.y > 1200
            if shouldDismiss {
                dismissBottomSheet { [weak self] in self?.onClose?() }
            } else {
                bottomSheetBottomConstraint?.constant = 0
                UIView.animate(withDuration: 0.25,
                               delay: 0,
                               usingSpringWithDamping: 0.9,
                               initialSpringVelocity: 0.8,
                               options: [.curveEaseOut]) {
                    self.containerView.alpha = 0.6
                    self.layoutIfNeeded()
                }
            }

        default:
            break
        }
    }
}

extension SavedParkingListView: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: cellIdentifier, for: indexPath)
        let item = items[indexPath.row]
        var content = UIListContentConfiguration.subtitleCell()
        content.text = item.info.name
        content.textProperties.font = .systemFont(ofSize: 17, weight: .semibold)
        content.secondaryText = "levelId: \(item.levelId) · parkingLocationId: \(item.info.id)"
        content.secondaryTextProperties.color = .darkGray
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        dismissBottomSheet { [weak self] in self?.onSelect?(item) }
    }
}
