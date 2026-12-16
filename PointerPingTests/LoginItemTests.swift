import ServiceManagement
import XCTest

@MainActor
private final class FakeLoginItem: LoginItemService {
    var status: SMAppService.Status = .notRegistered
    var requests: [Bool] = []
    var settingsOpened = false
    var completion: (@MainActor (Error?) -> Void)?

    func update(_ enabled: Bool, completion: @escaping @MainActor (Error?) -> Void) {
        requests.append(enabled)
        self.completion = completion
    }

    func openSettings() { settingsOpened = true }
}

final class LoginItemTests: XCTestCase {
    @MainActor
    func testStartupAndExternalChangesOnlyReadSystemStatus() async {
        let service = FakeLoginItem()
        let item = LoginItem(service: service)
        XCTAssertFalse(item.enabled)
        service.status = .enabled
        item.refresh()
        XCTAssertTrue(item.enabled)
        XCTAssertTrue(LoginItem(service: service).enabled)
        service.status = .notFound
        item.refresh()
        XCTAssertFalse(item.enabled)
        XCTAssertTrue(item.statusText.contains("未找到"))
        XCTAssertTrue(service.requests.isEmpty)
    }

    @MainActor
    func testApprovalIsNotEnabledAndCanBeCancelled() async {
        let service = FakeLoginItem()
        let item = LoginItem(service: service)
        item.setEnabled(true)
        XCTAssertTrue(item.isBusy)
        item.setEnabled(true)
        service.status = .requiresApproval
        service.completion?(nil)
        XCTAssertFalse(item.isBusy)
        XCTAssertTrue(item.requiresApproval)
        XCTAssertFalse(item.enabled)
        XCTAssertTrue(item.statusText.contains("等待系统批准"))
        item.setEnabled(true)
        XCTAssertEqual(service.requests, [true])
        XCTAssertFalse(service.settingsOpened)
        item.openLoginItemsSettings()
        XCTAssertTrue(service.settingsOpened)
        item.setEnabled(false)
        service.status = .notRegistered
        service.completion?(nil)
        XCTAssertEqual(service.requests, [true, false])
        XCTAssertFalse(item.requiresApproval)
        XCTAssertFalse(item.enabled)
    }

    @MainActor
    func testFailureReportsActualStateAndAllowsRetry() async {
        let service = FakeLoginItem()
        let item = LoginItem(service: service)
        item.setEnabled(true)
        service.completion?(NSError(domain: "test", code: 12))
        XCTAssertFalse(item.enabled)
        XCTAssertTrue(item.statusText.contains("开启失败"))
        item.setEnabled(true)
        service.status = .enabled
        service.completion?(nil)
        XCTAssertTrue(item.enabled)
        XCTAssertFalse(item.statusText.contains("失败"))
        item.setEnabled(false)
        service.completion?(NSError(domain: "test", code: 13))
        XCTAssertTrue(item.enabled)
        XCTAssertTrue(item.statusText.contains("关闭失败"))
        XCTAssertFalse(item.isBusy)
    }
}
