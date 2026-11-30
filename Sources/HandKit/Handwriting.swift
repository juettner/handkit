//
//  Handwriting.swift
//
//  A line written onto the page with a pen, in a hand.
//
//      Handwriting(text: "good morning", hand: hand)
//
//  A typewriter puts a whole letter down at once. A pen does not: the line
//  grows from the nib, stroke by stroke, and that is what "flow" means here.
//
//  Two pieces live in this file (the arithmetic is in Written.swift):
//
//    WritingLayout  tells SwiftUI how tall the line is at a given width. A
//                   Text does this by itself; drawn strokes do not, so the
//                   same arithmetic is asked for the height.
//    Handwriting    the view. A Canvas (an immediate-mode drawing surface,
//                   like a Java Graphics2D in paintComponent) redrawn by a
//                   TimelineView on every frame while the pen is moving.
//                   Finished strokes are drawn whole; the stroke in progress
//                   is drawn up to where the nib has got to.
//
//  Fresh ink is wet: at full strength and a touch wider. It dries to the
//  letter's own shade over `dryTime`, so with a long drying time the line
//  visibly settles into the paper behind the nib.
//  Tapping finishes the line at once. Reduce Motion shows it finished. The
//  phone ticks as each word starts. VoiceOver reads the text as ordinary
//  text.
//
//  The view writes whatever it is given. A character the hand has no
//  drawing for is left out, so check `hand.covers(text)` first if a line
//  must be complete (and show it another way when it is not), or
//  `hand.missing(in:)` to say which characters those are.
//
//  Three things an app can ask of the pen beyond writing:
//
//    mirrored   the line is written backwards, right to left, to be read in
//               a mirror.
//    weather    what the sky has done to the ink (Weathering): in the rain it
//               runs a little down the page, in the sun it dries pale.
//    words      the pen is held: it writes only as many words as this, and
//               waits, nib on the paper, until the number goes up. The app
//               counts something (steps, say) and passes the count. While
//               the pen is held a tap does not finish the line.
//
//  And it can say what it is doing: `onWord` is called as the pen starts
//  each word (the moment of the tick in the hand), and `onDone` when the
//  line is on the page. An app can keep time with the pen that way: dim a
//  light for a moment on every word, say.
//
//  A line can be kept as it was written, and shown again from that alone
//  (see Kept.swift). `onKept` hands over the line once it is on the page,
//  exactly as it was laid out for this page; give that back as `kept` and
//  the same strokes are drawn, whatever has become of the hand since:
//
//      Handwriting(text: text, hand: hand, onKept: { kept in save(kept) })
//      Handwriting(text: text, kept: kept)
//
//  It can also sign. Give it `signatures` (drawings made on SignaturePad) and
//  the pen puts one under the writing when the words are done. With an empty
//  text and an empty hand it writes the signature alone, which is how an app
//  signs a note it has set in type:
//
//      Handwriting(text: "", hand: Hand(), signatures: signatures)
//

import SwiftUI

