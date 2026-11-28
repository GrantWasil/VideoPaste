import Foundation

/// The manifest schema expected by a browser family for native messaging.
public enum NativeHostManifestKind: String, Codable, Equatable, Hashable, Sendable {
  /// Firefox and Gecko-based browsers (such as Zen), using `allowed_extensions`.
  case firefox
  /// Chrome and Chromium-based browsers, using `allowed_origins`.
  case chromium
}

/// A supported browser native messaging host destination on macOS.
public struct NativeHostBrowserTarget: Equatable, Hashable, Identifiable, Sendable {
  public let id: String
  public let displayName: String
  public let productRelativePath: String
  public let manifestKind: NativeHostManifestKind
  public let detectionRelativePaths: [String]
  public let applicationBundleNames: [String]

  public init(
    id: String,
    displayName: String,
    productRelativePath: String,
    manifestKind: NativeHostManifestKind,
    detectionRelativePaths: [String]? = nil,
    applicationBundleNames: [String] = []
  ) {
    self.id = id
    self.displayName = displayName
    self.productRelativePath = productRelativePath
    self.manifestKind = manifestKind
    self.detectionRelativePaths = detectionRelativePaths ?? [productRelativePath]
    self.applicationBundleNames = applicationBundleNames
  }

  public func productDirectoryURL(in applicationSupportDirectory: URL) -> URL {
    applicationSupportDirectory.appendingPathComponent(
      productRelativePath,
      isDirectory: true
    )
  }

  public func manifestDirectoryURL(in applicationSupportDirectory: URL) -> URL {
    productDirectoryURL(in: applicationSupportDirectory)
      .appendingPathComponent("NativeMessagingHosts", isDirectory: true)
  }

  public func manifestFileURL(in applicationSupportDirectory: URL) -> URL {
    manifestDirectoryURL(in: applicationSupportDirectory)
      .appendingPathComponent(NativeHostSetup.manifestFileName, isDirectory: false)
  }
}

/// On-disk JSON manifest registered for a browser native messaging host.
public struct NativeHostManifest: Codable, Equatable, Sendable {
  public let name: String
  public let description: String
  public let path: String
  public let type: String
  public let allowedExtensions: [String]?
  public let allowedOrigins: [String]?

  public init(
    name: String = NativeHostSetup.hostName,
    description: String = NativeHostSetup.hostDescription,
    path: String,
    type: String = NativeHostSetup.hostType,
    allowedExtensions: [String]? = nil,
    allowedOrigins: [String]? = nil
  ) {
    self.name = name
    self.description = description
    self.path = path
    self.type = type
    self.allowedExtensions = allowedExtensions
    self.allowedOrigins = allowedOrigins
  }

  enum CodingKeys: String, CodingKey {
    case name
    case description
    case path
    case type
    case allowedExtensions = "allowed_extensions"
    case allowedOrigins = "allowed_origins"
  }
}

/// Registration state for a single browser target's native messaging manifest.
public enum BrowserTargetRegistrationState: Equatable, Sendable {
  case upToDate(manifestURL: URL)
  case outdatedPath(manifestURL: URL, registeredPath: String)
  case invalidManifest(manifestURL: URL)
  case notRegistered
}

/// Combined installation and registration status for one browser target.
public struct BrowserTargetStatus: Equatable, Identifiable, Sendable {
  public var id: String { target.id }
  public let target: NativeHostBrowserTarget
  public let isInstalled: Bool
  public let state: BrowserTargetRegistrationState

  public init(
    target: NativeHostBrowserTarget,
    isInstalled: Bool,
    state: BrowserTargetRegistrationState
  ) {
    self.target = target
    self.isInstalled = isInstalled
    self.state = state
  }

  public var isUpToDate: Bool {
    if case .upToDate = state {
      return true
    }
    return false
  }
}

/// Aggregate native-host registration status across all supported browsers.
public struct NativeHostRegistrationStatus: Equatable, Sendable {
  public let expectedHostPath: String?
  public let targetStatuses: [BrowserTargetStatus]

  public init(
    expectedHostPath: String?,
    targetStatuses: [BrowserTargetStatus]
  ) {
    self.expectedHostPath = expectedHostPath
    self.targetStatuses = targetStatuses
  }

