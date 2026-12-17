// One octave of piano keys to tap: a key toggles, so a chord of five notes needs no more than one finger. White keys
// carry their letter; the black keys stand over the gaps, on top of the white ones.
import SwiftUI

struct PianoOctave: View {
    /// Pitch classes (0 is C) that are down.
    let selected: Set<Int>
    var height: CGFloat = 170
    let toggle: (Int) -> Void

    private static let whites = [0, 2, 4, 5, 7, 9, 11]
    private static let names = [0: "C", 2: "D", 4: "E", 5: "F", 7: "G", 9: "A", 11: "B"]
    /// Black keys and the white key they stand to the right of.
    private static let blacks = [(1, 0), (3, 1), (6 , 3), (8, 4), (10, 5)]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width / 7
            ZStack(alignment: .topLeading) {
                HStack(spacing: 2) {
                    ForEach(Self.whites, id: \.self) { pc in
                        Button { toggle(pc) } label: {
                            Text(Self.names[pc] ?? "").font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(selected.contains(pc) ? k7.onAccent : Color(white: 0.25))
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 10)
                                .background(selected.contains(pc) ? k7.accent : Color(white: 0.94), in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Self.names[pc] ?? "").accessibilityAddTraits(selected.contains(pc) ? .isSelected : [])
                    }
                }
                ForEach(Self.blacks, id: \.0) { pc, left in
                    Button { toggle(pc) } label: {
                        RoundedRectangle(cornerRadius: 5).fill(selected.contains(pc) ? k7.accent : Color(white: 0.1))
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(k7.hairlineCard))
                            .frame(width: w * 0.62, height: height * 0.6).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: w * CGFloat(left + 1) - w * 0.31)
                    .accessibilityLabel(["C♯", "D♯", "F♯", "G♯", "A♯"][[1, 3, 6, 8, 10].firstIndex(of: pc) ?? 0])
                    .accessibilityAddTraits(selected.contains(pc) ? .isSelected : [])
                }
            }
        }
        .frame(height: height)
    }
}
