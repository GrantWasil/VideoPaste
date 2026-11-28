import Foundation
import Testing

@testable import VideoPasteCore

struct NativeHostSetupTests {
  @Test func supportedBrowserTargetsCoverFirefoxZenAndAllChromiumBrowsers() {
    let productPaths = Set(NativeHostSetup.supportedBrowsers.map(\.productRelativePath))
    let expectedPaths: Set<String> = [
      "Mozilla",
      "Google/Chrome",
      "Google/Chrome Beta",
      "Google/Chrome Dev",
      "Google/Chrome Canary",
      "Google/Chrome for Testing",
      "Google/ChromeForTesting",
      "BraveSoftware/Brave-Browser",
      "Arc/User Data",
      "Microsoft Edge",
      "Vivaldi",
      "Chromium",
    ]

    #expect(productPaths == expectedPaths)

    let firefoxTarget = NativeHostSetup.supportedBrowsers.first {
      $0.productRelativePath == "Mozilla"
    }
    #expect(firefoxTarget?.manifestKind == .firefox)

    let chromiumTargets = NativeHostSetup.supportedBrowsers.filter {
      $0.productRelativePath != "Mozilla"
    }
    #expect(chromiumTargets.count == 11)
    #expect(chromiumTargets.allSatisfy { $0.manifestKind == .chromium })
  }

  @Test func generatesValidFirefoxManifestJSONStructure() throws {
    let firefoxTarget = try #require(
      NativeHostSetup.supportedBrowsers.first { $0.manifestKind == .firefox }
    )
    let hostPath = "/Applications/VideoPaste.app/Contents/MacOS/VideoPasteNativeHost"