/// Sizes the drawing: as wide as it is offered, as tall as the lines need.
private struct WritingLayout: Layout {
    let text: String
    let hand: Hand
    let xHeight: CGFloat
    let playful: Bool
    let seed: Int
    let looseness: Double
    let slant: Double
    let signatures: [Glyph]
    /// A line that was kept: then it is the strokes that are sized, and the text and the hand are not asked.
    var kept: Kept? = nil

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        if let kept {
            // A kept line does not reflow: it is as wide as it was written, or as wide as it is offered if that is less.
            let offered = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            let unit = kept.fitted(xHeight: xHeight, width: offered ?? .greatestFiniteMagnitude)
            let size = Written(kept: kept, xHeight: unit, lettersPerSecond: 0).size
            return CGSize(width: offered ?? size.width.rounded(.up), height: size.height)
        }
        // Asked for its ideal size (no width), it answers with one long line.
        guard let width = proposal.width, width.isFinite, width > 0 else {
            let size = Written(text, hand: hand, xHeight: xHeight, width: .greatestFiniteMagnitude, lettersPerSecond: 0, playful: playful, seed: seed, looseness: looseness, slant: slant, signatures: signatures).size
            // Rounded up to a whole point. The drawing is worked out again at whatever width this view is then
            // given, and SwiftUI snaps that width to the pixel grid. Given a hair less than the line needs, the
            // last word would no longer fit and would drop to a second line that nobody made room for.
            return CGSize(width: size.width.rounded(.up), height: size.height)
        }
        let written = Written(text, hand: hand, xHeight: xHeight, width: width, lettersPerSecond: 0, playful: playful, seed: seed, looseness: looseness, slant: slant, signatures: signatures)
        return CGSize(width: width, height: written.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

/// The clock of a pen that is being held (`words`). An ordinary clock would
/// run on while the pen waits, and the next word would then appear all at
/// once. This one only moves while the pen is allowed to: it is told the time
/// on every frame, and stops at `limit`.
///
/// A class, so the drawing code and the task that waits for the pen share
/// the one object (a struct would be copied into each).
private final class PenClock {
    /// Seconds the pen has spent writing.
    private(set) var time: TimeInterval = 0
    private var last: Date?
    /// How many words the pen may write, as last told by the view.
    var allowed = 0

    func tick(_ now: Date, limit: TimeInterval) -> TimeInterval {
        if let last { time += max(0, now.timeIntervalSince(last)) }
        last = now
        time = min(time, limit)
        return time
    }

    func reset() {
        time = 0
        last = nil
    }
}

/// What is kept about letters that fall (Falling.swift): which letter each
/// stroke belongs to, the order the letters let go in, and when each did.
/// A class for the reason `PenClock` is one.
final class Drops {
    /// For each stroke of the line, the number of the letter it is part of.
    private(set) var letterOf: [Int] = []
    /// For each letter, its turn: 0 for the first to let go.
    private(set) var turn: [Int] = []
    /// When each turn let go, in order.
    private(set) var released: [Date] = []
    /// True once the last letter has landed.
    var landed = false
    private var key = ""

    /// The pen lifts for 0.3 of a beat between two strokes of one letter (the bar of a "t") and for 0.45 or more
    /// before the next letter (Written.swift). So a lift longer than this is the start of another letter.
    private static let lift = 0.375

    func reset() {
        released = []
        landed = false
    }

    /// Works out `letterOf` and `turn` for a line, once: they do not change from frame to frame.
    func plan(for written: Written, seed: Int) {
        let strokes = written.laid
        let planned = "\(strokes.count)|\(written.beats)|\(seed)"
        guard planned != key else { return }
        key = planned
        // The strokes are in the order they were made. A line that was kept has no record of where one letter
        // ends and the next begins, but the pen's clock does: it is read off the pauses.
        var letter = -1
        var ended = -Double.infinity
        letterOf = strokes.map { stroke in
            if stroke.start - ended > Drops.lift { letter += 1 }
            ended = stroke.start + stroke.beats
            return max(0, letter)
        }
        let count = letter + 1
        // The letters shuffled, the same way every time for the same line: each is given a number that looks
        // random, and they go in the order of those numbers.
        let shuffled = (0..<max(0, count)).sorted { Drops.scatter($0, seed) < Drops.scatter($1, seed) }
        turn = Array(repeating: 0, count: max(0, count))
        for (place, index) in shuffled.enumerated() { turn[index] = place }
    }

    /// Lets go of letters until `count` have. Several let go at the same moment follow one another closely, not all at once.
    func release(_ count: Int, at now: Date) {
        while released.count < count {
            let after = released.last.map { $0.addingTimeInterval(Pen.fallApart) } ?? now
            released.append(max(now, after))
        }
    }

    private static func scatter(_ letter: Int, _ seed: Int) -> Double {
        let x = sin(Double(letter) * 12.9898 + Double(seed) * 78.233 + 4.1) * 43758.5453
        return x - x.rounded(.down)
    }
}

/// Remembers the last line worked out, so a frame of animation does not redo it.
private final class WrittenCache {
    var key = ""
    var written: Written?
    /// The text `written` is of, so a line is never handed back as another text's.
    var text = ""
}

public struct Handwriting: View {
    let text: String
    let hand: Hand
    /// The type size a typed line of the same height would have, in points.
    var size: CGFloat = 30
    /// The color of ordinary ink. Strokes drawn in a color of their own keep it.
    var ink: Color = HandStyle.journal.ink
    /// Letters per second, on average. Zero or less writes nothing: the line is just there.
    var speed: Double = Pen.lettersPerSecond
    /// Tick as each word starts.
    var haptics = true
    /// Allows the rare drawings and the scribbles. Off for lines that should stay plain.
    var playful = true
    /// Picks the drawings differently for the same text. Zero is the usual way.
    var seed = 0
    /// How unevenly the letters are put down. 1 is the usual hand; more is looser.
    var looseness: Double = 1
    /// How far the letters lean forward. 0 is as drawn; 0.15 is a hurry.
    var slant: Double = 0
    /// How long the ink stays wet, in seconds.
    var dryTime: TimeInterval = Pen.dryTime
    /// One person's signature, drawn one or more times (see SignaturePad). The
    /// pen signs under the writing with one of them. Empty for no signature.
    var signatures: [Glyph] = []
    /// For a line shown from `kept`: whether it was signed, so VoiceOver can say so.
    var keptSigned = false
    /// Written backwards, to be read in a mirror.
    var mirrored = false
    /// What the weather has done to the ink.
    var weather: Weathering = .dry
    /// How many words the pen may write so far, or nil for a pen that is not held.
    var words: Int? = nil
    /// Called as the pen starts each word. Not called for a line that is simply there.
    var onWord: (() -> Void)? = nil
    /// Called once the whole line is on the page (written or tapped through).
    var onDone: (() -> Void)? = nil
    /// A line that was kept (see Kept.swift). When given, it is what is drawn: the hand is not used, and the text is only read aloud.
    var kept: Kept? = nil
    /// Called once with the line as it was written for this page, when it is on the page. Not called for a line shown from `kept`.
    var onKept: ((Kept) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Follows the text size chosen in Settings, as a font would.
    @ScaledMetric private var textScale: CGFloat = 1
    @State private var began = Date()
    /// True once nothing is moving or drying; pauses the redraw.
    @State private var still = false
    /// True once the line was tapped through.
    @State private var skipped = false
    @State private var cache = WrittenCache()
    @State private var hold = PenClock()
    /// For letters that fall onto the page (Falling.swift): the share of them that may have let go so far, 0 to 1, or nil for a pen that writes.
    var fallen: Double? = nil
    @State private var drops = Drops()

    public init(
        text: String,
        hand: Hand,
        size: CGFloat = 30,
        ink: Color = HandStyle.journal.ink,
        speed: Double = Pen.lettersPerSecond,
        haptics: Bool = true,
        playful: Bool = true,
        seed: Int = 0,
        looseness: Double = 1,
        slant: Double = 0,
        dryTime: TimeInterval = Pen.dryTime,
        signatures: [Glyph] = [],
        mirrored: Bool = false,
        weather: Weathering = .dry,
        words: Int? = nil,
        onWord: (() -> Void)? = nil,
        onDone: (() -> Void)? = nil,
        onKept: ((Kept) -> Void)? = nil
    ) {
        self.text = text
        self.hand = hand
        self.size = size
        self.ink = ink
        self.speed = speed
        self.haptics = haptics
        self.playful = playful
        self.seed = seed
        self.looseness = looseness
        self.slant = slant
        self.dryTime = dryTime
        self.signatures = signatures
        self.mirrored = mirrored
        self.weather = weather
        self.words = words
        self.onWord = onWord
        self.onDone = onDone
        self.onKept = onKept
    }

    /// A line that was kept, shown again from its strokes. `text` is what
    /// VoiceOver reads; it is not written. The rest are as above. A hand is
    /// not asked for, and a signature is not either: if the line was signed,
    /// the signature is among its strokes.
    public init(
        text: String,
        kept: Kept,
        size: CGFloat = 30,
        ink: Color = HandStyle.journal.ink,
        speed: Double = Pen.lettersPerSecond,
        haptics: Bool = true,
        dryTime: TimeInterval = Pen.dryTime,
        signed: Bool = false,
        mirrored: Bool = false,
        weather: Weathering = .dry,
        words: Int? = nil,
        onWord: (() -> Void)? = nil,
        onDone: (() -> Void)? = nil
    ) {
        self.text = text
        self.hand = Hand()
        self.kept = kept
        self.size = size
        self.ink = ink
        self.speed = speed
        self.haptics = haptics
        self.dryTime = dryTime
        self.keptSigned = signed
        self.mirrored = mirrored
        self.weather = weather
        self.words = words
        self.onWord = onWord
        self.onDone = onDone
    }

    private var xHeight: CGFloat { size * Pen.xHeightPerSize * textScale }
    /// How far past its own edges the writing may be drawn: half the height of a small letter.
    private var bleed: CGFloat { (xHeight * 0.5).rounded(.up) }

    public var body: some View {
        WritingLayout(text: text, hand: hand, xHeight: xHeight, playful: playful, seed: seed, looseness: looseness, slant: slant, signatures: signatures, kept: kept) {
            TimelineView(.animation(paused: still)) { context in
                Canvas { graphics, canvasSize in
                    // The canvas is larger than the line by `bleed` on every side (see below), so the line's
                    // own corner is that far in from the canvas's.
                    let width = canvasSize.width - 2 * bleed
                    graphics.translateBy(x: bleed, y: bleed)
                    let line = written(for: width)
                    // Letters that fall are not written: each is simply there, on its way down or landed (Falling.swift).
                    if let fallen, !still {
                        if mirrored {
                            graphics.translateBy(x: width, y: 0)
                            graphics.scaleBy(x: -1, y: 1)
                        }
                        drawFalling(line, share: fallen, now: context.date, in: &graphics)
                        return
                    }
                    let elapsed: TimeInterval
                    if still {
                        elapsed = .infinity
                    } else if let words {
                        // A held pen: its own clock, which stops at the end of the last word it is allowed.
                        hold.allowed = words
                        elapsed = hold.tick(context.date, limit: line.moment(afterWords: words))
                    } else {
                        elapsed = context.date.timeIntervalSince(began)
                    }
                    if mirrored {
                        // Flip the page left to right: move its right edge to the left, then draw with x running backwards.
                        graphics.translateBy(x: width, y: 0)
                        graphics.scaleBy(x: -1, y: 1)
                    }
                    draw(line, at: elapsed, in: &graphics)
                }
                // A canvas draws nothing outside itself, and a line starts at its very left edge: the
                // pen has a width, a letter can be tilted, and a tail can swing back, so a sliver of the
                // first letter of a line would be shaved off. A negative padding makes the canvas that
                // much larger than the space the view takes, so the ink has somewhere to go. The view
                // still takes the same space as before.
                .padding(-bleed)
            }
        }
        .contentShape(Rectangle())
        // A held pen is not hurried by a tap: the app holding it decides when it may write. Nor are letters that fall.
        .onTapGesture { if words == nil && fallen == nil { finishNow() } }
        .task(id: text) { await write() }
        // The strokes mean nothing to VoiceOver; the words do (without the marks that cross some of them out).
        .accessibilityElement()
        .accessibilityLabel(spoken)
    }

    /// What VoiceOver says: the words (without the marks that cross some of them out), and that it is signed.
    private var spoken: String {
        let words = Hand.unstruck(text)
        if signatures.isEmpty && !keptSigned { return words }
        return words.isEmpty ? "Signature" : "\(words). Signed."
    }

    private func written(for width: CGFloat) -> Written {
        let key = "\(text)|\(width)|\(xHeight)|\(speed)|\(playful)|\(seed)|\(looseness)|\(slant)|\(signatures.count)|\(kept?.marks.count ?? -1)"
        if cache.key == key, let written = cache.written { return written }
        let written = laidOut(width: width)
        cache.key = key
        cache.written = written
        cache.text = text
        return written
    }

    /// The line worked out for a page of that width: from the kept strokes if there are any, from the text and the hand if not.
    private func laidOut(width: CGFloat) -> Written {
        if let kept {
            return Written(kept: kept, xHeight: kept.fitted(xHeight: xHeight, width: width), lettersPerSecond: speed)
        }
        return Written(text, hand: hand, xHeight: xHeight, width: width, lettersPerSecond: speed, playful: playful, seed: seed, looseness: looseness, slant: slant, signatures: signatures)
    }

    /// Hands the line over to be kept, as it was laid out for this page. The
    /// canvas works that out when it first draws, which can be a moment
    /// after this is asked (a line that is simply there is "done" at once),
    /// so this waits for it, for a couple of seconds at most.
    private func handBack() async {
        guard let onKept, kept == nil else { return }
        for _ in 0..<40 {
            if Task.isCancelled { return }
            if let written = cache.written, cache.text == text {
                if !written.marks.isEmpty { onKept(written.kept) }
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private func draw(_ written: Written, at elapsed: TimeInterval, in graphics: inout GraphicsContext) {
        for mark in written.marks {
            let age = elapsed - mark.start
            if age <= 0 { continue }
            // How much of the stroke is down. It eases out, so the pen slows into the end of a stroke.
            let progress = mark.duration > 0 ? min(1, age / mark.duration) : 1
            let eased = 1 - pow(1 - progress, 1.6)
            // 1 while the stroke is being made, 0 once it has dried.
            let wet = dryTime > 0 ? min(1, max(0, 1 - (age - mark.duration) / dryTime)) : 0
            let path = eased < 1 ? mark.path.trimmedPath(from: 0, to: eased) : mark.path
            // In the sun the ink goes down dark like any other and loses its strength as it dries.
            let strength = weather == .sun ? Pen.sunFade + (1 - Pen.sunFade) * wet : 1
            graphics.stroke(
                path,
                with: .color((mark.color ?? ink).opacity((mark.ink + (1 - mark.ink) * wet) * strength)),
                // Wet ink stands a little proud of the paper, and sinks in as it dries.
                style: StrokeStyle(lineWidth: mark.width * (1 + Pen.wetSpread * CGFloat(wet)), lineCap: .round, lineJoin: .round)
            )
        }
        if weather == .rain { drawRun(written, at: elapsed, in: &graphics) }
    }

    /// Rain: behind the pen, each stroke bleeds a little way down the page.
    /// The run is drawn as three soft copies of the stroke, each lower and
    /// fainter than the last, on a blurred layer over the writing.
    private func drawRun(_ written: Written, at elapsed: TimeInterval, in graphics: inout GraphicsContext) {
        graphics.drawLayer { layer in
            layer.addFilter(.blur(radius: xHeight * 0.07))
            for (index, mark) in written.marks.enumerated() {
                // The run starts when the stroke is finished, and takes `runTime` to get where it is going.
                let age = elapsed - mark.start - mark.duration
                if age <= 0 { continue }
                let soaked = min(1, age / Pen.runTime)
                // Not every stroke runs the same distance. The stroke's number is scrambled into
                // a share between 0 and 1, the same one every time, so the page does not shimmer.
                let luck = Double((index &* 2_654_435_761) % 97) / 97
                let run = xHeight * Pen.runLength * CGFloat(soaked * (0.25 + 0.75 * luck))
                for step in 1...3 {
                    let part = CGFloat(step) / 3
                    layer.stroke(
                        mark.path.offsetBy(dx: 0, dy: run * part),
                        with: .color((mark.color ?? ink).opacity(mark.ink * 0.2 * Double(1.25 - part))),
                        style: StrokeStyle(lineWidth: mark.width * 1.3, lineCap: .round, lineJoin: .round)
                    )
                }
            }
        }
    }

    // MARK: - Writing

    private func write() async {
        skipped = false
        // Timing does not depend on where the lines break, so any width will do here.
        let plan = laidOut(width: .greatestFiniteMagnitude)
        if reduceMotion || speed <= 0 || plan.marks.isEmpty {
            still = true
            onDone?()
            await handBack()
            return
        }

        if haptics { Haptic.prepare() }
        if fallen != nil {
            await fall()
            return
        }
        if words != nil {
            await writeHeld(plan)
            return
        }
        began = Date()
        still = false
        for start in plan.wordStarts {
            await sleep(until: start)
            if Task.isCancelled { return }
            if skipped { break }
            if haptics { Haptic.tick() }
            onWord?()
        }
        if !skipped { await sleep(until: plan.duration) }
        if Task.isCancelled { return }
        onDone?()
        await handBack()

        // Let the last strokes dry, then stop redrawing.
        if !skipped { await sleep(until: plan.duration + dryTime + 0.1) }
        if !Task.isCancelled { still = true }
    }

    /// Writing with a held pen. There is nothing to sleep until, because when
    /// the next word may start is not known. So this looks at the pen's clock
    /// ten times a second: it ticks as each word starts, says when the line is
    /// done, and stops the redrawing once the last ink is dry.
    private func writeHeld(_ plan: Written) async {
        hold.reset()
        still = false
        var ticked = 0
        var done = false
        while !Task.isCancelled {
            // A word has started if the pen is allowed it and the clock has reached it.
            while ticked < plan.wordStarts.count, ticked < hold.allowed, hold.time >= plan.wordStarts[ticked] {
                if haptics { Haptic.tick() }
                onWord?()
                ticked += 1
            }
            if !done, hold.time >= plan.duration {
                done = true
                onDone?()
                await handBack()
            }
            if hold.time >= plan.duration + dryTime + 0.1 { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !Task.isCancelled { still = true }
    }

    /// Sleeps until that many seconds after the pen started, in short naps so a tap is noticed quickly.
    private func sleep(until moment: TimeInterval) async {
        while !Task.isCancelled && !skipped {
            let left = moment - Date().timeIntervalSince(began)
            if left <= 0 { return }
            try? await Task.sleep(for: .seconds(min(left, 0.1)))
        }
    }

    /// Waiting for letters that fall (Falling.swift). There is no clock to
    /// sleep by: when the next letter lets go is the app's to say. So this
    /// looks ten times a second for the last letter to have landed, says the
    /// line is done, and stops the redrawing.
    private func fall() async {
        drops.reset()
        still = false
        while !Task.isCancelled && !skipped && !drops.landed {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if Task.isCancelled { return }
        onDone?()
        await handBack()
        still = true
    }

    /// Draws the line with each letter where it is on its way down. See Falling.swift.
    private func drawFalling(_ written: Written, share: Double, now: Date, in graphics: inout GraphicsContext) {
        drops.plan(for: written, seed: seed)
        let total = drops.turn.count
        guard total > 0 else {
            drops.landed = true
            return
        }
        // All of them once the share is as good as 1: a share a hair short must not leave the last letter up there.
        let count = share >= 0.999 ? total : Int((max(0, share) * Double(total)).rounded(.down))
        drops.release(count, at: now)
        // How far above its place a letter starts: a little more than the whole line is tall, so every one comes in over the top edge.
        let height = written.size.height + xHeight * 4
        for (index, mark) in written.marks.enumerated() {
            let letter = drops.letterOf[index]
            let turn = drops.turn[letter]
            guard turn < drops.released.count else { continue }
            let age = now.timeIntervalSince(drops.released[turn])
            if age <= 0 { continue }
            let progress = min(1, age / Pen.fallTime)
            // Faster the further it has fallen, as things are, and then a small bounce where it lands.
            let down = progress < Pen.fallLanding
                ? pow(progress / Pen.fallLanding, 2)
                : 1 - Pen.fallBounce * sin((progress - Pen.fallLanding) / (1 - Pen.fallLanding) * .pi)
            let luck = Double((letter &* 2_654_435_761) % 97) / 97
            let dx = xHeight * Pen.fallDrift * CGFloat((luck - 0.5) * 2 * (1 - min(1, down)))
            let dy = -height * CGFloat(1 - down)
            graphics.stroke(
                progress < 1 ? mark.path.offsetBy(dx: dx, dy: dy) : mark.path,
                with: .color((mark.color ?? ink).opacity(mark.ink * min(1, progress * 4))),
                style: StrokeStyle(lineWidth: mark.width, lineCap: .round, lineJoin: .round)
            )
        }
        if drops.released.count >= total, let last = drops.released.last, now.timeIntervalSince(last) >= Pen.fallTime {
            drops.landed = true
        }
    }

    /// The whole line, dry, now.
    private func finishNow() {
        skipped = true
        still = true
    }
}
