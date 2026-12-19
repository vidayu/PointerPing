import AppKit
import XCTest

final class HighlightHoldTests: XCTestCase {
    @MainActor
    func testHoldKeepsArtworkInPlaceAndStopResetsTheCachedLayers() async throws {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let highlight = HighlightAnimation(diameter: 192)
        let pulse = highlight.layer
        let point = CGPoint(x: 96.25, y: 95.75)
        for style in HighlightStyle.allCases {
            for pace in HighlightPace.allCases {
                let settings = HighlightPreferences(duration: pace.rawValue, style: style)
                let timing = settings.timing(for: .locate)
                highlight.play(settings, timing: timing, at: point, scale: 2, pendingHold: true)
                let layers = try XCTUnwrap(pulse.sublayers)
                let pending = try XCTUnwrap(pulse.animation(forKey: "ping") as? CAKeyframeAnimation)
                XCTAssertEqual(pending.values as? [Int], [0, 1, 1, 1])
                XCTAssertEqual(pulse.opacity, 1)
                highlight.hold(elapsed: 0.3)
                XCTAssertEqual(pulse.opacity, 1)
                XCTAssertEqual(pulse.position, point)
                XCTAssertTrue(pulse.animationKeys()?.isEmpty ?? true)
                XCTAssertTrue(layers.allSatisfy { $0.superlayer === pulse })
                if style == .classic {
                    XCTAssertGreaterThan(pulse.transform.m11, 0.26)
                    XCTAssertLessThan(pulse.transform.m11, 1)
                    XCTAssertEqual(pulse.transform.m11, pulse.transform.m22)
                } else {
                    XCTAssertTrue(CATransform3DIsIdentity(pulse.transform))
                    // The ring, glow and outline can finish their original contraction.
                    for layer in layers {
                        XCTAssertEqual(layer.animation(forKey: "contract")?.duration, timing.contractionDuration)
                    }
                }

                highlight.stop()
                XCTAssertEqual(pulse.opacity, 0)
                XCTAssertTrue(CATransform3DIsIdentity(pulse.transform))
                XCTAssertTrue(layers.allSatisfy { $0.animationKeys()?.isEmpty ?? true })
                highlight.play(settings, timing: settings.timing(for: .landing), at: .zero, scale: 1)
                XCTAssertEqual(pulse.opacity, 0)
                XCTAssertTrue(CATransform3DIsIdentity(pulse.transform))
                XCTAssertTrue(layers.allSatisfy { $0.superlayer === pulse && $0.contentsScale == 1 })
                highlight.stop()
            }
        }
    }

    @MainActor
    func testTapDuringFadeInAndJustBeforeThresholdContinuesOnOriginalTimeline() async throws {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let highlight = HighlightAnimation(diameter: 192)
        for style in HighlightStyle.allCases {
            let settings = HighlightPreferences(duration: HighlightPace.short.rawValue, style: style)
            let timing = settings.timing(for: .locate)
            for elapsed in [0.01, 0.299] {
                highlight.play(settings, timing: timing, at: .zero, scale: 1, pendingHold: true)
                highlight.finishTap(elapsed: elapsed)
                let pulse = highlight.layer
                let fade = try XCTUnwrap(pulse.animation(forKey: "ping") as? CAKeyframeAnimation)
                XCTAssertEqual(fade.duration, timing.duration)
                XCTAssertEqual(fade.timeOffset, elapsed)
                XCTAssertEqual(fade.values as? [Int], [0, 1, 1, 0])
                XCTAssertEqual(pulse.opacity, 0)
                if style == .classic {
                    XCTAssertEqual(pulse.animation(forKey: "expand")?.duration, timing.duration)
                }
                highlight.stop()
            }
        }
    }

    @MainActor
    func testCornerOutlineTracksTheAccentThroughBothContractions() async throws {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let highlight = HighlightAnimation(diameter: 192)
        let settings = HighlightPreferences(style: .corners)
        for intent in [HighlightIntent.locate, .landing] {
            highlight.play(settings, timing: settings.timing(for: intent), at: .zero, scale: 2)
            let strokes = try XCTUnwrap(highlight.layer.sublayers as? [CAShapeLayer])
            let outline = try XCTUnwrap(strokes.first)
            let accent = try XCTUnwrap(strokes.last)
            XCTAssertGreaterThan(outline.lineWidth, accent.lineWidth)
            XCTAssertEqual(outline.path, accent.path)
            XCTAssertEqual(outline.lineCap, accent.lineCap)
            let back = try XCTUnwrap(outline.animation(forKey: "contract") as? CABasicAnimation)
            let front = try XCTUnwrap(accent.animation(forKey: "contract") as? CABasicAnimation)
            XCTAssertEqual(try XCTUnwrap(back.fromValue) as! CGPath, try XCTUnwrap(front.fromValue) as! CGPath)
            XCTAssertEqual(back.duration, front.duration)
            highlight.stop()
        }
    }

    @MainActor
    func testHeldModelLayersRenderWithClearCenterOnBlackAndWhite() async throws {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let canvas = CALayer()
        canvas.frame = CGRect(x: 0, y: 0, width: 192, height: 192)
        let highlight = HighlightAnimation(diameter: 192)
        canvas.addSublayer(highlight.layer)
        let image = try XCTUnwrap(CGContext(data: nil, width: 192, height: 192, bitsPerComponent: 8,
                                           bytesPerRow: 192 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                                               | CGBitmapInfo.byteOrder32Big.rawValue))
        for style in HighlightStyle.allCases {
            for color in HighlightColor.allCases {
                let settings = HighlightPreferences(color: color, style: style)
                highlight.play(settings, timing: settings.timing(for: .locate),
                               at: CGPoint(x: 96, y: 96), scale: 1, pendingHold: true)
                highlight.hold(elapsed: 0.3)
                for background in [0, 255] {
                    image.setFillColor(gray: CGFloat(background) / 255, alpha: 1)
                    image.fill(canvas.bounds)
                    // render(in:) draws model values, independent of the compositor's clock.
                    canvas.render(in: image)
                    let pixels = try XCTUnwrap(image.data?.assumingMemoryBound(to: UInt8.self))
                    var visible = 0
                    var centerDelta = 0
                    for y in 0..<192 {
                        for x in 0..<192 {
                            let pixel = pixels + (y * 192 + x) * 4
                            let delta = max(abs(Int(pixel[0]) - background), abs(Int(pixel[1]) - background),
                                            abs(Int(pixel[2]) - background))
                            if delta > 120 { visible += 1 }
                            if (86..<106).contains(x), (86..<106).contains(y) {
                                centerDelta = max(centerDelta, delta)
                            }
                        }
                    }
                    let sample = "\(style) \(color) on \(background)"
                    XCTAssertGreaterThan(visible, 80, sample)
                    XCTAssertLessThanOrEqual(centerDelta, 2, sample)
                }
                highlight.stop()
            }
        }
    }
}
