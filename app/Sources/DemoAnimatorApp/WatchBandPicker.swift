import AnimatorKit
import SwiftUI

/// Keep a complete strap variant in the style so that the two controls
/// cannot produce a colour that doesn't belong to the selected strap.
struct WatchBandPicker: View {
    @Binding var selection: WatchBand
    let clay: Bool

    enum Family: String, CaseIterable {
        case ocean = "Ocean Band"
        case alpine = "Alpine Loop"
        case trail = "Trail Loop"
        case milanese = "Milanese Loop"

        var colours: [(band: WatchBand, title: String, rgb: UInt32?)] {
            switch self {
            case .ocean:
                [(.automatic, "Automatic", nil), (.oceanGrey, "Grey", 0xA2A69F),
                 (.oceanBlack, "Black", 0x3E4347), (.oceanKelp, "Kelp", 0x9CA254)]
            case .alpine:
                [(.alpineDesert, "Desert", 0xBA946B), (.alpineOlive, "Dark Olive", 0x52593B),
                 (.alpineBurgundy, "Burgundy", 0x732431)]
            case .trail:
                [(.trailBurgundy, "Burgundy", 0x521121), (.trailUmber, "Dark Umber", 0x4A2E26),
                 (.trailSand, "Sand", 0xC4B599)]
            case .milanese:
                [(.milaneseNatural, "Natural Titanium", 0xC7BFB3), (.milaneseBlack, "Black Titanium", 0x474542)]
            }
        }
    }

    private var family: Family {
        Family.allCases.first { $0.colours.contains { $0.band == selection } } ?? .ocean
    }

    var body: some View {
        InspectorPicker("Strap", selection: Binding(get: { family }, set: { next in
            if next != family, let first = next.colours.first { selection = first.band }
        })) {
            ForEach(Family.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .accessibilityIdentifier("watch.strap")
        if !clay {
            InspectorRow("Strap colour") {
                HStack(spacing: 5) {
                    ForEach(family.colours, id: \.band) { choice in
                        Button {
                            selection = choice.band
                        } label: {
                            ZStack {
                                if let rgb = choice.rgb {
                                    Circle().fill(Color(red: Double(rgb >> 16) / 255,
                                                        green: Double((rgb >> 8) & 255) / 255,
                                                        blue: Double(rgb & 255) / 255))
                                } else {
                                    Image(systemName: "circle.lefthalf.filled").font(.system(size: 16))
                                }
                                Circle().strokeBorder(.primary.opacity(0.17))
                            }
                            .frame(width: 18, height: 18)
                            .padding(3)
                            .overlay(Circle().strokeBorder(selection == choice.band ? Color.accentColor : .clear, lineWidth: 2))
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(choice.title)
                        .accessibilityAddTraits(selection == choice.band ? .isSelected : [])
                        .help(choice.band == .automatic ? "Automatic follows the titanium case finish" : choice.title)
                    }
                }
            }
        }
    }
}
