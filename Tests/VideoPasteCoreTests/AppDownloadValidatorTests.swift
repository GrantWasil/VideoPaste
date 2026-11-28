import Foundation
import Testing

@testable import VideoPasteCore

@Suite("AppDownloadValidator")
struct AppDownloadValidatorTests {
  @Test(
    "Accepts Reddit media URLs, X/Twitter post links, and direct MP4/MOV links",
    arguments: [
      "https://v.redd.it/sb1bhrydqu0i1",
      "https://v.redd.it/sb1bhrydqu0i1/HLSPlaylist.m3u8?a=1765432100%2Csig&v=1",
      "https://cf.v.redd.it/sb1bhrydqu0i1/DASH_720.mp4",
      "https://packaged-media.redd.it/example/pb/m2-res_854p.mp4?s=signed",
      "https://preview.redd.it/abc123.gif?width=480&format=mp4&s=signature",
      "https://x.com/videopaste/status/1800000000000000000",
      "https://mobile.twitter.com/i/web/status/1800000000000000000",
      "https://cdn.example.com/videos/clip.mp4",
      "https://cdn.example.com/videos/clip.MOV?download=1",
      "http://example.com/sample.mp4",
    ]
  )
  func acceptsSupportedMacAppURLs(_ rawURL: String) throws {
    let url = try AppDownloadValidator.validatedURL(from: rawURL)
    #expect(url.absoluteString == rawURL)
  }

  @Test(
    "Rejects Reddit post links with an actionable browser-button error",
    arguments: [
      "https://www.reddit.com/r/videos/comments/example/post/",
      "https://old.reddit.com/r/videos/comments/example/post/",
      "https://sh.reddit.com/r/videos/comments/example/post/",
      "https://reddit.com/r/videos/comments/example/post/",
      "https://REDDIT.COM/comments/example/",
    ]
  )
  func rejectsRedditPostLinks(_ rawURL: String) {
    #expect(throws: AppDownloadValidationError.redditPostLinkUnsupported) {
      _ = try AppDownloadValidator.validatedURL(from: rawURL)
    }
  }

  @Test(
    "Rejects unsupported non-video web pages with VideoDownloadError.unsupportedURL",
    arguments: [
      "https://example.com/watch?v=123",
      "https://youtube.com/watch?v=dQw4w9WgXcQ",
      "https://x.com/home",
      "https://notreddit.com/r/videos/comments/example/post/",
      "ftp://example.com/video.mp4",
    ]
  )
  func rejectsUnsupportedURLs(_ rawURL: String) {
    do {
      _ = try AppDownloadValidator.validatedURL(from: rawURL)
      Issue.record("Expected unsupportedURL error for \(rawURL)")
    } catch VideoDownloadError.unsupportedURL {
      // Expected
    } catch {
      Issue.record("Unexpected error for \(rawURL): \(error)")
    }
  }

  @Test("Rejects file URLs passed directly to validate(_:)")
  func rejectsDirectFileURLValidation() throws {
    let fileURL = try #require(URL(string: "file:///tmp/video.mp4"))
    do {
      try AppDownloadValidator.validate(fileURL)
      Issue.record("Expected unsupportedURL error for file URL")
    } catch VideoDownloadError.unsupportedURL {
      // Expected
    } catch {
      Issue.record("Unexpected error: \(error)")
    }
  }

  @Test(
    "Rejects malformed or hostless input with VideoDownloadError.invalidURL",
    arguments: [
      "not a web address",
      "file:///tmp/video.mp4",
    ]
  )
  func rejectsMalformedInput(_ rawInput: String) {
    do {
      _ = try AppDownloadValidator.validatedURL(from: rawInput)
      Issue.record("Expected invalidURL error for \(rawInput)")
    } catch VideoDownloadError.invalidURL {
      // Expected
    } catch {
      Issue.record("Unexpected error for \(rawInput): \(error)")
    }
  }
}
