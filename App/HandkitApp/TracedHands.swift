//
//  TracedHands.swift
//
//  Hands traced over typefaces.
//
//  Your own hand is the one the app is about, and it stays as it is. These
//  are others, each kept apart from it in a file of its own (caveat.json,
//  patrick-hand.json, ...): every letter of a handwriting typeface lies pale
//  in the drawing page's square, and you draw over it with your own pen.
//  What is kept is your ink, in your order and your direction, so the pen
//  writes it like any hand: stroke by stroke, each letter a little different.
//
//  Why: an app like P.S. can then offer several hands. Yours, for the people
//  who should get your handwriting, and these for everybody else.
//
//  They are behind "developer tools", with publishing: each is published
//  under its own name (`PUT /api/hand?which=caveat`), and your own stays the
//  first.
//
//  The pale letters (`<name>-outlines.json`) are made by Tools/font_trace.py,
//  and each typeface's license is beside them (`<name>-OFL.txt`). All three
//  are under the SIL Open Font License, which allows this. To add a typeface:
//  run the tool on it, put its license beside the outlines, and add a line to
//  `all` below.
//
//  For a Java person: a small registry of beans of the same type, each with
//  its own qualifier, and the page that reaches them.
//

import HandKit
import SwiftUI

/// One typeface to trace, and the hand traced over it.
@MainActor
struct TracedHand: Identifiable {
    /// What the server and the files call it: lower case, hyphens for spaces.
    let name: String
    /// The typeface, as it is called on the page.
    let typeface: String
    /// Who drew the typeface, for the credit under it.
    let designer: String
    /// Where its drawings are kept on this device.
    let store: HandStore

    var id: String { name }

    init(name: String, typeface: String, designer: String) {
        self.name = name
        self.typeface = typeface
        self.designer = designer
        store = HandStore(name: name)
    }

    /// The letters to trace, measured in x-heights. Nil if the file is missing
    /// from the app, and the page then has nothing to trace. The file is a few
    /// hundred kilobytes, so it is read the first time it is asked for and kept.
    var outlines: Hand? {
        if let kept = TracedHands.read[name] { return kept }
        let hand = Bundle.main.url(forResource: "\(name)-outlines", withExtension: "json").flatMap { Hand(contentsOf: $0) }
        TracedHands.read[name] = hand
        return hand
    }
}

@MainActor
enum TracedHands {
    /// Every typeface there is to trace, in the order the page shows them.
    static let all: [TracedHand] = [
        TracedHand(name: "caveat", typeface: "Caveat", designer: "Impallari Type"),
        TracedHand(name: "patrick-hand", typeface: "Patrick Hand", designer: "Patrick Wagesreiter"),
        TracedHand(name: "architects-daughter", typeface: "Architects Daughter", designer: "Kimberly Geswein"),
    ]

    /// The outlines read so far, by name (see `TracedHand.outlines`).
    fileprivate static var read: [String: Hand] = [:]
}

/// The part of the Keep page for the traced hands. Shown with "developer tools" on.
struct TracedHandsPart: View {
    var body: some View {
        Part("Hands traced over a typeface") {
            Note("Trace a typeface, letter by letter, with your own pen: each letter lies pale in the square, and you draw down the middle of it. Each one is kept apart from your hand, for an app to offer beside yours, and published under its own name.")
            ForEach(TracedHands.all) { traced in
                TracedHandRow(traced: traced)
            }
        }
    }
}

/// One typeface: how far the tracing has got, the way into it, a line in it, and publishing it.
private struct TracedHandRow: View {
    let traced: TracedHand
    @ObservedObject private var hands: HandStore
    @State private var drawing = false

    init(traced: TracedHand) {
        self.traced = traced
        _hands = ObservedObject(wrappedValue: traced.store)
    }

    private var drawn: Int {
        HandEditor.characters.filter { !(hands.hand.glyphs[$0] ?? []).isEmpty }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(traced.typeface)
                .font(Theme.serif(.title3))
                .foregroundStyle(Theme.ink)
                .padding(.top, 8)
            Note(drawn == 0
                ? "Nothing traced yet. The typeface is by \(traced.designer)."
                : "\(drawn) of \(HandEditor.characters.count) traced. The typeface is by \(traced.designer).")
            if !hands.hand.isEmpty {
                // Seen in its own pen, so it can be judged before it is published.
                Handwriting(text: "good morning, love", hand: hands.hand, size: 26, ink: Theme.ink, speed: 0)
                    .accessibilityLabel("good morning, love, in the hand traced over \(traced.typeface)")
            }
            Button(drawn == 0 ? "Start tracing" : "Go on tracing") {
                drawing = true
            }
            .buttonStyle(SecondaryButton())
            PublishButton(store: traced.store, which: traced.name, button: "Publish \(traced.typeface)")
        }
        .fullScreenCover(isPresented: $drawing) {
            // The outlines are fetched here, as the page opens, and not kept in
            // a @State set by the button: the row's body never reads such a
            // state, so SwiftUI hands this closure the value from before the
            // tap (nil), and the first page opened had no letters to trace.
            HandEditor(
                store: traced.store,
                style: Theme.style,
                trace: traced.outlines,
                icon: false,
                tools: false
            )
        }
    }
}
