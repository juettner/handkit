//
//  SecondHand.swift
//
//  A second hand, traced from a typeface.
//
//  Your own hand is the one the app is about, and it stays as it is. This
//  is another, kept apart from it in a file of its own (second.json): every
//  letter of Caveat (a handwriting typeface by Impallari Type, under the SIL
//  Open Font License; see caveat-OFL.txt) lies pale in the drawing page's
//  square, and you draw over it with your own pen. What is kept is your ink,
//  in your order and your direction, so the pen writes it like any hand:
//  stroke by stroke, each letter a little different.
//
//  Why: an app like P.S. can then offer two hands. Yours, for the people
//  who should get your handwriting, and this one for everybody else.
//
//  It is behind "developer tools", with publishing: publishing this hand
//  sends it as the second hand (`PUT /api/hand?which=second`), and your own
//  stays the first.
//
//  caveat-outlines.json is made by Tools/font_trace.py. To trace another
//  typeface, run the tool on it (keep its license beside it) and change the
//  file name below.
//
//  For a Java person: two more beans of the same type as the first, with
//  their own qualifier, and the page that reaches them.
//

import HandKit
import SwiftUI

@MainActor
enum SecondHand {
    /// The second hand's drawings, in second.json beside your own hand.json.
    static let store = HandStore(name: "second")

    /// The letters to trace: Caveat's outlines, measured in x-heights. Nil
    /// if the file is missing from the app, and the page then has nothing to trace.
    static let outlines: Hand? = Bundle.main.url(forResource: "caveat-outlines", withExtension: "json").flatMap { Hand(contentsOf: $0) }

    /// What the server calls it when it is published.
    static let which = "second"
}

/// The part of the Keep page for the second hand. Shown with "developer tools" on.
struct SecondHandPart: View {
    @ObservedObject private var hands = SecondHand.store
    @State private var drawing = false

    private var drawn: Int {
        HandEditor.characters.filter { !(hands.hand.glyphs[$0] ?? []).isEmpty }.count
    }

    var body: some View {
        Part("A second hand") {
            Note("Trace a typeface, letter by letter, with your own pen: each letter of Caveat lies pale in the square, and you draw down the middle of it. It is kept apart from your hand, for an app to offer beside yours.")
            Button(drawn == 0 ? "Start tracing" : "Go on tracing") { drawing = true }
                .buttonStyle(PrimaryButton())
                .disabled(SecondHand.outlines == nil)
            Note(drawn == 0
                ? "Nothing traced yet."
                : "\(drawn) of \(HandEditor.characters.count) traced.")
            if !hands.hand.isEmpty {
                // Seen in its own pen, so it can be judged before it is published.
                Handwriting(text: "good morning, love", hand: hands.hand, size: 26, ink: Theme.ink, speed: 0)
                    .accessibilityLabel("good morning, love, in the second hand")
            }
        }
        .fullScreenCover(isPresented: $drawing) {
            HandEditor(
                store: SecondHand.store,
                style: Theme.style,
                trace: SecondHand.outlines,
                icon: false,
                tools: false
            )
        }
    }
}
