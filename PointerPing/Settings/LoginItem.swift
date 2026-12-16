import Combine
import Foundation
import ServiceManagement

@MainActor
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func update(_ enabled: Bool, completion: @escaping @MainActor (Error?) -> Void)
    func openSettings()
}

private struct SystemLoginItem: LoginItemService {
    var status: SMAppService.Status { SMAppService.mainApp.status }

    func update(_ enabled: Bool, completion: @escaping @MainActor (Error?) -> Void) {
        Task.detached(priority: .userInitiated) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try await SMAppService.mainApp.unregister()
                }
                await completion(nil)
            } catch {
                await completion(error)
            }
        }
    }

    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

@MainActor
final class LoginItem: ObservableObject {
    private let service: any LoginItemService
    @Published private var status: SMAppService.Status
    @Published private var failure: String?
    @Published private(set) var isBusy = false

    init(service: any LoginItemService = SystemLoginItem()) {
        self.service = service
        status = service.status
    }

    var enabled: Bool { status == .enabled }
    var requiresApproval: Bool { status == .requiresApproval }

    var statusText: String {
        if isBusy { return "正在更新登录项…" }
        let summary: String = switch status {
        case .enabled: "已开启登录时启动"
        case .notRegistered: "已关闭登录时启动"
        case .requiresApproval: "等待系统批准，仍可手动启动"
        case .notFound: "系统未找到此应用的登录项"
        @unknown default: "无法确认登录项状态"
        }
        return failure.map { "\(summary) · \($0)" } ?? summary
    }

    func refresh() {
        let updated = service.status
        if status != updated {
            status = updated
            failure = nil
        }
    }

    func setEnabled(_ value: Bool) {
        guard !isBusy else { return }
        refresh()
        failure = nil
        // A pending login item is registered already, but it cannot launch yet.
        guard value != (enabled || requiresApproval) else { return }
        isBusy = true
        service.update(value) { [weak self] error in
            guard let self else { return }
            refresh()
            if let error {
                let action = value ? "开启失败" : "关闭失败"
                failure = "\(action)（\((error as NSError).code)）"
            }
            isBusy = false
        }
    }

    func openLoginItemsSettings() { service.openSettings() }
}
