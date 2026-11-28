import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginController: ObservableObject {
  @Published private(set) var isEnabled = false
  @Published private(set) var requiresApproval = false
  @Published private(set) var statusMessage: String?

  var isSupportedInCurrentBundle: Bool {
    Bundle.main.bundleURL.pathExtension.lowercased() == "app"
  }

  init() {
    refresh()
  }

  func refresh() {
    guard isSupportedInCurrentBundle else {
      isEnabled = false
      requiresApproval = false
      statusMessage =
        "Launch at Login is only available when running the VideoPaste.app bundle."
      return
    }

    switch SMAppService.mainApp.status {
    case .enabled:
      isEnabled = true
      requiresApproval = false
      statusMessage = nil
    case .requiresApproval:
      isEnabled = false
      requiresApproval = true
      statusMessage =
        "Allow VideoPaste in System Settings › General › Login Items to start it automatically."
    case .notRegistered:
      isEnabled = false
      requiresApproval = false
      statusMessage = nil
    case .notFound:
      isEnabled = false
      requiresApproval = false
      statusMessage =
        "Move VideoPaste.app into Applications to enable Launch at Login."
    @unknown default:
      isEnabled = false
      requiresApproval = false
      statusMessage = nil
    }
  }

  func setEnabled(_ enabled: Bool) {
    guard isSupportedInCurrentBundle else {
      refresh()
      return
    }

    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
      refresh()
    } catch {
      refresh()
      if statusMessage == nil {
        statusMessage =
          "Couldn’t update Launch at Login: \(error.localizedDescription)"
      }
    }
  }

  func openSystemSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }
}