  public var installedTargets: [BrowserTargetStatus] {
    targetStatuses.filter(\.isInstalled)
  }

  public var registeredTargets: [BrowserTargetStatus] {
    targetStatuses.filter(\.isUpToDate)
  }

  public var outdatedTargets: [BrowserTargetStatus] {
    targetStatuses.filter { status in
      if case .outdatedPath = status.state {
        return true
      }
      return false
    }
  }

  public var isFullyRegisteredForInstalledBrowsers: Bool {
    guard expectedHostPath != nil else {
      return false
    }
    let installed = installedTargets
    return !installed.isEmpty && installed.allSatisfy(\.isUpToDate)
  }
}

/// Which browser targets should receive manifests during registration.
public enum NativeHostRegistrationScope: Equatable, Sendable {
  /// Write manifests only for browsers detected as installed.
  case installedBrowsers
  /// Write manifests for every configured browser target.
  case allSupportedBrowsers
}

/// Summary returned after registering native messaging manifests.
public struct NativeHostRegistrationResult: Equatable, Sendable {
  public let hostExecutableURL: URL
  public let registeredTargets: [NativeHostBrowserTarget]
  public let manifestURLs: [URL]
  public let skippedTargets: [NativeHostBrowserTarget]

  public init(
    hostExecutableURL: URL,
    registeredTargets: [NativeHostBrowserTarget],
    manifestURLs: [URL],
    skippedTargets: [NativeHostBrowserTarget]
  ) {
    self.hostExecutableURL = hostExecutableURL
    self.registeredTargets = registeredTargets
    self.manifestURLs = manifestURLs
    self.skippedTargets = skippedTargets
  }
}

/// Snapshot of local CLI dependencies and browser native-host setup.
public struct SetupStatusSnapshot: Equatable, Sendable {
  public let ytdlpURL: URL?
  public let ffmpegURL: URL?
  public let isAppBundle: Bool
  public let registrationStatus: NativeHostRegistrationStatus

  public init(
    ytdlpURL: URL?,
    ffmpegURL: URL?,
    isAppBundle: Bool,
    registrationStatus: NativeHostRegistrationStatus
  ) {
    self.ytdlpURL = ytdlpURL
    self.ffmpegURL = ffmpegURL
    self.isAppBundle = isAppBundle
    self.registrationStatus = registrationStatus
  }
}

/// Errors thrown while validating or writing native messaging manifests.
public enum NativeHostSetupError: LocalizedError, Equatable, Sendable {
  case notRunningFromAppBundle(bundleURL: URL)
  case missingNativeHostExecutable(expectedURL: URL)
  case invalidChromeExtensionID(String)

  public var errorDescription: String? {
    switch self {
    case .notRunningFromAppBundle:
      return
        "VideoPaste is not running from a VideoPaste.app bundle. Build and open VideoPaste.app (for example with ./scripts/build-app.sh) to register browser extensions."
    case .missingNativeHostExecutable(let expectedURL):
      return
        "The native helper executable could not be found at \(expectedURL.path). Rebuild VideoPaste.app and try again."
    case .invalidChromeExtensionID(let id):
      return
        "Chrome extension ID “\(id)” must contain 32 lowercase letters from a through p."
    }
  }
}

/// Locates local CLI dependencies and manages browser native messaging host manifests.
public struct NativeHostSetup: Sendable {
  public static let hostName = "com.grantwasil.videopaste"
  public static let hostDescription =
    "Downloads Reddit and X videos and copies them to the macOS clipboard."
  public static let hostType = "stdio"
  public static let manifestFileName = "\(hostName).json"
  public static let nativeHostExecutableName = "VideoPasteNativeHost"

  public static let firefoxExtensionID = "videopaste@grantwasil"
  public static let chromeStoreExtensionID = "imfheadlgpfgpaiemfciehhbjkbhmjfl"
  public static let chromeDevelopmentExtensionID = "okkpnnbniecihdbgfndcnknjeoajbhnf"
  public static let defaultChromeExtensionIDs = [
    chromeStoreExtensionID,
    chromeDevelopmentExtensionID,
  ]

  public static let standardCLISearchDirectories = [
    "/opt/homebrew/bin",
    "/usr/local/bin",
    "/opt/local/bin",
    "~/.local/bin",
  ]

