import Foundation

/// How Bezelcut plays an app by itself, with no one to say what to show: rules over what a screen
/// shows (a `SimulatorTree`) that find its tab bar, its main button, the buttons that get past
/// onboarding, and what mustn't be tapped (a purchase, a deletion, signing out) or can't be got
/// past (a sign-in).
public enum TakePlanner {
    /// One thing done in a take, found again on the screen by its words when it's played.
    public enum Step: Equatable, Sendable {
        /// A tap on the element with this label (a tab, a button): of several with the same
        /// label, the `nth` down the screen.
        case tap(label: String, nth: Int = 0)
        /// A tap on a spot of the screen (0...1 from its top left) where something is drawn that
        /// the app gives no name to: `what` is what's there, as whoever chose it saw it.
        case tapAt(x: Double, y: Double, what: String)
        /// Text typed into the field with this label, and return pressed after it or not.
        case type(label: String, nth: Int = 0, text: String, submit: Bool)
        /// A finger drawn up the screen, to show what's below.
        case scroll
        /// Back to the screen before: the back button, else a swipe from the left edge.
        case back
    }

    /// Why an app can't be played by itself from where it is.
    public enum Wall: Equatable, Sendable {
        case signIn
        case notInFront
    }

    // MARK: Reading a screen

    /// The tab bar's tabs, left to right: two to six buttons along the bottom of the screen, in a
    /// row of the same height. Empty when there's none.
    public static func tabBar(in tree: SimulatorTree) -> [SimulatorTree.Element] {
        let low = tree.elements.filter { ($0.isButton || $0.isSelected) && !$0.isKeyboardKey && $0.frame.midY > 0.84 && $0.frame.height < 0.12 && $0.label?.isEmpty == false }
        // The row with the most of them, sharing a middle.
        var best: [SimulatorTree.Element] = []
        for one in low {
            let row = low.filter { abs($0.frame.midY - one.frame.midY) < 0.02 && abs($0.frame.height - one.frame.height) < 0.03 }
            if row.count > best.count { best = row }
        }
        guard (2...6).contains(best.count) else { return [] }
        // Spread across the screen, not a cluster of buttons in one corner.
        let xs = best.map(\.frame.midX)
        guard (xs.max() ?? 0) - (xs.min() ?? 0) > 0.4 else { return [] }
        return best.sorted { $0.frame.midX < $1.frame.midX }
    }

    /// Words a button mustn't have to be tapped by itself: it spends, deletes, leaves, reports or
    /// sends something somewhere, or opens what isn't the app.
    static let unsafe = ["buy", "purchase", "subscribe", "subscription", "pay", "checkout", "check out", "order",
                         "delete", "remove", "erase", "reset", "clear all", "discard", "sign out", "log out", "logout", "sign off",
                         "report", "block", "unfollow", "cancel subscription", "call", "send", "post", "publish", "share",
                         "rate", "review", "restore purchases", "upgrade", "try free", "free trial", "start trial", "unlock",
                         "trial", "premium", "days free", "day free", "week free", "month free", "for free", "start free",
                         "go pro", "get pro", "join", "donate", "tip",
                         // What changes the person's own data: a saved verse, a like, a follow.
                         "save", "like", "favorite", "favourite", "bookmark", "follow", "pin", "archive", "mark",
                         "privacy policy", "terms", "website", "learn more", "help", "support", "feedback", "contact"]

    /// Whether a button with `label` may be tapped by itself.
    public static func isSafe(_ label: String) -> Bool {
        if ["$", "£", "€", "/month", "/year"].contains(where: label.lowercased().contains) { return false }
        // A control named only by its identifier runs its words together (buyButton,
        // deleteAccount2): split where the case changes or a digit starts, so they're seen.
        var spaced = ""
        var before: Character?
        for c in label {
            if let b = before, (b.isLowercase && c.isUppercase) || (b.isLetter && c.isNumber) || (b.isNumber && c.isLetter) { spaced.append(" ") }
            spaced.append(c)
            before = c
        }
        // Whole words: "order" stops "Order now", not "Reorder".
        let words = " " + spaced.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ") + " "
        return !unsafe.contains { words.contains(" " + $0 + " ") }
    }

    /// The words of a paywall: a price by the week, month or year, a trial, a subscription.
    static let paywallWords = ["free trial", "restore purchase", "/month", "/year", "/week", "per month", "per year", "per week", "subscribe", "subscription"]

    /// Buttons that are only furniture: a screen's own controls round its edge, not its content.
    static let furniture = ["back", "close", "cancel", "done", "dismiss", "settings", "more", "menu", "edit", "search", "filter",
                            "sort", "info", "about", "account", "profile", "notifications", "hide", "show", "minus", "plus",
                            "decrement", "increment"]

    /// The words that get past onboarding and a first-run prompt, best first.
    static let onward = ["get started", "start", "continue", "next", "let's go", "lets go", "begin", "skip", "not now", "maybe later",
                         "later", "no thanks", "no, thanks", "ok", "okay", "got it", "allow", "allow while using app", "allow once", "dismiss", "close", "done"]

