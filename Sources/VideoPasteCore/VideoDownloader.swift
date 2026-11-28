import Foundation

public struct DownloadedVideo: Sendable {
  public let fileURL: URL
  public let byteCount: Int64

  public init(fileURL: URL, byteCount: Int64) {
    self.fileURL = fileURL
    self.byteCount = byteCount
  }
}

public enum VideoDownloadError: LocalizedError, Equatable, Sendable {
  case invalidURL
  case unsupportedURL
  case downloaderUnavailable
  case ffmpegUnavailable
  case badServerResponse
  case serverRejected(Int)
  case emptyDownload
  case privatePost
  case authenticationRequired
  case unavailablePost
  case noVideo
  case timedOut
  case helperFailed(String)
  case outputMissing

  public var errorDescription: String? {
    switch self {
    case .invalidURL:
      return "That doesn’t look like a complete web address."
    case .unsupportedURL:
      return "Please paste an http:// or https:// Reddit or X link."
    case .downloaderUnavailable:
      return """
        VideoPaste needs yt-dlp to download Reddit and X video. Install it \
        by running “brew install yt-dlp” in Terminal, then try again.
        """
    case .ffmpegUnavailable:
      return """
        VideoPaste needs ffmpeg to merge video and audio. Install it by \
        running “brew install ffmpeg” in Terminal, then try again.
        """
    case .badServerResponse:
      return "The video host returned an unreadable response."
    case .serverRejected(let statusCode):
      if Self.linkIsGone(httpStatus: statusCode) {
        return
          "This video link has expired or is unavailable. Copy a fresh video address and try again."
      }
      return "The video host rejected the download (HTTP \(statusCode))."
    case .emptyDownload:
      return "The video host returned an empty video file."
    case .privatePost:
      return "This post is private. VideoPaste can only download public posts."
    case .authenticationRequired:
      return
        "This post requires a signed-in account. VideoPaste only downloads public posts without using browser cookies."
    case .unavailablePost:
      return "This post is unavailable or has been deleted."
    case .noVideo:
      return "This post doesn’t contain a supported video."
    case .timedOut:
      return "The video download timed out. Please try again."
    case .helperFailed(let message):
      return message
    case .outputMissing:
      return "The download finished, but the video file could not be found."
    }
  }
}

extension VideoDownloadError {
  /// Whether a video host's rejection means the link has expired or is
  /// gone. Any other rejection is one a retry might fix.
  private static func linkIsGone(httpStatus: Int) -> Bool {
    httpStatus == 403 || httpStatus == 404
  }

  /// The stable code the helper sends to the browser for this failure.
  public var code: NativeErrorCode {
    switch self {
    case .privatePost:
      return .privatePost
    case .authenticationRequired:
      return .loginRequired
    case .noVideo:
      return .noVideo
    case .unavailablePost:
      return .unavailable
    case .serverRejected(let statusCode):
      return Self.linkIsGone(httpStatus: statusCode) ? .unavailable : .failed
    case .downloaderUnavailable:
      return .ytdlpMissing
    case .ffmpegUnavailable:
      return .ffmpegMissing
    case .timedOut, .invalidURL, .unsupportedURL, .badServerResponse, .emptyDownload,
      .helperFailed, .outputMissing:
      return .failed
    }
  }
}

/// How a post link or media URL is fetched.
enum DownloadRoute: Equatable {
  /// The URL is a complete video file, fetched as it is.
  case directFile(URL)
  /// The URL is handed to `yt-dlp`.
  case ytdlp(URL)
}

