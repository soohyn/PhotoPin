import AppKit
import ServiceManagement

// 명시적으로 요청한 경우에만 로그인 항목을 등록한다. 실행 중인 창에는 영향을 주지 않는다.
if let command = CommandLine.arguments.dropFirst().first,
   ["--enable-login", "--login-status"].contains(command) {
    let service = SMAppService.mainApp
    if command == "--enable-login" && (service.status == .notRegistered || service.status == .notFound) {
        do { try service.register() }
        catch { print(error.localizedDescription, (error as NSError).code); exit(1) }
    }
    switch service.status {
    case .enabled: print("로그인 시 실행 켜짐")
    case .requiresApproval: print("시스템 설정에서 로그인 항목 승인 필요"); exit(2)
    case .notRegistered: print("로그인 시 실행 꺼짐"); exit(3)
    default: print("로그인 항목 확인 불가"); exit(4)
    }
    exit(0)
}

let application = NSApplication.shared
let delegate = PhotoApp()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