    /// The button that moves a first-run screen on (Continue, Get started, Not now…); nil when
    /// there's none, or when the app is past its first run (it has a tab bar).
    public static func onwardButton(in tree: SimulatorTree) -> SimulatorTree.Element? {
        guard tabBar(in: tree).isEmpty else { return nil }
        let buttons = tree.elements.filter { $0.isTappable && $0.label != nil }
        for words in onward {
            if let found = buttons.first(where: { $0.label!.lowercased().trimmingCharacters(in: .whitespaces) == words }) { return found }
        }
        // A paywall's way out, in more words: "Close and continue with the free puzzle".
        return buttons.first { b in
            let label = b.label!.lowercased()
            return ["close and continue", "continue with", "continue without", "no thanks", "skip for now"].contains(where: label.hasPrefix) && isSafe(label)
        }
    }

    /// On a system alert over the app (a permission, a notification prompt), the button that lets
    /// it go on: Allow While Using App, else Allow, Allow Once, OK. Nil when there's none.
    public static func allowButton(in tree: SimulatorTree) -> SimulatorTree.Element? {
        guard !storeSheet(tree) else { return nil }
        let buttons = tree.elements.filter { $0.isTappable && $0.label != nil }
        for words in ["allow while using app", "allow", "allow once", "ok", "continue"] {
            if let found = buttons.first(where: { $0.label!.lowercased().trimmingCharacters(in: .whitespaces) == words }) { return found }
        }
        return nil
    }

    /// Whether the app is drawn on its side (the Simulator turned): its words run up the screen,
    /// each label taller than it's wide, as the screen is read in its upright coordinates.
    public static func isSideways(_ tree: SimulatorTree) -> Bool {
        let w = max(1, tree.size.width), h = max(1, tree.size.height)
        let words = tree.elements.filter { ($0.label ?? "").count >= 4 }
        let tall = words.filter { $0.frame.height * h > $0.frame.width * w * 1.5 }.count
        let wide = words.filter { $0.frame.width * w > $0.frame.height * h * 1.5 }.count
        return tall >= 2 && tall > wide
    }

    /// Whether a system sheet over the app is the App Store's: signing in to an Apple Account,
    /// a purchase or a subscription. Never answered, whatever its buttons say.
    public static func storeSheet(_ tree: SimulatorTree) -> Bool {
        let words = tree.elements.map { (($0.label ?? "") + " " + ($0.value ?? "")).lowercased() }.joined(separator: " ")
        return ["apple account", "apple id", "sign in", "password", "purchase", "subscri", "app store", "in-app", "confirm with",
                "double-click", "payment"].contains { words.contains($0) }
    }

    /// Whether a screen is still loading: words that trail off ("Finding loops…", "Loading"), or
    /// its wide main button greyed out until it's ready.
    public static func isLoading(_ tree: SimulatorTree) -> Bool {
        tree.elements.contains { e in
            let label = (e.label ?? "").trimmingCharacters(in: .whitespaces)
            if label.hasSuffix("…") || label.hasSuffix("...") || label.lowercased().hasPrefix("loading") { return true }
            return e.isButton && e.isDisabled && e.frame.width > 0.5 && e.frame.minY > 0.5
        }
    }

    /// Whether a screen says something went wrong or nothing was found ("Couldn't find a walking
    /// loop from here", "No results", "Try again"): nothing to show off in a video.
    public static func failed(_ tree: SimulatorTree) -> Bool {
        let phrases = ["couldn't", "couldn’t", "could not", "something went wrong", "try again", "no results", "nothing found",
                       "not found", "unable to", "failed to", "no connection", "you're offline", "you’re offline"]
        return tree.elements.contains { e in
            let words = ((e.label ?? "") + " " + (e.value ?? "")).lowercased()
            return phrases.contains { words.contains($0) } || (e.isHeader && words.hasPrefix("no ") && words.hasSuffix(" yet"))
        }
    }

    /// Why the app can't be played from here: it's asking to be signed into (a password field,
    /// or a sign-in button with no tab bar), or it isn't the app in front.
    public static func wall(in tree: SimulatorTree, app: String) -> Wall? {
        if tree.app != app { return .notInFront }
        let words = tree.elements.compactMap { $0.label?.lowercased() }
        let password = tree.elements.contains { $0.isTextEntry && ($0.label?.lowercased().contains("password") ?? false) }
        let signIn = words.contains { ["sign in", "log in", "login", "sign in with apple", "continue with apple", "continue with google", "create account", "sign up"].contains($0) }
        if password || (signIn && tabBar(in: tree).isEmpty) { return .signIn }
        return nil
    }

    /// Whether a screen sells something (a paywall): it names a price or a trial.
    public static func sells(_ tree: SimulatorTree) -> Bool {
        tree.elements.contains { e in
            let words = ((e.label ?? "") + " " + (e.value ?? "")).lowercased()
            return words.contains("$") || words.contains("£") || words.contains("€") || words.contains("free trial")
                || words.contains("/month") || words.contains("/year") || words.contains("per month") || words.contains("restore purchases")
        }
    }