    let manifest = try NativeHostSetup.manifest(
      for: firefoxTarget,
      hostExecutablePath: hostPath
    )
    let jsonData = try NativeHostSetup.encodeManifest(manifest)
    let rawObject = try #require(
      JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
    )

    #expect(rawObject["name"] as? String == "com.grantwasil.videopaste")
    #expect(rawObject["path"] as? String == hostPath)
    #expect(rawObject["type"] as? String == "stdio")
    #expect(
      rawObject["description"] as? String
        == "Downloads Reddit and X videos and copies them to the macOS clipboard."
    )
    #expect(rawObject["allowed_extensions"] as? [String] == ["videopaste@grantwasil"])
    #expect(rawObject["allowed_origins"] == nil)
  }

  @Test func generatesValidChromiumManifestJSONStructure() throws {
    let chromeTarget = try #require(
      NativeHostSetup.supportedBrowsers.first { $0.productRelativePath == "Google/Chrome" }
    )
    let hostPath = "/Applications/VideoPaste.app/Contents/MacOS/VideoPasteNativeHost"

    let manifest = try NativeHostSetup.manifest(
      for: chromeTarget,
      hostExecutablePath: hostPath
    )
    let jsonData = try NativeHostSetup.encodeManifest(manifest)
    let rawObject = try #require(
      JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
    )

    #expect(rawObject["name"] as? String == "com.grantwasil.videopaste")
    #expect(rawObject["path"] as? String == hostPath)
    #expect(rawObject["type"] as? String == "stdio")
    #expect(
      rawObject["allowed_origins"] as? [String] == [
        "chrome-extension://imfheadlgpfgpaiemfciehhbjkbhmjfl/",
        "chrome-extension://okkpnnbniecihdbgfndcnknjeoajbhnf/",
      ]
    )
    #expect(rawObject["allowed_extensions"] == nil)
  }

  @Test func registersOnlyInstalledBrowsersByDefault() throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let appSupport = root.appendingPathComponent("Application Support", isDirectory: true)
    let applications = root.appendingPathComponent("Applications", isDirectory: true)
    let appBundle = try makeAppBundle(in: root, named: "VideoPaste.app")

    // Simulate Zen (in Application Support), Chrome (in Application Support),
    // and Arc (via .app bundle in Applications).
    try FileManager.default.createDirectory(
      at: appSupport.appendingPathComponent("zen", isDirectory: true),
      withIntermediateDirectories: true
    )
    try FileManager.default.createDirectory(
      at: appSupport.appendingPathComponent("Google/Chrome", isDirectory: true),
      withIntermediateDirectories: true
    )
    try FileManager.default.createDirectory(
      at: applications.appendingPathComponent("Arc.app", isDirectory: true),
      withIntermediateDirectories: true
    )

    let setup = NativeHostSetup(
      applicationSupportDirectory: appSupport,
      applicationsDirectories: [applications]
    )

    let initialStatus = setup.registrationStatus(forAppBundleURL: appBundle)
    #expect(initialStatus.installedTargets.count == 3)
    #expect(!initialStatus.isFullyRegisteredForInstalledBrowsers)
    #expect(
      initialStatus.installedTargets.allSatisfy { $0.state == .notRegistered }
    )

    let result = try setup.register(appBundleURL: appBundle)
    #expect(
      Set(result.registeredTargets.map(\.productRelativePath)) == [
        "Mozilla",
        "Google/Chrome",
        "Arc/User Data",
      ]
    )
    #expect(result.manifestURLs.count == 3)
    #expect(result.skippedTargets.count == NativeHostSetup.supportedBrowsers.count - 3)

    // Uninstalled browser directories must not be created.
    let vivaldiPath = appSupport.appendingPathComponent(
      "Vivaldi/NativeMessagingHosts/com.grantwasil.videopaste.json"
    )
    #expect(!FileManager.default.fileExists(atPath: vivaldiPath.path))

    // Verify status is now up to date for all installed browsers.
    let updatedStatus = setup.registrationStatus(forAppBundleURL: appBundle)
    #expect(updatedStatus.isFullyRegisteredForInstalledBrowsers)
    #expect(updatedStatus.registeredTargets.count == 3)
    #expect(updatedStatus.outdatedTargets.isEmpty)
  }

  @Test func registersAllSupportedBrowsersWhenRequested() throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let appSupport = root.appendingPathComponent("Application Support", isDirectory: true)
    let appBundle = try makeAppBundle(in: root, named: "VideoPaste.app")
    let setup = NativeHostSetup(applicationSupportDirectory: appSupport)

    let result = try setup.register(
      appBundleURL: appBundle,
      scope: .allSupportedBrowsers
    )

    #expect(result.registeredTargets.count == NativeHostSetup.supportedBrowsers.count)
    #expect(result.skippedTargets.isEmpty)

    for target in NativeHostSetup.supportedBrowsers {
      let manifestURL = target.manifestFileURL(in: appSupport)
      #expect(FileManager.default.fileExists(atPath: manifestURL.path))
    }
  }

  @Test func detectsOutdatedManifestAndUpdatesWhenAppMoves() throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let appSupport = root.appendingPathComponent("Application Support", isDirectory: true)
    try FileManager.default.createDirectory(
      at: appSupport.appendingPathComponent("Firefox", isDirectory: true),
      withIntermediateDirectories: true
    )
    try FileManager.default.createDirectory(
      at: appSupport.appendingPathComponent("BraveSoftware/Brave-Browser", isDirectory: true),
      withIntermediateDirectories: true
    )

    let firstLocation = root.appendingPathComponent("FirstLocation", isDirectory: true)
    let secondLocation = root.appendingPathComponent("SecondLocation", isDirectory: true)
    let originalApp = try makeAppBundle(in: firstLocation, named: "VideoPaste.app")
    let movedApp = try makeAppBundle(in: secondLocation, named: "VideoPaste.app")

    let setup = NativeHostSetup(applicationSupportDirectory: appSupport)
    let firstResult = try setup.register(appBundleURL: originalApp)
    #expect(firstResult.registeredTargets.count == 2)

    // Status checked against the moved app reports outdated paths.
    let movedStatus = setup.registrationStatus(forAppBundleURL: movedApp)
    #expect(!movedStatus.isFullyRegisteredForInstalledBrowsers)
    #expect(movedStatus.outdatedTargets.count == 2)

    for targetStatus in movedStatus.installedTargets {
      guard case .outdatedPath(_, let registeredPath) = targetStatus.state else {
        Issue.record("Expected outdatedPath state for \(targetStatus.target.displayName)")
        continue
      }
      #expect(registeredPath == firstResult.hostExecutableURL.path)
    }

    // Re-registering from the moved app updates every manifest to the new path.
    let secondResult = try setup.register(appBundleURL: movedApp)
    #expect(secondResult.hostExecutableURL.path != firstResult.hostExecutableURL.path)

    let refreshedStatus = setup.registrationStatus(forAppBundleURL: movedApp)
    #expect(refreshedStatus.isFullyRegisteredForInstalledBrowsers)
    #expect(refreshedStatus.outdatedTargets.isEmpty)

    for manifestURL in secondResult.manifestURLs {
      let data = try Data(contentsOf: manifestURL)
      let manifest = try JSONDecoder().decode(NativeHostManifest.self, from: data)
      #expect(manifest.path == secondResult.hostExecutableURL.path)
    }
  }

  @Test func flagsCorruptedOrIncompleteManifestAsInvalid() throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let appSupport = root.appendingPathComponent("Application Support", isDirectory: true)
    let appBundle = try makeAppBundle(in: root, named: "VideoPaste.app")
    let setup = NativeHostSetup(applicationSupportDirectory: appSupport)

    let chromeTarget = try #require(
      NativeHostSetup.supportedBrowsers.first { $0.productRelativePath == "Google/Chrome" }
    )
    let manifestDirectory = chromeTarget.manifestDirectoryURL(in: appSupport)
    try FileManager.default.createDirectory(
      at: manifestDirectory,
      withIntermediateDirectories: true
    )

    let manifestURL = chromeTarget.manifestFileURL(in: appSupport)
    try Data("not valid json".utf8).write(to: manifestURL)

    let corruptStatus = setup.registrationStatus(forAppBundleURL: appBundle)
    let chromeStatus = try #require(
      corruptStatus.targetStatuses.first { $0.target == chromeTarget }
    )
    #expect(chromeStatus.state == .invalidManifest(manifestURL: manifestURL))
    #expect(!corruptStatus.isFullyRegisteredForInstalledBrowsers)

    // Missing one of the required Chrome extension origins is also invalid.
    let hostURL = try NativeHostSetup.validatedNativeHostExecutableURL(in: appBundle)
    let partialManifest = NativeHostManifest(
      path: hostURL.path,
      allowedOrigins: ["chrome-extension://imfheadlgpfgpaiemfciehhbjkbhmjfl/"]
    )
    try NativeHostSetup.encodeManifest(partialManifest).write(to: manifestURL)

    let partialStatus = setup.registrationStatus(forAppBundleURL: appBundle)
    let partialChromeStatus = try #require(
      partialStatus.targetStatuses.first { $0.target == chromeTarget }
    )
    #expect(partialChromeStatus.state == .invalidManifest(manifestURL: manifestURL))
  }

  @Test func rejectsNonAppBundleMissingExecutableAndInvalidExtensionIDs() throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let appSupport = root.appendingPathComponent("Application Support", isDirectory: true)
    let setup = NativeHostSetup(applicationSupportDirectory: appSupport)

    // Running via `swift run` uses a non-.app build directory.
    let swiftRunDirectory = root.appendingPathComponent("debug", isDirectory: true)
    try FileManager.default.createDirectory(
      at: swiftRunDirectory,
      withIntermediateDirectories: true
    )
    #expect(NativeHostSetup.nativeHostExecutableURL(in: swiftRunDirectory) == nil)
    #expect(throws: NativeHostSetupError.notRunningFromAppBundle(bundleURL: swiftRunDirectory)) {
      try setup.register(appBundleURL: swiftRunDirectory)
    }

    // An .app bundle without VideoPasteNativeHost fails with a clear error.
    let incompleteApp = root.appendingPathComponent("Incomplete.app", isDirectory: true)
    try FileManager.default.createDirectory(at: incompleteApp, withIntermediateDirectories: true)
    let expectedHost =
      incompleteApp
      .appendingPathComponent("Contents/MacOS/VideoPasteNativeHost", isDirectory: false)
      .standardizedFileURL
    #expect(throws: NativeHostSetupError.missingNativeHostExecutable(expectedURL: expectedHost)) {
      try setup.register(appBundleURL: incompleteApp)
    }

    // Invalid Chrome extension IDs are rejected.
    let validApp = try makeAppBundle(in: root, named: "VideoPaste.app")
    #expect(throws: NativeHostSetupError.invalidChromeExtensionID("not-valid")) {
      try setup.register(
        appBundleURL: validApp,
        scope: .allSupportedBrowsers,
        chromeExtensionIDs: ["not-valid"]
      )
    }
  }

  @Test func locatesCLIDependenciesAcrossStandardDirectoriesAndPath() throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let homeDir = root.appendingPathComponent("home", isDirectory: true)
    let localBin = homeDir.appendingPathComponent(".local/bin", isDirectory: true)
    let customPathDir = root.appendingPathComponent("custom-path", isDirectory: true)
    let ignoredDir = root.appendingPathComponent("ignored-dir", isDirectory: true)

    try FileManager.default.createDirectory(at: localBin, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: customPathDir, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(
      at: ignoredDir.appendingPathComponent("yt-dlp", isDirectory: true),
      withIntermediateDirectories: true
    )

    // Non-executable file in first directory should be skipped.
    let nonExecutableYTDLP = ignoredDir.appendingPathComponent("ffmpeg")
    try Data("#!/bin/sh\n".utf8).write(to: nonExecutableYTDLP)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o644],
      ofItemAtPath: nonExecutableYTDLP.path
    )

    let ytdlpURL = localBin.appendingPathComponent("yt-dlp")
    try makeExecutable(at: ytdlpURL)

    let ffmpegURL = customPathDir.appendingPathComponent("ffmpeg")
    try makeExecutable(at: ffmpegURL)

    let foundYTDLP = NativeHostSetup.locateYTDLP(
      searchDirectories: [ignoredDir.path, "~/.local/bin"],
      environmentPath: customPathDir.path,
      homeDirectory: homeDir
    )
    #expect(foundYTDLP?.path == ytdlpURL.standardizedFileURL.path)

    let foundFFmpeg = NativeHostSetup.locateFFmpeg(
      searchDirectories: [ignoredDir.path, "~/.local/bin"],
      environmentPath: customPathDir.path,
      homeDirectory: homeDir
    )
    #expect(foundFFmpeg?.path == ffmpegURL.standardizedFileURL.path)

    let missingTool = NativeHostSetup.locateExecutable(
      named: "definitely-not-installed-tool",
      searchDirectories: [ignoredDir.path, "~/.local/bin"],
      environmentPath: customPathDir.path,
      homeDirectory: homeDir
    )
    #expect(missingTool == nil)
  }

  private func makeTemporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("videopaste-setup-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory
  }

  private func makeAppBundle(in parentDirectory: URL, named name: String) throws -> URL {
    let appURL = parentDirectory.appendingPathComponent(name, isDirectory: true)
    let macOSDir = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
    try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
    let hostURL = macOSDir.appendingPathComponent(NativeHostSetup.nativeHostExecutableName)
    try makeExecutable(at: hostURL)
    return appURL
  }

  private func makeExecutable(at url: URL) throws {
    try Data("#!/bin/sh\nexit 0\n".utf8).write(to: url)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o755],
      ofItemAtPath: url.path
    )
  }
}
