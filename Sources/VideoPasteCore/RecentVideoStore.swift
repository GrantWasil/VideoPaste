import Darwin
import Foundation

public struct RecentVideo: Codable, Equatable, Identifiable, Sendable {
  public let id: UUID
  public let fileURL: URL
  public let byteCount: Int64
  public let downloadedAt: Date

  public init(
    id: UUID = UUID(),
    fileURL: URL,
    byteCount: Int64,
    downloadedAt: Date = Date()
  ) {
    self.id = id
    self.fileURL = fileURL
    self.byteCount = byteCount
    self.downloadedAt = downloadedAt
  }
}

public struct RecentVideoStore: Sendable {
  public static let historyDidChangeNotification = Notification.Name(
    "com.grantwasil.videopaste.recentVideosDidChange"
  )

  public let historyFileURL: URL
  public let maximumCount: Int

  private var lockFileURL: URL {
    historyFileURL.appendingPathExtension("lock")
  }

  public init(
    historyFileURL: URL? = nil,
    maximumCount: Int = 5
  ) throws {
    if let historyFileURL {
      self.historyFileURL = historyFileURL
    } else {
      self.historyFileURL = try Self.defaultHistoryFileURL()
    }
    self.maximumCount = max(1, maximumCount)
  }

  public func load() throws -> [RecentVideo] {
    let fileManager = FileManager.default
    guard
      fileManager.fileExists(atPath: historyFileURL.path)
        || fileManager.fileExists(atPath: lockFileURL.path)
    else {
      return []
    }

    return try withFileLock(exclusive: false) {
      try loadUnlocked()
    }
  }

  @discardableResult
  public func record(
    _ video: DownloadedVideo,
    downloadedAt: Date = Date()
  ) throws -> [RecentVideo] {
    try withFileLock(exclusive: true) {
      var videos = try loadUnlocked()
      let standardizedURL = video.fileURL.standardizedFileURL

      videos.removeAll {
        $0.fileURL.standardizedFileURL == standardizedURL
      }
      videos.insert(
        RecentVideo(
          fileURL: video.fileURL,
          byteCount: video.byteCount,
          downloadedAt: downloadedAt
        ),
        at: 0
      )
      videos = Array(videos.prefix(maximumCount))
      try saveUnlocked(videos)
      return videos
    }
  }

  @discardableResult
  public func remove(id: RecentVideo.ID) throws -> [RecentVideo] {
    try withFileLock(exclusive: true) {
      var videos = try loadUnlocked()
      videos.removeAll { $0.id == id }
      try saveUnlocked(videos)
      return videos
    }
  }

  private func loadUnlocked() throws -> [RecentVideo] {
    let fileManager = FileManager.default
    guard fileManager.fileExists(atPath: historyFileURL.path) else {
      return []
    }

    let data = try Data(contentsOf: historyFileURL)
    return
      try JSONDecoder()
      .decode([RecentVideo].self, from: data)
      .filter { fileManager.fileExists(atPath: $0.fileURL.path) }
      .sorted { $0.downloadedAt > $1.downloadedAt }
      .prefix(maximumCount)
      .map { $0 }
  }

  private func saveUnlocked(_ videos: [RecentVideo]) throws {
    try FileManager.default.createDirectory(
      at: historyFileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(videos).write(to: historyFileURL, options: .atomic)
  }

  private func withFileLock<T>(
    exclusive: Bool,
    _ body: () throws -> T
  ) throws -> T {
    try FileManager.default.createDirectory(
      at: lockFileURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )

    let descriptor = Darwin.open(
      lockFileURL.path,
      O_CREAT | O_RDWR | O_CLOEXEC,
      S_IRUSR | S_IWUSR
    )
    guard descriptor >= 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    defer {
      _ = flock(descriptor, LOCK_UN)
      _ = close(descriptor)
    }

    let lockOperation = exclusive ? LOCK_EX : LOCK_SH
    while flock(descriptor, lockOperation) != 0 {
      if errno == EINTR {
        continue
      }
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    return try body()
  }

  private static func defaultHistoryFileURL() throws -> URL {
    guard
      let applicationSupportDirectory = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first
    else {
      throw CocoaError(.fileNoSuchFile)
    }

    return
      applicationSupportDirectory
      .appendingPathComponent("VideoPaste", isDirectory: true)
      .appendingPathComponent("recent-videos.json", isDirectory: false)
  }
}