public enum VideoDownloader {
  public static func parsedURL(from input: String) throws -> URL {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed), url.host != nil else {
      throw VideoDownloadError.invalidURL
    }
    guard url.scheme == "https" || url.scheme == "http" else {
      throw VideoDownloadError.unsupportedURL
    }
    return url
  }

  private static func isDirectVideoURL(_ url: URL) -> Bool {
    let host = url.host?.lowercased() ?? ""
    let pathExtension = url.pathExtension.lowercased()

    return pathExtension == "mp4"
      || pathExtension == "mov"
      || host == "packaged-media.redd.it"
      || isRedditFileServedAsMP4(url)
  }

  /// A GIF post plays one complete, silent MP4 from a Reddit host other than
  /// the video host. Its path ends in `.gif`; only the query says the file
  /// is an MP4 (`preview.redd.it/<id>.gif?format=mp4&s=…`).
  private static func isRedditFileServedAsMP4(_ url: URL) -> Bool {
    guard let host = url.host?.lowercased(),
      host == "redd.it" || host.hasSuffix(".redd.it"),
      !isRedditVideoHost(host)
    else {
      return false
    }

    let format = URLComponents(url: url, resolvingAgainstBaseURL: false)?
      .queryItems?
      .first { $0.name == "format" }?
      .value
    return format?.lowercased() == "mp4"
  }

  static func route(for link: URL) -> DownloadRoute {
    // Repair first: a rendition file ends in `.mp4`, and fetched as a file it
    // is a silent video.
    let repairedURL = repairedRedditVideoURL(link)
    return isDirectVideoURL(repairedURL)
      ? .directFile(repairedURL)
      : .ytdlp(repairedURL)
  }

  /// Rewrites a link on Reddit's video host that cannot be downloaded whole
  /// into that video's unsigned HLS manifest URL on the same host. A bare `v.redd.it/<id>` link redirects
  /// to the post, which Reddit only shows to signed-in accounts. A single
  /// rendition (`DASH_480.mp4`, `CMAF_720.mp4`, `HLS_720.m3u8`) holds picture
  /// or sound but never both. A manifest URL for the whole video, and a link
  /// on any other host, comes back untouched.
  private static func repairedRedditVideoURL(_ url: URL) -> URL {
    guard let host = url.host?.lowercased(), isRedditVideoHost(host) else {
      return url
    }

    let pathComponents = url.path
      .split(separator: "/", omittingEmptySubsequences: true)
    guard let videoID = pathComponents.first else {
      return url
    }

    let fileExtension = url.pathExtension.lowercased()
    let isManifest = fileExtension == "m3u8" || fileExtension == "mpd"
    if isManifest, !namesSingleRendition(pathComponents.last ?? "") {
      return url
    }

    var manifest = URLComponents()
    manifest.scheme = "https"
    manifest.host = host
    manifest.path = "/\(videoID)/HLSPlaylist.m3u8"
    return manifest.url ?? url
  }

  /// Whether `host`, in lowercase, serves Reddit-hosted video: `v.redd.it`
  /// or one of its subdomains, such as `cf.v.redd.it`.
  private static func isRedditVideoHost(_ host: String) -> Bool {
    host == "v.redd.it" || host.hasSuffix(".v.redd.it")
  }

  /// Whether a file on Reddit's video host is one rendition of a video
  /// rather than the whole of it, whatever its extension.
  private static func namesSingleRendition(
    _ fileName: some StringProtocol
  ) -> Bool {
    let name = fileName.uppercased()
    return ["HLS_", "DASH_", "CMAF_"].contains { name.hasPrefix($0) }
  }

  public static func isSupportedSourceURL(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(),
      scheme == "https" || scheme == "http"
    else {
      return false
    }

    let host = url.host?.lowercased() ?? ""

    if host == "redd.it"
      || host.hasSuffix(".redd.it")
      || host == "reddit.com"
      || host.hasSuffix(".reddit.com")
    {
      return true
    }

    return parseXStatusURL(url) != nil
  }

  private static let supportedXHosts: Set<String> = [
    "x.com",
    "www.x.com",
    "m.x.com",
    "mobile.x.com",
    "twitter.com",
    "www.twitter.com",
    "m.twitter.com",
    "mobile.twitter.com",
  ]

  private static func parseXStatusURL(_ url: URL) -> (postID: Substring, videoIndex: Int?)? {
    guard let scheme = url.scheme?.lowercased(),
      scheme == "https" || scheme == "http"
    else {
      return nil
    }

    let host = url.host?.lowercased() ?? ""
    guard supportedXHosts.contains(host) else {
      return nil
    }

    let pathComponents = url.path
      .split(separator: "/", omittingEmptySubsequences: true)

    let postIDIndex: Int
    if pathComponents.count >= 3,
      isXUsername(pathComponents[0]),
      pathComponents[1].lowercased() == "status"
    {
      postIDIndex = 2
    } else if pathComponents.count >= 4,
      pathComponents[0].lowercased() == "i",
      pathComponents[1].lowercased() == "web",
      pathComponents[2].lowercased() == "status"
    {
      postIDIndex = 3
    } else {
      return nil
    }

    let postID = pathComponents[postIDIndex]
    guard !postID.isEmpty, postID.utf8.allSatisfy({ (48...57).contains($0) }) else {
      return nil
    }

    var videoIndex: Int?
    if pathComponents.count >= postIDIndex + 3,
      pathComponents[postIDIndex + 1].lowercased() == "video"
    {
      let rawIndex = pathComponents[postIDIndex + 2]
      if !rawIndex.isEmpty,
        rawIndex.utf8.allSatisfy({ (48...57).contains($0) }),
        let parsed = Int(rawIndex),
        parsed >= 1
      {
        videoIndex = parsed
      }
    }

    return (postID: postID, videoIndex: videoIndex)
  }

  static func helperError(from errorOutput: String) -> VideoDownloadError {
    let normalized = errorOutput.lowercased()

    if normalized.contains("ffmpeg and ffprobe not found")
      || normalized.contains("ffprobe and ffmpeg not found")
      || normalized.contains("ffmpeg not found")
      || normalized.contains("ffmpeg is not installed")
      || normalized.contains("please install ffmpeg")
    {
      return .ffmpegUnavailable
    }

    if normalized.contains("account is protected")
      || normalized.contains("not authorized to view")
      || normalized.contains("not authorised to view")
      || normalized.contains("private post")
      || normalized.contains("private tweet")
    {
      return .privatePost
    }

    if normalized.contains("login required")
      || normalized.contains("authentication required")
      || normalized.contains("requires authentication")
      || normalized.contains("cookies-from-browser")
    {
      return .authenticationRequired
    }

    if normalized.contains("no video could be found")
      || normalized.contains("does not contain a video")
      || normalized.contains("doesn't contain a video")
      || normalized.contains("no downloadable video")
    {
      return .noVideo
    }

    if normalized.contains("unavailable")
      || normalized.contains("has been deleted")
      || normalized.contains("does not exist")
      || normalized.contains("tweet not found")
      || normalized.contains("post not found")
      || normalized.contains("status not found")
    {
      return .unavailablePost
    }

    let lines =
      errorOutput
      .split(whereSeparator: \.isNewline)
      .map {
        String($0).trimmingCharacters(in: .whitespacesAndNewlines)
      }
      .filter { !$0.isEmpty }
    let usefulMessage =
      lines.last(where: {
        $0.localizedCaseInsensitiveContains("error:")
      })
      ?? lines.last
      ?? "Video post download failed."

    return .helperFailed(usefulMessage)
  }

  private static func isXUsername(_ value: Substring) -> Bool {
    guard (1...15).contains(value.utf8.count) else {
      return false
    }

    return value.utf8.allSatisfy {
      (48...57).contains($0)
        || (65...90).contains($0)
        || (97...122).contains($0)
        || $0 == 95
    }
  }

  static let defaultYTDLPTimeout: Duration = .seconds(120)

  static func ytdlpArguments(
    sourceURL: URL,
    outputTemplate: String
  ) -> [String] {
    let playlistItem = parseXStatusURL(sourceURL)?.videoIndex.map(String.init) ?? "1"
    return [
      // Keep downloads public-only even when the user has a yt-dlp config.
      "--ignore-config",
      "--no-cookies",
      "--no-cookies-from-browser",
      "--no-playlist",
      // X multi-video posts can still expand without an explicit item cap.
      "--playlist-items", playlistItem,
      "--no-progress",
      "--merge-output-format", "mp4",
      "--remux-video", "mp4",
      "--print", "after_move:filepath",
      "--output", outputTemplate,
      sourceURL.absoluteString,
    ]
  }

  public static func download(
    from sourceURL: URL,
    outputDirectory: URL? = nil
  ) async throws -> DownloadedVideo {
    let directory = try outputDirectory ?? defaultOutputDirectory()

    switch route(for: sourceURL) {
    case .directFile(let fileURL):
      return try await downloadDirectly(from: fileURL, into: directory)
    case .ytdlp(let link):
      guard let helperURL = locateYTDLP() else {
        throw VideoDownloadError.downloaderUnavailable
      }

      return try await downloadWithYTDLP(
        from: link,
        into: directory,
        helperURL: helperURL
      )
    }
  }

  public static func defaultOutputDirectory() throws -> URL {
    let fileManager = FileManager.default
    guard
      let downloadsDirectory = fileManager.urls(
        for: .downloadsDirectory,
        in: .userDomainMask
      ).first
    else {
      throw VideoDownloadError.outputMissing
    }

    let directory = downloadsDirectory.appendingPathComponent(
      "VideoPaste",
      isDirectory: true
    )
    try fileManager.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    return directory
  }

  private static func downloadDirectly(
    from sourceURL: URL,
    into outputDirectory: URL
  ) async throws -> DownloadedVideo {
    try FileManager.default.createDirectory(
      at: outputDirectory,
      withIntermediateDirectories: true
    )

    var request = URLRequest(url: sourceURL)
    request.timeoutInterval = 90
    request.setValue(
      "Mozilla/5.0 (Macintosh; Intel Mac OS X) VideoPaste/1.0",
      forHTTPHeaderField: "User-Agent"
    )

    let (temporaryURL, response) = try await URLSession.shared.download(for: request)

    guard let httpResponse = response as? HTTPURLResponse else {
      throw VideoDownloadError.badServerResponse
    }
    guard (200..<300).contains(httpResponse.statusCode) else {
      throw VideoDownloadError.serverRejected(httpResponse.statusCode)
    }

    let values = try temporaryURL.resourceValues(forKeys: [.fileSizeKey])
    let fileSize = Int64(values.fileSize ?? 0)
    guard fileSize > 0 else {
      throw VideoDownloadError.emptyDownload
    }

    let destination = uniqueDestination(in: outputDirectory)
    try FileManager.default.moveItem(at: temporaryURL, to: destination)

    return DownloadedVideo(fileURL: destination, byteCount: fileSize)
  }

  static func downloadWithYTDLP(
    from sourceURL: URL,
    into outputDirectory: URL,
    helperURL: URL,
    timeout: Duration = defaultYTDLPTimeout
  ) async throws -> DownloadedVideo {
    try Task.checkCancellation()
    try FileManager.default.createDirectory(
      at: outputDirectory,
      withIntermediateDirectories: true
    )

    let baseName = timestampedBaseName()
    let outputTemplate =
      outputDirectory
      .appendingPathComponent("\(baseName).%(ext)s")
      .path

    let process = Process()
    let standardOutput = Pipe()
    let standardError = Pipe()

    process.executableURL = helperURL
    process.arguments = ytdlpArguments(
      sourceURL: sourceURL,
      outputTemplate: outputTemplate
    )
    process.standardOutput = standardOutput
    process.standardError = standardError
    process.currentDirectoryURL = outputDirectory

    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = toolSearchDirectories(
      environmentPath: environment["PATH"]
    ).joined(separator: ":")
    process.environment = environment

    let controller = RunningProcessController(process: process)
    let result = try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        controller.start(
          standardOutput: standardOutput,
          standardError: standardError,
          timeout: timeout,
          continuation: continuation
        )
      }
    } onCancel: {
      controller.cancel()
    }

    let output = String(decoding: result.stdout, as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let errorOutput = String(decoding: result.stderr, as: UTF8.self)
      .trimmingCharacters(in: .whitespacesAndNewlines)

    guard result.terminationStatus == 0 else {
      throw helperError(from: errorOutput)
    }

    let printedPath =
      output
      .split(separator: "\n")
      .last
      .map(String.init)
    let candidate = printedPath.map {
      URL(fileURLWithPath: $0, isDirectory: false)
    }

    let finalURL: URL
    if let candidate, FileManager.default.fileExists(atPath: candidate.path) {
      finalURL = candidate
    } else {
      let files = try FileManager.default.contentsOfDirectory(
        at: outputDirectory,
        includingPropertiesForKeys: [.fileSizeKey],
        options: [.skipsHiddenFiles]
      )
      guard
        let matchingFile = files.first(where: {
          $0.lastPathComponent.hasPrefix(baseName)
        })
      else {
        throw VideoDownloadError.outputMissing
      }
      finalURL = matchingFile
    }

    let values = try finalURL.resourceValues(forKeys: [.fileSizeKey])
    let fileSize = Int64(values.fileSize ?? 0)
    guard fileSize > 0 else {
      throw VideoDownloadError.emptyDownload
    }

    return DownloadedVideo(fileURL: finalURL, byteCount: fileSize)
  }

  static func toolSearchDirectories(
    environmentPath: String? = ProcessInfo.processInfo.environment["PATH"],
    homeDirectoryPath: String = FileManager.default.homeDirectoryForCurrentUser.path
  ) -> [String] {
    let defaultDirectories = [
      "/opt/homebrew/bin",
      "/usr/local/bin",
      "/opt/local/bin",
      URL(fileURLWithPath: homeDirectoryPath)
        .appendingPathComponent(".local/bin", isDirectory: true)
        .path,
    ]
    let environmentDirectories = (environmentPath ?? "")
      .split(separator: ":")
      .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
      .map { ($0 as NSString).expandingTildeInPath }
    let systemDirectories = [
      "/usr/bin",
      "/bin",
      "/usr/sbin",
      "/sbin",
    ]

    var seen = Set<String>()
    var directories: [String] = []
    for rawDirectory in defaultDirectories + environmentDirectories + systemDirectories {
      let normalized =
        rawDirectory.count > 1 && rawDirectory.hasSuffix("/")
        ? String(rawDirectory.dropLast())
        : rawDirectory
      if seen.insert(normalized).inserted {
        directories.append(normalized)
      }
    }
    return directories
  }

  static func locateYTDLP(
    searchDirectories: [String] = toolSearchDirectories(),
    fileManager: FileManager = .default
  ) -> URL? {
    searchDirectories
      .map { URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent("yt-dlp") }
      .first { fileManager.isExecutableFile(atPath: $0.path) }
  }

  private static func uniqueDestination(in directory: URL) -> URL {
    let fileManager = FileManager.default
    let baseName = timestampedBaseName()
    var destination = directory.appendingPathComponent("\(baseName).mp4")
    var suffix = 2

    while fileManager.fileExists(atPath: destination.path) {
      destination = directory.appendingPathComponent(
        "\(baseName)-\(suffix).mp4"
      )
      suffix += 1
    }

    return destination
  }

  static func timestampedBaseName(date: Date = Date()) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd-HHmmss"
    let uniqueToken = String(UUID().uuidString.prefix(6)).lowercased()
    return "videopaste-video-\(formatter.string(from: date))-\(uniqueToken)"
  }
}