    /// Whether a screen is a paywall: it offers a trial or a subscription. (Narrower than
    /// `sells`, which any price sets off: a shop's own screens are full of prices and are what
    /// its video shows.)
    public static func paywall(_ tree: SimulatorTree) -> Bool {
        tree.elements.contains { e in
            let words = ((e.label ?? "") + " " + (e.value ?? "")).lowercased()
            return paywallWords.contains(where: words.contains)
        }
    }

    /// The screen's main button: what a person would tap first to see the app do its thing. The
    /// largest safe button in the content (not the tab bar, not a screen's own furniture), wide
    /// buttons first (a call to action), then low on the screen (where they sit).
    public static func mainButton(in tree: SimulatorTree, tried: Set<String> = []) -> SimulatorTree.Element? {
        let tabs = Set(tabBar(in: tree).compactMap(\.label))
        let candidates = tree.elements.filter { e in
            guard e.isButton, !e.isDisabled, !e.isKeyboardKey, let label = e.label?.trimmingCharacters(in: .whitespaces), !label.isEmpty,
                  !tabs.contains(label), !tried.contains(label), isSafe(label) else { return false }
            // In the content: below the navigation bar, above the tab bar.
            guard e.frame.minY > 0.08, e.frame.maxY < 0.95 else { return false }
            let lower = label.lowercased()
            if furniture.contains(where: { lower == $0 || lower.hasPrefix($0 + " ") }) { return false }
            // Long labels are rows of a list or descriptions, not buttons with a verb.
            return label.split(separator: " ").count <= 6
        }
        return candidates.max { a, b in score(a) < score(b) }
    }

    static func score(_ e: SimulatorTree.Element) -> Double {
        let area = e.frame.width * e.frame.height
        let wide = e.frame.width > 0.5 ? 1.0 : 0
        return wide * 10 + Double(area) * 40 + Double(e.frame.midY)
    }

    /// A choice to make on the screen, which shows the app answering: in a row of two to six
    /// buttons alike (a segmented control, chips of times or sizes) or a column of them (routes,
    /// plans to pick from) with one chosen, the one after it (else the one before). Not the tab
    /// bar. Nil when there's none.
    public static func choice(in tree: SimulatorTree) -> SimulatorTree.Element? {
        let tabs = Set(tabBar(in: tree).compactMap(\.label))
        let buttons = tree.elements.filter { $0.isButton && !$0.isDisabled && !$0.isKeyboardKey && $0.label.map { !$0.isEmpty && !tabs.contains($0) && isSafe($0) } == true
            && $0.frame.minY > 0.08 && $0.frame.maxY < 0.95 }
        for chosen in buttons where chosen.isSelected {
            // Side by side (chips, a segmented control), else one above another (a list to pick from).
            let row = buttons.filter { abs($0.frame.midY - chosen.frame.midY) < 0.01 && abs($0.frame.height - chosen.frame.height) < 0.01
                && abs($0.frame.width - chosen.frame.width) < 0.05 }.sorted { $0.frame.minX < $1.frame.minX }
            let column = buttons.filter { abs($0.frame.minX - chosen.frame.minX) < 0.01 && abs($0.frame.height - chosen.frame.height) < 0.015
                && abs($0.frame.width - chosen.frame.width) < 0.02 }.sorted { $0.frame.minY < $1.frame.minY }
            for line in [row, column] {
                guard (2...6).contains(line.count), line.filter(\.isSelected).count == 1, let at = line.firstIndex(of: chosen) else { continue }
                return at + 1 < line.count ? line[at + 1] : line[at - 1]
            }
        }
        return nil
    }

    /// The element labelled `label` on the screen now: exactly (the `nth` of them, when several
    /// are; one with no label goes by its identifier), else the first that starts with it.
    public static func find(_ label: String, nth: Int = 0, in tree: SimulatorTree) -> SimulatorTree.Element? {
        let exact = tree.elements.filter { $0.label == label || TakeBrain.name(of: $0) == label }
        if !exact.isEmpty { return exact.indices.contains(nth) ? exact[nth] : exact[0] }
        return tree.elements.first { $0.label?.hasPrefix(label) == true }
    }

    /// A headline from the app's own words on its first screen: its first heading of two to
    /// seven words (most apps open on one that says what they do). Nil when it has none.
    public static func headline(in tree: SimulatorTree) -> String? {
        let headers = tree.elements.filter { $0.isHeader && $0.frame.minY > 0.08 }.compactMap(\.label)
        return headers.first { label in
            let n = label.split(separator: " ").count
            return (2...7).contains(n) && label.count <= 48
        }
    }

    /// Whether two screens are the same screen: most of what's on them is.
    public static func same(_ a: SimulatorTree, _ b: SimulatorTree) -> Bool {
        let la = Set(a.elements.compactMap(\.label)), lb = Set(b.elements.compactMap(\.label))
        guard !la.isEmpty || !lb.isEmpty else { return true }
        return Double(la.intersection(lb).count) / Double(max(la.union(lb).count, 1)) > 0.7
    }
}
