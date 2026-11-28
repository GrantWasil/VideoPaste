import SwiftUI
import VideoPasteCore

struct SetupStatusSection: View {
  private enum RegistrationFeedback: Equatable {
    case success(String)
    case warning(String)
  }

  @State private var snapshot: SetupStatusSnapshot
  @State private var feedback: RegistrationFeedback?

  private let setup: NativeHostSetup
  private let bundleURL: URL

  init(
    setup: NativeHostSetup = NativeHostSetup(),
    bundleURL: URL = Bundle.main.bundleURL
  ) {
    self.setup = setup
    self.bundleURL = bundleURL
    _snapshot = State(
      initialValue: setup.statusSnapshot(forAppBundleURL: bundleURL)
    )
  }

  var body: some View {
    GroupBox {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("Setup & Browser Extensions")
            .font(.headline)
          Spacer()
          Button {
            refreshStatus()
          } label: {
            Image(systemName: "arrow.clockwise")
          }
          .buttonStyle(.borderless)
          .help("Refresh dependency and browser registration status")
        }

        Divider()

        VStack(alignment: .leading, spacing: 8) {
          statusRow(
            title: "yt-dlp",
            isHealthy: snapshot.ytdlpURL != nil,
            detail: snapshot.ytdlpURL?.path
              ?? "Not found — install with brew install yt-dlp"
          )

          statusRow(
            title: "ffmpeg",
            isHealthy: snapshot.ffmpegURL != nil,
            detail: snapshot.ffmpegURL?.path
              ?? "Not found — install with brew install ffmpeg"
          )

          statusRow(
            title: "Browser helper",
            isHealthy: isBrowserHelperHealthy,
            detail: browserHelperDetail
          )
        }

        Divider()

        HStack(spacing: 12) {
          Button("Register Browser Extensions") {
            registerBrowserExtensions()
          }
          Spacer()
        }

        if let feedback {
          feedbackView(feedback)
        } else if !snapshot.isAppBundle {
          Text(
            "VideoPaste is running without an .app bundle (for example via swift run). Build and open VideoPaste.app with ./scripts/build-app.sh to register browser extensions."
          )
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(6)
    }
    .onAppear {
      refreshStatus()
    }
  }

  private var isBrowserHelperHealthy: Bool {
    guard snapshot.isAppBundle else {
      return false
    }
    let status = snapshot.registrationStatus
    if status.installedTargets.isEmpty {
      return !status.registeredTargets.isEmpty
    }
    return status.isFullyRegisteredForInstalledBrowsers
  }

  private var browserHelperDetail: String {
    guard snapshot.isAppBundle else {
      return "Requires VideoPaste.app (not available under swift run)"
    }

    let status = snapshot.registrationStatus
    guard status.expectedHostPath != nil else {
      return "Native helper executable missing from this app bundle"
    }

    if status.isFullyRegisteredForInstalledBrowsers {
      let names = status.installedTargets.map(\.target.displayName)
      return "Registered for \(formattedBrowserList(names))"
    }

    if !status.outdatedTargets.isEmpty {
      return "Needs update — app moved or registration points elsewhere"
    }

    if status.installedTargets.isEmpty {
      if !status.registeredTargets.isEmpty {
        return "Registered for \(status.registeredTargets.count) browser(s)"
      }
      return "No supported browsers detected"
    }

    return "Not registered for installed browsers"
  }

  private func statusRow(
    title: String,
    isHealthy: Bool,
    detail: String
  ) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Image(
        systemName: isHealthy
          ? "checkmark.circle.fill"
          : "exclamationmark.triangle.fill"
      )
      .foregroundStyle(isHealthy ? .green : .orange)
      .frame(width: 16)

      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.callout.weight(.medium))
        Text(detail)
          .font(.caption)
          .foregroundStyle(.secondary)
          .lineLimit(2)
          .truncationMode(.middle)
      }
    }
  }

  @ViewBuilder
  private func feedbackView(_ feedback: RegistrationFeedback) -> some View {
    switch feedback {
    case .success(let message):
      Label(message, systemImage: "checkmark.circle.fill")
        .font(.caption)
        .foregroundStyle(.green)
        .fixedSize(horizontal: false, vertical: true)
    case .warning(let message):
      Label(message, systemImage: "exclamationmark.triangle.fill")
        .font(.caption)
        .foregroundStyle(.orange)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func refreshStatus() {
    snapshot = setup.statusSnapshot(forAppBundleURL: bundleURL)
  }

  private func registerBrowserExtensions() {
    do {
      let result = try setup.register(
        appBundleURL: bundleURL,
        scope: .installedBrowsers
      )
      refreshStatus()

      if result.registeredTargets.isEmpty {
        feedback = .warning(
          "No supported browsers were detected. Open your browser once or run ./scripts/install-videopaste-native-host.sh to register all browsers."
        )
      } else {
        let names = result.registeredTargets.map(\.displayName)
        feedback = .success(
          "Registered browser helper for \(formattedBrowserList(names))."
        )
      }
    } catch {
      refreshStatus()
      feedback = .warning(error.localizedDescription)
    }
  }

  private func formattedBrowserList(_ names: [String]) -> String {
    if names.count <= 3 {
      return names.joined(separator: ", ")
    }
    let prefix = names.prefix(2).joined(separator: ", ")
    return "\(prefix), and \(names.count - 2) more"
  }
}
