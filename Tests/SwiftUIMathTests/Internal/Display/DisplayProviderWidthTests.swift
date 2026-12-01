import Foundation
import Testing

@testable import SwiftUIMath

struct DisplayProviderWidthTests {
  let font = Math.Font(name: .latinModern, size: 21)
  let limits = Math.BodyLimits(
    maximumUTF16Length: 128, maximumDepth: 32, maximumParserSteps: 4096
  )

  @Test func layoutAtTheSameWidthDoesNotDependOnAnEarlierWidth() throws {
    let input = try makeInput()
    let fresh = Math.DisplayProvider()
    let warmed = Math.DisplayProvider()
    let width: CGFloat = 37.5

    _ = try #require(
      warmed.display(for: input, font: font, style: .text, proposedWidth: 44))
    let expected = try #require(
      fresh.display(for: input, font: font, style: .text, proposedWidth: width))
    let actual = try #require(
      warmed.display(for: input, font: font, style: .text, proposedWidth: width))

    #expect(actual.bounds == expected.bounds)
  }

  @Test(arguments: [Math.TypesettingStyle.text, .display])
  func drawingAtTheMeasuredIntrinsicWidthKeepsTheUnwrappedLayout(
    style: Math.TypesettingStyle
  ) throws {
    let input = try makeInput()
    let layout = try #require(
      Math.DisplayProvider().display(for: input, font: font, style: style, proposedWidth: 0))
    let drawing = try #require(
      Math.DisplayProvider().display(
        for: input, font: font, style: style, proposedWidth: layout.width))

    #expect(drawing.bounds == layout.bounds)
  }

  private func makeInput() throws -> Math.RenderInput {
    guard case let .valid(body) = try Math.validateBody("E=mc^2", limits: limits) else {
      throw Math.BodyConfigurationError.invalidLimits
    }
    return .body(body)
  }
}