private struct ProcessResult: Sendable {
  let terminationStatus: Int32
  let stdout: Data
  let stderr: Data
}

private final class DataBox: @unchecked Sendable {
  var data = Data()
}

private final class RunningProcessController: @unchecked Sendable {
  private let lock = NSLock()
  private let process: Process
  private var continuation: CheckedContinuation<ProcessResult, Error>?
  private var timeoutTimer: DispatchSourceTimer?
  private var isStarted = false
  private var isFinished = false
  private var isCancelled = false

  init(process: Process) {
    self.process = process
  }

  deinit {
    timeoutTimer?.cancel()
  }

  func start(
    standardOutput: Pipe,
    standardError: Pipe,
    timeout: Duration,
    continuation: CheckedContinuation<ProcessResult, Error>
  ) {
    let group = DispatchGroup()

    lock.lock()
    if isCancelled {
      isFinished = true
      lock.unlock()
      continuation.resume(throwing: CancellationError())
      return
    }

    self.continuation = continuation
    group.enter()
    process.terminationHandler = { _ in
      group.leave()
    }

    do {
      try process.run()
    } catch {
      process.terminationHandler = nil
      self.continuation = nil
      isFinished = true
      lock.unlock()
      group.leave()
      continuation.resume(
        throwing: VideoDownloadError.helperFailed(
          "yt-dlp could not start: \(error.localizedDescription)"
        )
      )
      return
    }

    isStarted = true
    let timer = DispatchSource.makeTimerSource(
      queue: DispatchQueue.global(qos: .utility)
    )
    timer.schedule(deadline: .now() + Self.dispatchTimeout(for: timeout))
    timer.setEventHandler { [weak self] in
      self?.handleTimeout()
    }
    timeoutTimer = timer
    timer.resume()
    lock.unlock()

    let stdoutBox = DataBox()
    let stderrBox = DataBox()

    group.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      stdoutBox.data = (try? standardOutput.fileHandleForReading.readToEnd()) ?? Data()
      group.leave()
    }

