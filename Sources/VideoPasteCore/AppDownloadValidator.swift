import Foundation

public enum AppDownloadValidationError: LocalizedError, Equatable, Sendable {
  case redditPostLinkUnsupported

  public var errorDescription: String? {
    switch self {
    case .redditPostLinkUnsupported:
      return
        "Reddit post links can’t be downloaded in the Mac app. Copy the video using the VideoPaste browser button on Reddit, or paste a v.redd.it media URL."
    }
  }
}

public enum AppDownloadValidator {
  private static let directVideoExtensions: Set<String> = ["mp4", "mov"]

  public static func validatedURL(from input: String) throws -> URL {
    let url = try VideoDownloader.parsedURL(from: input)
    try validate(url)
    return url
  }

  public static func validate(_ url: URL) throws {
    if isRedditPostHost(url) {
      throw AppDownloadValidationError.redditPostLinkUnsupported
    }

    guard VideoDownloader.isSupportedSourceURL(url) || isDirectMediaURL(url) else {
      throw VideoDownloadError.unsupportedURL
    }
  }

  public static func isRedditPostHost(_ url: URL) -> Bool {
    guard let host = url.host?.lowercased() else {
      return false
    }
    return host == "reddit.com" || host.hasSuffix(".reddit.com")
  }

  public static func isDirectMediaURL(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(),
      scheme == "https" || scheme == "http"
    else {
      return false
    }
    return directVideoExtensions.contains(url.pathExtension.lowercased())
  }
}
