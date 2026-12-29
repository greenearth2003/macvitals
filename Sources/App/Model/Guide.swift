import SwiftUI

/// The tour shown the first time the app opens. It points at the real window, and some steps wait for a click there.
@MainActor
final class Guide: ObservableObject {
    static let key = "guideSeen"
    static var seen: Bool { UserDefaults.standard.bool(forKey: key) }

    enum Step: Int, CaseIterable { case welcome, heat, battery, ports, apps, floating, alerts, finish }
    /// nil while the tour is closed. Kept here and not in a view, because switching the language rebuilds the views.
    @Published private(set) var step: Step?
    /// Called when the tour ends or is skipped.
    var closed: () -> Void = {}
    var hasBattery: () -> Bool = { true }
    var steps: [Step] { Step.allCases.filter { $0 != .battery || hasBattery() } }

    func open() { step = .welcome }
    func next() {
        guard let step else { return }
        if let following = steps.first(where: { $0.rawValue > step.rawValue }) { self.step = following } else { close() }
    }
    func back() {
        guard let step else { return }
        self.step = steps.last { $0.rawValue < step.rawValue } ?? step
    }
    func close() {
        guard step != nil else { return }
        step = nil
        UserDefaults.standard.set(true, forKey: Self.key)
        closed()
    }
}

/// Parts of the window that the tour points at.
enum GuideTarget: Hashable { case heat, tab(Pages.Section), forecast, ports, apps, floating, settings }

struct GuideTargets: PreferenceKey {
    static let defaultValue: [GuideTarget: Anchor<CGRect>] = [:]
    static func reduce(value: inout [GuideTarget: Anchor<CGRect>], nextValue: () -> [GuideTarget: Anchor<CGRect>]) { value.merge(nextValue()) { $1 } }
}
extension View {
    func guide(_ target: GuideTarget) -> some View {
        id(target).anchorPreference(key: GuideTargets.self, value: .bounds) { [target: $0] }
    }
}