    group.enter()
    DispatchQueue.global(qos: .userInitiated).async {
      stderrBox.data = (try? standardError.fileHandleForReading.readToEnd()) ?? Data()
      group.leave()
    }

    group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
      self.handleCompletion(stdout: stdoutBox.data, stderr: stderrBox.data)
    }
  }

  func cancel() {
    terminate(with: CancellationError())
  }

  private func handleTimeout() {
    terminate(with: VideoDownloadError.timedOut)
  }

  private func terminate(with error: Error) {
    lock.lock()
    if error is CancellationError {
      isCancelled = true
    }
    guard !isFinished else {
      lock.unlock()
      return
    }
    isFinished = true
    let continuation = self.continuation
    self.continuation = nil
    let timer = self.timeoutTimer
    self.timeoutTimer = nil
    let shouldTerminate = isStarted
    lock.unlock()

    timer?.cancel()
    if shouldTerminate, process.isRunning {
      process.terminate()
    }
    continuation?.resume(throwing: error)
  }

  private func handleCompletion(stdout: Data, stderr: Data) {
    lock.lock()
    guard !isFinished else {
      lock.unlock()
      return
    }
    isFinished = true
    let continuation = self.continuation
    self.continuation = nil
    let timer = self.timeoutTimer
    self.timeoutTimer = nil
    lock.unlock()

    timer?.cancel()
    continuation?.resume(
      returning: ProcessResult(
        terminationStatus: process.terminationStatus,
        stdout: stdout,
        stderr: stderr
      )
    )
  }

  private static func dispatchTimeout(
    for duration: Duration
  ) -> DispatchTimeInterval {
    let (seconds, attoseconds) = duration.components
    let clampedSeconds = max(0, seconds)
    let milliseconds =
      clampedSeconds * 1_000 + max(0, attoseconds) / 1_000_000_000_000_000
    return .milliseconds(Int(min(milliseconds, Int64(Int.max))))
  }
}
