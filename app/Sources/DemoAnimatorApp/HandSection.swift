import AnimatorKit
import SwiftUI

/// A hand holding the phone: its thumb plays the recording's taps, and a second hand reaches in
/// for the ones the thumb can't reach. Only round a 3D phone.
struct DeviceHandSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        if Hands.holds(model.style) {
            InspectorSection("Hand", id: "deviceHand", isOn: Binding(
                get: { model.style.hand != 0 },
                set: { model.style.hand = $0 ? Hands.Skin.medium.rawValue : 0 })) {
                InspectorSegmented("Skin", selection: $model.style.hand,
                                   items: Hands.Skin.allCases.map { SegmentItem($0.rawValue, $0.title) })
                InspectorSegmented("Holds With", selection: $model.style.handLeft,
                                   items: [SegmentItem(true, "Left"), SegmentItem(false, "Right")])
                Toggle("Second Hand for Far Taps", isOn: $model.style.handPointer)
                    .help("The other hand reaches in to press the taps the thumb can't reach. Off, those show as ripples only.")
            }
            .help("A hand holds the phone and its thumb plays the recording's taps.")
        }
    }
}