  public static let supportedBrowsers: [NativeHostBrowserTarget] = [
    NativeHostBrowserTarget(
      id: "firefox-zen",
      displayName: "Firefox / Zen",
      productRelativePath: "Mozilla",
      manifestKind: .firefox,
      detectionRelativePaths: ["Mozilla", "Firefox", "zen", "Zen"],
      applicationBundleNames: ["Firefox.app", "Zen.app", "Zen Browser.app"]
    ),
    NativeHostBrowserTarget(
      id: "google-chrome",
      displayName: "Google Chrome",
      productRelativePath: "Google/Chrome",
      manifestKind: .chromium,
      applicationBundleNames: ["Google Chrome.app"]
    ),
    NativeHostBrowserTarget(
      id: "google-chrome-beta",
      displayName: "Google Chrome Beta",
      productRelativePath: "Google/Chrome Beta",
      manifestKind: .chromium,
      applicationBundleNames: ["Google Chrome Beta.app"]
    ),
    NativeHostBrowserTarget(
      id: "google-chrome-dev",
      displayName: "Google Chrome Dev",
      productRelativePath: "Google/Chrome Dev",
      manifestKind: .chromium,
      applicationBundleNames: ["Google Chrome Dev.app"]
    ),
    NativeHostBrowserTarget(
      id: "google-chrome-canary",
      displayName: "Google Chrome Canary",
      productRelativePath: "Google/Chrome Canary",
      manifestKind: .chromium,
      applicationBundleNames: ["Google Chrome Canary.app"]
    ),
    NativeHostBrowserTarget(
      id: "google-chrome-for-testing",
      displayName: "Google Chrome for Testing",
      productRelativePath: "Google/Chrome for Testing",
      manifestKind: .chromium,
      applicationBundleNames: ["Google Chrome for Testing.app"]
    ),
    NativeHostBrowserTarget(
      id: "google-chromefortesting",
      displayName: "Chrome for Testing",
      productRelativePath: "Google/ChromeForTesting",
      manifestKind: .chromium
    ),
    NativeHostBrowserTarget(
      id: "brave",
      displayName: "Brave",
      productRelativePath: "BraveSoftware/Brave-Browser",
      manifestKind: .chromium,
      applicationBundleNames: ["Brave Browser.app"]
    ),
    NativeHostBrowserTarget(
      id: "arc",
      displayName: "Arc",
      productRelativePath: "Arc/User Data",
      manifestKind: .chromium,
      detectionRelativePaths: ["Arc/User Data", "Arc"],
      applicationBundleNames: ["Arc.app"]
    ),
    NativeHostBrowserTarget(
      id: "microsoft-edge",
      displayName: "Microsoft Edge",
      productRelativePath: "Microsoft Edge",
      manifestKind: .chromium,
      applicationBundleNames: ["Microsoft Edge.app"]
    ),
    NativeHostBrowserTarget(
      id: "vivaldi",
      displayName: "Vivaldi",
      productRelativePath: "Vivaldi",
      manifestKind: .chromium,
      applicationBundleNames: ["Vivaldi.app"]
    ),
    NativeHostBrowserTarget(
      id: "chromium",
      displayName: "Chromium",
      productRelativePath: "Chromium",
      manifestKind: .chromium,
      applicationBundleNames: ["Chromium.app"]
    ),
  ]

  public static var defaultApplicationSupportDirectory: URL {
    FileManager.default.urls(
      for: .applicationSupportDirectory,
      in: .userDomainMask
    ).first
      ?? FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Application Support", isDirectory: true)
  }

  public static var defaultApplicationsDirectories: [URL] {
    [
      URL(fileURLWithPath: "/Applications", isDirectory: true),
      FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications", isDirectory: true),
    ]
  }

  public let applicationSupportDirectory: URL
  public let applicationsDirectories: [URL]
  public let browserTargets: [NativeHostBrowserTarget]

  /// Creates a live setup helper targeting the current user's Application Support
  /// and Applications directories.
  public init(
    browserTargets: [NativeHostBrowserTarget] = NativeHostSetup.supportedBrowsers
  ) {
    self.applicationSupportDirectory = Self.defaultApplicationSupportDirectory
    self.applicationsDirectories = Self.defaultApplicationsDirectories
    self.browserTargets = browserTargets
  }

