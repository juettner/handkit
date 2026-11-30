//
//  Falling.swift
//
//  Letters that fall onto the page instead of being written.
//
//      Handwriting(text: note, hand: hand)
//          .falling(share)         // how much of the line has let go: 0 to 1
//
//  The line is laid out as it always is, so every letter has its place. A
//  letter that has not let go is not drawn. One that has comes down from
//  above the top edge to that place, a little to one side at first, faster as
//  it falls, and settles. They let go one at a time in a shuffled order, the
//  same one every time for the same text and seed: the note comes together
//  out of order, a letter here and a letter there, and reads right only when
//  the last is down.
//
//  A letter is every stroke the pen made without lifting for long: the bar
//  goes with its "t" and the dot with its "i". Letters drawn joined in the
//  hand fall as the one piece they were drawn as. A crossing-out falls as a
//  stroke of its own, and so does each stroke of a signature.
//
//  The app says how much of the line has let go, as a share, and raises it as
//  whatever it is keeping time with goes on: sand running, steps taken. 1
//  lets go of all that are left, a moment apart. `onDone` is called when the
//  last has landed.
//
//  Nothing is written, so there is no wet ink and no haptic tick. With Reduce
//  Motion on nothing falls: the line is simply there. A tap hurries nothing,
//  as with a held pen: the app decides.
//
//  The numbers are in `Pen` (Written.swift): fallTime, fallLanding,
//  fallBounce, fallDrift, fallApart.
//
//  Not in the Android library yet.
//

import SwiftUI

public extension Handwriting {
    /// The same line with its letters falling into place. `share` is how much
    /// of the line has let go so far, from 0 (none) to 1 (all of it); nil is
    /// an ordinary line, written by the pen.
    func falling(_ share: Double?) -> Handwriting {
        var line = self
        line.fallen = share
        return line
    }
}
