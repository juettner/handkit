//
//  Falling.swift
//
//  Words that fall onto the page instead of being written.
//
//      Handwriting(text: note, hand: hand)
//          .falling(landed)        // how many words have let go so far
//
//  The line is laid out as it always is, so every word has its place. A word
//  that has not let go is not drawn. One that has comes down from above the
//  top edge to that place, a little to one side at first, faster as it falls,
//  and settles. They let go in a shuffled order, the same one every time for
//  the same text and seed: the note comes together out of order, and reads
//  right only when the last word is down.
//
//  The app says how many have let go, as it says how many words a held pen
//  may write (`words`). Raise the number as whatever it is keeping time with
//  goes on: sand running, steps taken. `Int.max` lets go of all that are
//  left, a moment apart. `onDone` is called when the last has landed.
//
//  Nothing is written, so there is no wet ink and no haptic tick, and `speed`
//  only has to be more than zero (it is how the pen tells one word's strokes
//  from the next). With Reduce Motion on nothing falls: the line is simply
//  there. A tap hurries nothing, as with a held pen: the app decides.
//
//  The numbers are in `Pen` (Written.swift): fallTime, fallLanding,
//  fallBounce, fallDrift, fallApart.
//
//  Not in the Android library yet.
//

import SwiftUI

public extension Handwriting {
    /// The same line with its words falling into place. `count` is how many
    /// have let go so far; nil is an ordinary line, written by the pen.
    func falling(_ count: Int?) -> Handwriting {
        var line = self
        line.fallen = count
        return line
    }
}
