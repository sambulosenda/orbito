import AnimatorKit
import Foundation
import Observation
import SwiftUI

#if !APP_STORE
/// Where a licence is sold and checked: Polar (polar.sh). A purchase there comes with a licence
/// key; the calls below are the ones Polar leaves open to an app in its customer's hands, with
/// no secret to keep (https://polar.sh/docs/features/benefits/license-keys).
enum Polar {
    /// The organisation's ID on Polar. Empty: the app isn't being sold yet, and nothing in this
    /// file does anything (no mark on exports, no Licence in Settings).
    ///
    /// A constant on purpose. Read from anywhere its user can reach (a setting, the environment),
    /// it would let anyone name an organisation of their own and write themselves a key.
    static let organizationID = "49b8d7bb-a6d2-4ba1-bbfc-d599311fe91d"
    /// The licence that is this app's (Polar calls it a benefit). The organisation sells other
    /// apps too, and a key bought for one of those must not take the mark off this one.
    static let benefitID = "b5368142-82c2-4eda-be60-009752bcb670"
    /// The page a licence is bought on. Empty: no Buy button.
    static let checkout = "https://buy.polar.sh/polar_cl_MVBE1tMIeI9XySDZPBKv6Hy4R3SfPT4Sk79HG40VYNa"

    static var checkoutURL: URL? { checkout.isEmpty ? nil : URL(string: checkout) }

    private static let api = URL(string: "https://api.polar.sh/v1/customer-portal/license-keys")!
    /// Nothing kept between calls: no cookies, no cache.
    private static let session = URLSession(configuration: .ephemeral)

    /// What matters of an answer.
    struct Reply: Sendable {
        var status: Int
        /// An activation's ID (`activate`).
        var id: String?
        /// The key is good (`validate`).
        var granted = false
        /// The key counts the Macs it is used on (`validate`).
        var limitsActivations = false
        /// The licence the key is for.
        var benefitID: String?
    }

    /// Throws only when the server couldn't be reached.
    static func post(_ call: String, _ body: [String: String]) async throws -> Reply {
        var request = URLRequest(url: api.appendingPathComponent(call))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: request)
        var reply = Reply(status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            reply.id = json["id"] as? String
            reply.granted = json["status"] as? String == "granted"
            reply.limitsActivations = json["limit_activations"] is NSNumber
            // An activation carries its key inside it.
            reply.benefitID = (json["benefit_id"] ?? (json["license_key"] as? [String: Any])?["benefit_id"]) as? String
        }
        return reply
    }
}

/// Whether this copy of the app has been paid for. Until it has, everything works and exports
/// carry a small "Made with Bezelcut" mark (`Watermark`); a licence key takes the mark off.
///
/// The key is checked with Polar when it is entered and about once a day after that, when
/// there's a connection. Without one the app carries on as it was: nobody loses what they paid
/// for by being offline.
@MainActor
@Observable
final class Licence {
    static let shared = Licence()

    /// True where the app is sold with a key: the copy downloaded directly, once `Polar` is
    /// filled in. The App Store's copy isn't: it has no access to the network, and what is sold
    /// in an app from the store has to be bought through the store.
    static let offered = !Polar.organizationID.isEmpty && !FileAccess.sandboxed

    private static let keyName = "licenceKey", activationName = "licenceActivation", checkedName = "licenceChecked"

    private(set) var key: String?
    /// This Mac's place among the Macs the key is used on, for keys that count them.
    private var activationID: String?
    /// Waiting for Polar's answer.
    private(set) var working = false
    /// What went wrong last, in words for the person at the keyboard.
    var problem: String?

    private init() {
        key = UserDefaults.standard.string(forKey: Self.keyName)
        activationID = UserDefaults.standard.string(forKey: Self.activationName)
    }

    var isLicensed: Bool { key != nil }
    /// Whether an export made now carries the mark.
    var marksExports: Bool { Self.offered && !isLicensed }
    /// The key with all but its last characters hidden, to show which one is in use.
    var shownKey: String { key.map { "••••" + $0.suffix(6) } ?? "" }

