# Training

The Training tab is a list of exercises, each on its own page, reached from the tab bar beside Songs, Takes
and Productions. The four first ones come from the K7 Play web app and keep its rules; the logic is the
`RehearsalTraining` package (pure Swift, `swift test`), the screens are `App/Sources/Screens/Training/`.

## Choices

- **One state machine for the two reading drills** (`Drill`, `NoteDrill`, `StaffChord`). Rounds of items on a clock that
  tightens with the level: five notes for the note drill, three chords for the chord drill. A wrong answer or an
  expired clock costs one of five lives and opens an untimed correction step (three tries, no further penalty) that asks
  for the right answer; a missed item is remembered and comes back in the next groups. The fifth miss ends the run
  without a correction. The score is the number of items found.
- **The levels live in the package.** The note drill's clock is 8 s, then 7, 6.5, 6.3 s, and 0.1 s less per level up
  to a 2 s floor; ledger notes join at level 2 (one per group), 5 (two) and 7 (three). The chord drill opens with
  major and minor, flats and sharps at level 2, inversions at 5, any voicing at 10, and a new quality every three levels
  from level 3. Chords are spelled the way they are named (Caug is C-E-G♯) and never need a double accidental.
- **The note drill learns.** `NoteStats` counts how often each note was seen and how many misses are not redeemed;
  the weakest three are dealt more often in the next run (`TrainingProgress`, UserDefaults).
- **The ear game asks for semitones.** A first note is played and written on the staff, the second is played and
  hidden; the answers are the intervals, two of them up to level 4, then four, six... up to twelve, and three wins in a
  row make a level. Five misses end the run. The hidden note rings again once it is named.
- **Random chords is played on a MIDI keyboard or tapped.** One octave of keys toggles, since only the pitch classes
  count, so a chord of five notes needs one finger; the chord checks itself at every tap or key down, and the tapped
  and the played notes add up. The clock is 3 s at level 1
  and 5% less per level, with four-note chords from level 5 and five-note ones from level 10. There are no lives: a
  missed chord resets the streak, and Stop ends the run and keeps the score.
- **The staff is drawn, not typeset.** `StaffView` is a Canvas with Bravura's outlines for the clefs and accidentals
  (SIL OFL 1.1, `Packages/RehearsalTraining/LICENSE-Bravura-OFL.txt`); seconds in a chord sit on the other side of the
  stem line and accidentals stand in columns to the left.
- **A MIDI keyboard answers the three exercises that can be played** (`CoreMIDIKeys`, behind the `MIDIKeys` seam with a
  fake). Every CoreMIDI source is heard, USB, network or Bluetooth already paired in the system, and a device that comes or
  goes is picked up. The note drill judges the key itself, octave included, and ignores black keys; the chord drill judges
  the keys pressed inside a 0.9 s window as one chord, any octave and inversion, as soon as as many different notes
  are down as the chord has; random chords checks the held notes at each key down. A key sounds through the piano,
  since a keyboard makes no sound of its own here. The header says "MIDI keyboard" when a source is connected.
- **The listener belongs to a screen.** Only the latest screen to listen is heard, and a screen that goes away after the
  next one appeared does not silence it. CoreMIDI starts with the first exercise and stays up while the app lives.
- **Sound is a piano sampler over the bundled SONiVOX bank** (`SamplerTones`, program 0), behind the `TonePlaying`
  seam with a fake. The audio session is given back when a screen goes away, so other apps' music resumes.
- **Feedback is haptic, not beeps**: a success tick for a found item, an error tick for a miss.
- **Keys are 52 pt targets.** The note and chord drills answer from the hardware keyboard too (C to B on iPad and Mac).

## What only a device can verify

- The piano sound over the route and the silent switch.
- Multi-note chords tapped within the clock on a phone.
- A real keyboard over USB or Bluetooth: the iOS simulator does not carry the host's MIDI events, so
  `CoreMIDIKeysTests` sends from a virtual source on the Mac and skips on the simulator.

## Not ported from K7 Play

Voice answers (Vosk).
