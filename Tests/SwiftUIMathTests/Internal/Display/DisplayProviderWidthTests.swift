import Foundation
import SwiftUI
import Testing

@_spi(Textual) @testable import SwiftUIMath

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

  @MainActor
  @Test(arguments: [3.0, 44.0, 80.0])
  func fittedViewPaintsTheLayoutSelectedForTheOriginalProposal(width: CGFloat) throws {
    let input = try makeInput()
    guard case .body(let body) = input else { throw Math.BodyConfigurationError.invalidLimits }
    let layout = try #require(
      Math.DisplayProvider().display(for: input, font: font, style: .text, proposedWidth: width))
    let reference = Canvas { context, size in
      context.draw(layout, size: size, with: .foreground)
    }
    .frame(width: layout.width, height: layout.ascent + layout.descent)
    .foregroundStyle(.black)
    let actual = Math(body, fitting: .init(width: width, height: nil))
      .mathFont(font)
      .mathTypesettingStyle(.text)
      .foregroundStyle(.black)
    let actualImage = try render(actual, width: width)
    let referenceImage = try render(reference, width: width)

    #expect(actualImage.width == referenceImage.width)
    #expect(actualImage.height == referenceImage.height)
    let actualBytes = try #require(actualImage.dataProvider?.data)
    let expectedBytes = try #require(referenceImage.dataProvider?.data)
    #expect(CFEqual(actualBytes, expectedBytes))
  }

  @MainActor
  private func render(_ view: some View, width: CGFloat) throws -> CGImage {
    let renderer = ImageRenderer(content: view)
    renderer.proposedSize = ProposedViewSize(width: width, height: nil)
    renderer.scale = 2
    return try #require(renderer.cgImage)
  }

  private func makeInput() throws -> Math.RenderInput {
    guard case .valid(let body) = try Math.validateBody("E=mc^2", limits: limits) else {
      throw Math.BodyConfigurationError.invalidLimits
    }
    return .body(body)
  }
}