  /// Creates a setup helper with an injected Application Support directory for tests
  /// or custom installations.
  public init(
    applicationSupportDirectory: URL,
    applicationsDirectories: [URL] = [],
    browserTargets: [NativeHostBrowserTarget] = NativeHostSetup.supportedBrowsers
  ) {
    self.applicationSupportDirectory = applicationSupportDirectory
    self.applicationsDirectories = applicationsDirectories
    self.browserTargets = browserTargets
  }

  /// Detects `yt-dlp` across standard macOS CLI locations and `PATH`.
  public static func locateYTDLP(
    searchDirectories: [String] = standardCLISearchDirectories,
    environmentPath: String? = ProcessInfo.processInfo.environment["PATH"],
    homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> URL? {
    locateExecutable(
      named: "yt-dlp",
      searchDirectories: searchDirectories,
      environmentPath: environmentPath,
      homeDirectory: homeDirectory
    )
  }

  /// Detects `ffmpeg` across standard macOS CLI locations and `PATH`.
  public static func locateFFmpeg(
    searchDirectories: [String] = standardCLISearchDirectories,
    environmentPath: String? = ProcessInfo.processInfo.environment["PATH"],
    homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> URL? {
    locateExecutable(
      named: "ffmpeg",
      searchDirectories: searchDirectories,
      environmentPath: environmentPath,
      homeDirectory: homeDirectory
    )
  }

  /// Detects an executable by name across `searchDirectories` followed by entries in `PATH`.
  public static func locateExecutable(
    named executableName: String,
    searchDirectories: [String] = standardCLISearchDirectories,
    environmentPath: String? = ProcessInfo.processInfo.environment["PATH"],
    homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> URL? {
    let fileManager = FileManager.default
    var orderedDirectories: [String] = []
    var seenDirectories: Set<String> = []

    func appendDirectory(_ rawPath: String) {
      let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else {
        return
      }
      let expanded = expandTilde(in: trimmed, homeDirectory: homeDirectory)
      let standardized = URL(fileURLWithPath: expanded, isDirectory: true)
        .standardizedFileURL.path
      if seenDirectories.insert(standardized).inserted {
        orderedDirectories.append(standardized)
      }
    }

    for directory in searchDirectories {
      appendDirectory(directory)
    }

    if let environmentPath {
      for directory in environmentPath.split(separator: ":") {
        appendDirectory(String(directory))
      }
    }

    for directory in orderedDirectories {
      let candidateURL = URL(fileURLWithPath: directory, isDirectory: true)
        .appendingPathComponent(executableName, isDirectory: false)
      var isDirectory: ObjCBool = false
      if fileManager.fileExists(atPath: candidateURL.path, isDirectory: &isDirectory),
        !isDirectory.boolValue,
        fileManager.isExecutableFile(atPath: candidateURL.path)
      {
        return candidateURL
      }
    }

    return nil
  }

  /// Resolves the `VideoPasteNativeHost` executable inside an `.app` bundle, if valid.
  public static func nativeHostExecutableURL(in appBundleURL: URL) -> URL? {
    try? validatedNativeHostExecutableURL(in: appBundleURL)
  }

  /// Validates that `appBundleURL` is an `.app` bundle containing an executable native host.
  public static func validatedNativeHostExecutableURL(in appBundleURL: URL) throws -> URL {
    guard appBundleURL.pathExtension.lowercased() == "app" else {
      throw NativeHostSetupError.notRunningFromAppBundle(bundleURL: appBundleURL)
    }

    let expectedURL =
      appBundleURL
      .appendingPathComponent("Contents", isDirectory: true)
      .appendingPathComponent("MacOS", isDirectory: true)
      .appendingPathComponent(nativeHostExecutableName, isDirectory: false)
      .standardizedFileURL

    let fileManager = FileManager.default
    var isDirectory: ObjCBool = false
    guard fileManager.fileExists(atPath: expectedURL.path, isDirectory: &isDirectory),
      !isDirectory.boolValue,
      fileManager.isExecutableFile(atPath: expectedURL.path)
    else {
      throw NativeHostSetupError.missingNativeHostExecutable(expectedURL: expectedURL)
    }

    return expectedURL.resolvingSymlinksInPath()
  }

  /// Builds the native messaging manifest payload for a given browser target and host path.
  public static func manifest(
    for target: NativeHostBrowserTarget,
    hostExecutablePath: String,
    chromeExtensionIDs: [String] = defaultChromeExtensionIDs
  ) throws -> NativeHostManifest {
    switch target.manifestKind {
    case .firefox:
      return NativeHostManifest(
        path: hostExecutablePath,
        allowedExtensions: [firefoxExtensionID]
      )
    case .chromium:
      try validateChromeExtensionIDs(chromeExtensionIDs)
      let allowedOrigins = chromeExtensionIDs.map { "chrome-extension://\($0)/" }
      return NativeHostManifest(
        path: hostExecutablePath,
        allowedOrigins: allowedOrigins
      )
    }
  }

  /// Encodes a manifest into clean, human-readable JSON data.
  public static func encodeManifest(_ manifest: NativeHostManifest) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    var data = try encoder.encode(manifest)
    data.append(0x0A)
    return data
  }

  /// Returns whether a browser target appears installed on this machine.
  public func isBrowserInstalled(_ target: NativeHostBrowserTarget) -> Bool {
    let fileManager = FileManager.default

    for relativePath in target.detectionRelativePaths {
      let candidate = applicationSupportDirectory.appendingPathComponent(
        relativePath,
        isDirectory: true
      )
      if fileManager.fileExists(atPath: candidate.path) {
        return true
      }
    }

    for applicationsDirectory in applicationsDirectories {
      for bundleName in target.applicationBundleNames {
        let appURL = applicationsDirectory.appendingPathComponent(
          bundleName,
          isDirectory: true
        )
        if fileManager.fileExists(atPath: appURL.path) {
          return true
        }
      }
    }

    return false
  }

  /// Evaluates the current registration status for all supported browser targets.
  public func registrationStatus(
    forAppBundleURL appBundleURL: URL,
    chromeExtensionIDs: [String] = NativeHostSetup.defaultChromeExtensionIDs
  ) -> NativeHostRegistrationStatus {
    let expectedHostURL = Self.nativeHostExecutableURL(in: appBundleURL)
    let expectedHostPath = expectedHostURL?.path
    let expectedOrigins = chromeExtensionIDs.map { "chrome-extension://\($0)/" }

    let statuses = browserTargets.map { target in
      let installed = isBrowserInstalled(target)
      let manifestURL = target.manifestFileURL(in: applicationSupportDirectory)
      let state = evaluateManifest(
        at: manifestURL,
        for: target,
        expectedHostPath: expectedHostPath,
        expectedChromeOrigins: expectedOrigins
      )
      return BrowserTargetStatus(
        target: target,
        isInstalled: installed,
        state: state
      )
    }

    return NativeHostRegistrationStatus(
      expectedHostPath: expectedHostPath,
      targetStatuses: statuses
    )
  }

  /// Captures a complete snapshot of CLI dependencies and browser registration status.
  public func statusSnapshot(
    forAppBundleURL appBundleURL: URL,
    searchDirectories: [String] = NativeHostSetup.standardCLISearchDirectories,
    environmentPath: String? = ProcessInfo.processInfo.environment["PATH"],
    homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
  ) -> SetupStatusSnapshot {
    SetupStatusSnapshot(
      ytdlpURL: Self.locateYTDLP(
        searchDirectories: searchDirectories,
        environmentPath: environmentPath,
        homeDirectory: homeDirectory
      ),
      ffmpegURL: Self.locateFFmpeg(
        searchDirectories: searchDirectories,
        environmentPath: environmentPath,
        homeDirectory: homeDirectory
      ),
      isAppBundle: appBundleURL.pathExtension.lowercased() == "app",
      registrationStatus: registrationStatus(forAppBundleURL: appBundleURL)
    )
  }

  /// Atomically writes native messaging manifests for installed browsers (or all targets).
  @discardableResult
  public func register(
    appBundleURL: URL,
    scope: NativeHostRegistrationScope = .installedBrowsers,
    chromeExtensionIDs: [String] = NativeHostSetup.defaultChromeExtensionIDs
  ) throws -> NativeHostRegistrationResult {
    let hostExecutableURL = try Self.validatedNativeHostExecutableURL(in: appBundleURL)
    try Self.validateChromeExtensionIDs(chromeExtensionIDs)

    let fileManager = FileManager.default
    var registeredTargets: [NativeHostBrowserTarget] = []
    var manifestURLs: [URL] = []
    var skippedTargets: [NativeHostBrowserTarget] = []

    for target in browserTargets {
      let shouldRegister: Bool
      switch scope {
      case .installedBrowsers:
        shouldRegister = isBrowserInstalled(target)
      case .allSupportedBrowsers:
        shouldRegister = true
      }

      guard shouldRegister else {
        skippedTargets.append(target)
        continue
      }

      let manifest = try Self.manifest(
        for: target,
        hostExecutablePath: hostExecutableURL.path,
        chromeExtensionIDs: chromeExtensionIDs
      )
      let manifestData = try Self.encodeManifest(manifest)
      let manifestDirectoryURL = target.manifestDirectoryURL(in: applicationSupportDirectory)
      let manifestFileURL = target.manifestFileURL(in: applicationSupportDirectory)

      try fileManager.createDirectory(
        at: manifestDirectoryURL,
        withIntermediateDirectories: true
      )
      try manifestData.write(to: manifestFileURL, options: [.atomic])

      registeredTargets.append(target)
      manifestURLs.append(manifestFileURL)
    }

    return NativeHostRegistrationResult(
      hostExecutableURL: hostExecutableURL,
      registeredTargets: registeredTargets,
      manifestURLs: manifestURLs,
      skippedTargets: skippedTargets
    )
  }

  private func evaluateManifest(
    at manifestURL: URL,
    for target: NativeHostBrowserTarget,
    expectedHostPath: String?,
    expectedChromeOrigins: [String]
  ) -> BrowserTargetRegistrationState {
    let fileManager = FileManager.default
    guard fileManager.fileExists(atPath: manifestURL.path) else {
      return .notRegistered
    }

    guard let data = try? Data(contentsOf: manifestURL),
      let manifest = try? JSONDecoder().decode(NativeHostManifest.self, from: data),
      manifest.name == Self.hostName,
      manifest.type == Self.hostType
    else {
      return .invalidManifest(manifestURL: manifestURL)
    }

    switch target.manifestKind {
    case .firefox:
      guard manifest.allowedExtensions == [Self.firefoxExtensionID],
        manifest.allowedOrigins == nil
      else {
        return .invalidManifest(manifestURL: manifestURL)
      }
    case .chromium:
      guard manifest.allowedExtensions == nil,
        let allowedOrigins = manifest.allowedOrigins,
        expectedChromeOrigins.allSatisfy({ allowedOrigins.contains($0) })
      else {
        return .invalidManifest(manifestURL: manifestURL)
      }
    }

    guard let expectedHostPath else {
      return .outdatedPath(manifestURL: manifestURL, registeredPath: manifest.path)
    }

    let normalizedRegistered = Self.normalizedPath(manifest.path)
    let normalizedExpected = Self.normalizedPath(expectedHostPath)
    if normalizedRegistered == normalizedExpected {
      return .upToDate(manifestURL: manifestURL)
    }

    return .outdatedPath(manifestURL: manifestURL, registeredPath: manifest.path)
  }

  private static func validateChromeExtensionIDs(_ extensionIDs: [String]) throws {
    guard !extensionIDs.isEmpty else {
      throw NativeHostSetupError.invalidChromeExtensionID("")
    }

    for extensionID in extensionIDs {
      guard extensionID.utf8.count == 32,
        extensionID.utf8.allSatisfy({ (97...112).contains($0) })
      else {
        throw NativeHostSetupError.invalidChromeExtensionID(extensionID)
      }
    }
  }

  private static func normalizedPath(_ path: String) -> String {
    URL(fileURLWithPath: path, isDirectory: false)
      .standardizedFileURL
      .resolvingSymlinksInPath()
      .path
  }

  private static func expandTilde(in path: String, homeDirectory: URL) -> String {
    if path == "~" {
      return homeDirectory.path
    }
    if path.hasPrefix("~/") {
      return homeDirectory.appendingPathComponent(String(path.dropFirst(2))).path
    }
    return path
  }
}
