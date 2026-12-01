import Foundation

extension Math {
  final class DisplayProvider: Sendable {
    private struct Cache {
      struct Key: Hashable {
        let input: RenderInput
        let font: Font
        let style: TypesettingStyle
        let proposedWidth: CGFloat
      }

      var atomList = BoundedRenderCache<RenderInput, AtomList>(capacity: 512)
      var displayNode = BoundedRenderCache<Key, DisplayNode>(capacity: 1_024)
    }

    static let shared = DisplayProvider()

    private let cache = ReadWriteLockIsolated<Cache>(Cache())

    func sizeThatFits(
      proposedWidth width: CGFloat,
      input: RenderInput,
      font: Font,
      style: TypesettingStyle
    ) -> CGSize {
      display(
        for: input,
        font: font,
        style: style,
        proposedWidth: width
      )?.bounds.size ?? .zero
    }

    func display(
      for input: RenderInput,
      font: Font,
      style: TypesettingStyle,
      proposedWidth: CGFloat
    ) -> DisplayNode? {
      guard !input.isCancelled else { return nil }
      let width = proposedWidth.halfPointRounded()
      return cache.withValue { cache in
        // A formula that fits its intrinsic width must keep its unwrapped
        // geometry when the canvas draws at that measured width.
        if width > 0,
          let intrinsic = resolve(input: input, font: font, style: style, width: 0, cache: &cache),
          width >= intrinsic.width.halfPointRounded()
        {
          return intrinsic
        }
        return resolve(input: input, font: font, style: style, width: width, cache: &cache)
      }
    }

    private func resolve(
      input: RenderInput, font: Font, style: TypesettingStyle, width: CGFloat, cache: inout Cache
    ) -> DisplayNode? {
      guard !input.isCancelled else { return nil }
      let key = Cache.Key(input: input, font: font, style: style, proposedWidth: width)
      if let display = cache.displayNode.value(for: key) {
        return display
      }

      guard
        let atoms = atomList(for: input, cache: &cache),
        let display = Typesetter.createLineForMathList(
          atoms, font: .init(font: font), style: .init(style), maxWidth: width
        ),
        !input.isCancelled
      else {
        return nil
      }

      // A wrapped node answers only the width used to compute it.
      cache.displayNode.insert(display, for: key)
      return display
    }

    private func atomList(for input: RenderInput, cache: inout Cache) -> AtomList? {
      guard !input.isCancelled else { return nil }
      if let atomList = cache.atomList.value(for: input) {
        return atomList
      }

      guard let atomList = input.parsedAtomList(), !input.isCancelled else {
        return nil
      }

      cache.atomList.insert(atomList, for: input)
      return atomList
    }
  }
}

extension Math.Style.Level {
  fileprivate init(_ typesettingStyle: Math.TypesettingStyle) {
    switch typesettingStyle {
    case .display:
      self = .display
    case .text:
      self = .text
    }
  }
}

extension CGFloat {
  fileprivate func halfPointRounded() -> CGFloat {
    guard self > 0 else { return 0 }
    return (self * 2).rounded() / 2
  }
}
