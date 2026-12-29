import Foundation
import Testing

@testable import SwiftUIMath

struct ValidatedBodyTests {
  private let limits = Math.BodyLimits(
    maximumUTF16Length: 16_384, maximumDepth: 64, maximumParserSteps: 65_536
  )

  private func body(_ source: String, limits custom: Math.BodyLimits? = nil) throws
    -> Math.ValidatedBody
  {
    let result = try Math.validateBody(source, limits: custom ?? limits)
    guard case .valid(let value) = result else {
      Issue.record("Expected a validated body: \(source)")
      throw Math.BodyConfigurationError.invalidLimits
    }
    return value
  }

  @Test func successfulValidationPreservesExactAuthoredBytesAndLimits() throws {
    let source = "x% comment🙂\r\n+y"
    let value = try body(source)
    #expect(Array(value.source.utf8) == Array(source.utf8))
    #expect(value.limits == limits)
  }

  @Test func failuresRetainTheirExistingCategoryAndSourceCursor() throws {
    guard case .invalid(let diagnostic) = try Math.validateBody(#"\sqrt[}"#, limits: limits) else {
      Issue.record("Expected malformed body")
      return
    }
    #expect(diagnostic.error.code == .mismatchedBraces)
    #expect(diagnostic.utf16Offset == 7)
    let small = Math.BodyLimits(maximumUTF16Length: 1, maximumDepth: 1, maximumParserSteps: 1)
    guard case .resourceLimit(.inputLength) = try Math.validateBody("xy", limits: small) else {
      Issue.record("Expected input resource limit")
      return
    }
    #expect(throws: Math.BodyConfigurationError.invalidLimits) {
      try Math.validateBody(
        "x", limits: .init(maximumUTF16Length: 0, maximumDepth: 1, maximumParserSteps: 1))
    }
  }

  @Test func tokenAndInputIdentityUseExactUTF8InsteadOfCanonicalStringEquality() throws {
    let composed = "\\text{é}"
    let decomposed = "\\text{e\u{301}}"
    #expect(composed == decomposed)
    let first = try body(composed)
    let second = try body(decomposed)
    #expect(first != second)
    #expect(Set([first, second]).count == 2)
    #expect(Set([Math.RenderInput.automatic(composed), .automatic(decomposed)]).count == 2)
    let repeated = try body(composed)
    #expect(first == repeated)
    #expect(Set([first, repeated]).count == 1)
  }

  @Test func limitsAndParsingModeArePartOfRenderIdentity() throws {
    let value = try body("$x$")
    let narrower = try body(
      "$x$", limits: .init(maximumUTF16Length: 1_024, maximumDepth: 8, maximumParserSteps: 256))
    #expect(value != narrower)
    let automatic = Math.RenderInput.automatic(value.source)
    let raw = Math.RenderInput.body(value)
    #expect(automatic != raw)
    #expect(Set([automatic, raw, .body(narrower)]).count == 3)
    let automaticList = try #require(automatic.parsedAtomList())
    let rawList = try #require(raw.parsedAtomList())
    #expect(automaticList.atoms.first?.type == .style)
    #expect(rawList.atoms.first?.type != .style)
  }

  @Test func bodyModeRetainsCommentAndDelimiterSemanticsOnEveryReparse() throws {
    let input = try Math.RenderInput.body(body("x% ignored\r\n+y"))
    for _ in 0..<3 {
      #expect(Math.Parser.atomListToString(input.parsedAtomList()) == "x+y")
    }
  }

  @Test(arguments: [
    ("α^2", #"\alpha^2"#), ("β+γ=δ", #"\beta+\gamma=\delta"#),
    ("1≤2", #"1\leq2"#), ("Ω", #"\Omega"#), ("x_π", #"x_\pi"#),
    ("α%β\r\n+φ", #"\alpha+\varphi"#), ("x≠y≥z", #"x\neq y\geq z"#),
    ("α^2+β^2=γ^2", #"\alpha^2+\beta^2=\gamma^2"#),
  ])
  func unicodeMathUsesTheCommandAtoms(source: String, command: String) throws {
    let raw = try body(source)
    #expect(raw.source.utf8.elementsEqual(source.utf8))
    let comparison = try Math.RenderInput.body(body(command))
    let expected = try #require(comparison.parsedAtomList())
    for _ in 0..<2 {
      let actual = try #require(Math.RenderInput.body(raw).parsedAtomList())
      #expect(actual.atoms.map(\.type) == expected.atoms.map(\.type))
      #expect(actual.atoms.map(\.nucleus) == expected.atoms.map(\.nucleus))
      #expect(Math.Parser.atomListToString(actual) == Math.Parser.atomListToString(expected))
    }
  }

  @Test(arguments: ["日", "🪻", "🧑‍🚀", "e\u{301}", "ø", "Ж", "ς"])
  func unicodeBasesSurviveScripts(symbol: String) throws {
    let input = try Math.RenderInput.body(body(symbol + "^2"))
    let list = try #require(input.parsedAtomList())
    let base = try #require(list.atoms.first)
    #expect(list.atoms.count == 1)
    #expect(!base.nucleus.isEmpty)
    #expect(base.superscript?.atoms.first?.nucleus == "2")
    if symbol != "e\u{301}" { #expect(base.nucleus == symbol) }
  }

  @Test func unicodeDoesNotDisappearInCommandLookahead() throws {
    // Looking for an optional alignment must stop at the numerator.
    let raw = try Math.RenderInput.body(body(#"\cfrac α2"#))
    let expected = try Math.RenderInput.body(body(#"\cfrac{\alpha}{2}"#))
    #expect(
      Math.Parser.atomListToString(raw.parsedAtomList())
        == Math.Parser.atomListToString(expected.parsedAtomList()))
  }

  @Test(arguments: ["\u{200B}", "\u{FEFF}", "\u{2060}", "\u{202E}"])
  func invisibleCharactersCannotConsumeAnArgument(control: String) throws {
    for prefix in ["x^", #"\cfrac "#] {
      let expression = prefix + control + "2"
      guard case .invalid(let error) = try Math.validateBody(expression, limits: limits) else {
        Issue.record("Expected visible source fallback for \(control.debugDescription)")
        continue
      }
      #expect(error.error.code == .characterNotFound)
      #expect(error.utf16Offset == prefix.utf16.count)
    }
  }

  @Test(arguments: ["🔴", "🔵", "🧑‍🚀", "🙂", "❤️", "1️⃣"])
  func monochromeAdmissionFallsBackBeforeErasingGlyphIdentity(symbol: String) throws {
    let prefix = "x% ignored🙂\r\n+"
    let expression = prefix + symbol + "^2"
    guard
      case .invalid(let error) = try Math.validateBody(
        expression, limits: limits, requiresMonochrome: true)
    else {
      Issue.record("Expected visible source fallback for \(symbol)")
      return
    }
    #expect(error.error.code == .characterNotFound)
    #expect(error.utf16Offset == prefix.utf16.count)
    _ = try body(expression)
    guard
      case .valid = try Math.validateBody(
        prefix + "日^2", limits: limits, requiresMonochrome: true)
    else {
      Issue.record("Comments and text glyphs must not trigger colour fallback")
      return
    }
  }

  @Test(arguments: [
    ("x^\u{200D}2", 1), ("x_\u{200C}2", 1), (#"\cfrac[🔴]{1}{2}"#, 7),
    (#"\cfrac[α]{1}{2}"#, 7), (#"\cfrac[z]{1}{2}"#, 7),
  ])
  func invalidSyntaxIsNotSilentlyDiscarded(source: String, offset: Int) throws {
    guard
      case .invalid(let error) = try Math.validateBody(
        source, limits: limits, requiresMonochrome: true)
    else {
      Issue.record("Expected visible source fallback for \(source.debugDescription)")
      return
    }
    #expect(error.error.code == .characterNotFound)
    #expect(error.utf16Offset == offset)
    _ = try body(#"\cfrac[l]{1}{2}"#)
  }

  @Test func cancellationPreventsValidationAndColdBodyReparse() async throws {
    let value = try body("x+y")
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      #expect(Math.RenderInput.body(value).isCancelled)
      #expect(Math.RenderInput.body(value).parsedAtomList() == nil)
      do {
        _ = try Math.validateBody("{x", limits: limits)
        Issue.record("Cancelled validation succeeded")
      } catch is CancellationError {} catch {
        Issue.record("Unexpected cancellation error: \(error)")
      }
    }
    await task.value
  }

  @Test func cacheRetentionIsBoundedWithoutAKeyRegistry() {
    final class Payload {}
    final class WeakPayload {
      weak var value: Payload?
      init(_ value: Payload) { self.value = value }
    }
    let cache = BoundedRenderCache<Int, Payload>(capacity: 2)
    var observed: [WeakPayload] = []
    for number in 0..<1_000 {
      let value = Payload()
      observed.append(WeakPayload(value))
      cache.insert(value, for: number)
      #expect(cache.retainedEntryUpperBound <= 2)
    }
    // Automatic eviction may release values earlier; it may never retain more.
    #expect(observed.compactMap(\.value).count <= 2)
    #expect(observed.first?.value == nil)
  }

  @Test func returnedCacheValuesStayCorrectAcrossReplacementAndRecomputation() {
    let cache = BoundedRenderCache<Int, Int>(capacity: 2)
    for number in 0..<10_000 {
      let key = number % 3
      cache.insert(number, for: key)
      if let hit = cache.value(for: key) { #expect(hit == number) }
      #expect(cache.retainedEntryUpperBound <= 2)
    }
    cache.insert(1, for: 1)
    cache.insert(2, for: 2)
    cache.insert(3, for: 1)
    if let hit = cache.value(for: 1) { #expect(hit == 3) }
    if let other = cache.value(for: 2) { #expect(other == 2) }
    #expect(cache.retainedEntryUpperBound <= 2)
  }
}