    private func keep(key: String?, activation: String?) {
        self.key = key
        activationID = activation
        let defaults = UserDefaults.standard
        defaults.set(key, forKey: Self.keyName)
        defaults.set(activation, forKey: Self.activationName)
        defaults.set(key == nil ? nil : Date(), forKey: Self.checkedName)
    }

    private static let unreachable = "The licence server couldn't be reached. Check the internet connection and try again."

    /// Takes a key typed or pasted in. Sets `problem` when it isn't accepted.
    func activate(_ entered: String) async {
        let key = entered.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.offered, !key.isEmpty, !working else { return }
        working = true
        problem = nil
        defer { working = false }
        let who = ["key": key, "organization_id": Polar.organizationID]
        do {
            let made = try await Polar.post("activate", who.merging(["label": "Mac"]) { a, _ in a })
            switch made.status {
            case 200:
                guard let id = made.id else { problem = "The licence server gave an answer this version can't read. Try again later."; return }
                guard made.benefitID == Polar.benefitID else {
                    // A key for another of the organisation's apps. It has just been given a
                    // place on this Mac: hand that back, so the key isn't one Mac short where
                    // it belongs.
                    _ = try? await Polar.post("deactivate", who.merging(["activation_id": id]) { a, _ in a })
                    problem = "That key is for a different app, not Bezelcut."
                    return
                }
                keep(key: key, activation: id)
            case 403:
                // Either the key doesn't count Macs at all (then it only needs to be good), or
                // it has no place left, or it has been cancelled.
                let checked = try await Polar.post("validate", who.merging(["benefit_id": Polar.benefitID]) { a, _ in a })
                if checked.status == 200, checked.granted, !checked.limitsActivations {
                    keep(key: key, activation: nil)
                } else {
                    problem = "This key can't be used on this Mac. It is already in use on as many Macs as it allows, or it has been cancelled. Remove it from another Mac, or see your order on Polar."
                }
            case 404, 422:
                problem = "That key wasn't recognised. Copy it again from your order confirmation."
            default:
                problem = "The licence server gave an unexpected answer (\(made.status)). Try again later."
            }
        } catch {
            problem = Self.unreachable
        }
    }

    /// Takes the key off this Mac and gives back its place, so it can be used on another.
    func remove() async {
        guard let key, !working else { return }
        working = true
        problem = nil
        defer { working = false }
        if let activationID {
            // Only once Polar has let the place go (or says it never had it): otherwise the
            // key would be off this Mac and still counted against it.
            guard let reply = try? await Polar.post("deactivate", ["key": key, "organization_id": Polar.organizationID, "activation_id": activationID]),
                  reply.status == 204 || reply.status == 404 else {
                problem = Self.unreachable
                return
            }
        }
        keep(key: nil, activation: nil)
    }

    /// At launch: asks Polar whether the key is still good, if it hasn't been asked today.
    /// A key Polar no longer knows (refunded, cancelled, removed from this Mac in the customer
    /// portal) comes off; no answer leaves things as they are.
    func recheckIfDue() {
        guard Self.offered, let key else { return }
        if let last = UserDefaults.standard.object(forKey: Self.checkedName) as? Date, Date().timeIntervalSince(last) < 24 * 3600 { return }
        var who = ["key": key, "organization_id": Polar.organizationID, "benefit_id": Polar.benefitID]
        if let activationID { who["activation_id"] = activationID }
        Task {
            guard let reply = try? await Polar.post("validate", who), self.key == key else { return }
            switch reply.status {
            case 200:
                if reply.granted && (reply.benefitID == nil || reply.benefitID == Polar.benefitID) {
                    UserDefaults.standard.set(Date(), forKey: Self.checkedName)
                } else {
                    keep(key: nil, activation: nil)
                    problem = "The licence key that was on this Mac is no longer valid, so exports carry the Bezelcut mark again."
                }
            case 404:
                keep(key: nil, activation: nil)
                problem = "The licence key that was on this Mac is no longer valid, so exports carry the Bezelcut mark again."
            default:
                break
            }
        }
    }
}

/// Settings › Licence: status, key details, and activation.
struct LicenceSettings: View {
    @State private var entered = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        let licence = Licence.shared
        Form {
            Section {
                HStack(spacing: 12) {
                    SettingsIconBadge(
                        systemImage: licence.isLicensed ? "checkmark.seal.fill" : "key.fill",
                        tint: licence.isLicensed ? .green : .secondary,
                        size: 36
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(licence.isLicensed ? "Bezelcut is Licensed" : "Free Mode")
                            .font(.headline)
                        Text(licence.isLicensed
                             ? "All exports are clean and carry no watermark."
                             : "Everything works; exports carry a small “\(Watermark.text)” mark.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    SettingsStatusPill(
                        title: licence.isLicensed ? "Active" : "Free",
                        tint: licence.isLicensed ? .green : .secondary,
                        showDot: licence.isLicensed
                    )
                }
                .padding(.vertical, 2)
            }

            if licence.isLicensed {
                Section("Activation") {
                    LabeledContent("Licence Key") {
                        Text(licence.shownKey)
                            .font(.body.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent {
                        HStack(spacing: 8) {
                            if licence.working {
                                ProgressView().controlSize(.small)
                            }
                            Button("Remove from This Mac", role: .destructive) {
                                Task { await licence.remove() }
                            }
                            .help("Frees the key to be used on another Mac")
                            .disabled(licence.working)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("This Mac")
                            Text("Frees this key so it can be activated on another Mac.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Section("Activate a Licence Key") {
                    HStack(spacing: 8) {
                        TextField("Licence Key", text: $entered, prompt: Text("Paste your licence key…"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .font(.body.monospaced())
                            .onSubmit(activate)
                            .disabled(licence.working)
                        if licence.working {
                            ProgressView().controlSize(.small)
                        }
                        Button("Activate", action: activate)
                            .disabled(entered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || licence.working)
                    }
                    if let url = Polar.checkoutURL {
                        LabeledContent {
                            Button {
                                openURL(url)
                            } label: {
                                HStack(spacing: 4) {
                                    Text("Buy a Licence")
                                    Image(systemName: "arrow.up.right")
                                        .font(.caption2.weight(.semibold))
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Need a licence?")
                                Text("$49 once · up to 3 Macs · commercial work · 15-day refund. Removes the “\(Watermark.text)” mark.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if let problem = licence.problem {
                Section {
                    SettingsFeedbackRow(message: problem, isError: true)
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func activate() {
        let key = entered
        Task {
            await Licence.shared.activate(key)
            if Licence.shared.isLicensed { entered = "" }
        }
    }
}

/// Beside an Export button (or after a finished export), while exports carry the mark: says so,
/// and where to take it off.
struct WatermarkNotice: View {
    var afterExport = false
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        if Licence.shared.marksExports {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(afterExport
                     ? "Want clean exports? Remove the “\(Watermark.text)” mark ($49 once)."
                     : "Exports carry a small “\(Watermark.text)” mark.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Remove It…") { SettingsNavigation.shared.open(.licence, using: openSettings) }
                    .buttonStyle(.link)
                    .help("Enter or buy a licence key in Settings")
            }
            .font(.callout)
        }
    }
}
#else
/// Mac App Store builds are paid upfront through the store and carry no external licensing,
/// checkout URLs, or export watermarks.
@MainActor
@Observable
final class Licence {
    static let shared = Licence()
    static let offered = false
    var isLicensed: Bool { true }
    var marksExports: Bool { false }
    private init() {}
    func recheckIfDue() {}
}

struct LicenceSettings: View {
    var body: some View { EmptyView() }
}

struct WatermarkNotice: View {
    var afterExport = false
    var body: some View { EmptyView() }
}
#endif
