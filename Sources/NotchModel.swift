import SwiftUI

final class NotchModel: ObservableObject {
    enum State { case closed, hover, open }
    enum Tab { case home, shelf }
    enum Activity: Equatable { case none, media }

    @Published var state: State = .closed
    @Published var tab: Tab = .home
    @Published var activity: Activity = .none
    @Published var notchSize = CGSize(width: 190, height: 32)
    @Published var dropTargeted = false

    // Werden vom Controller gesetzt
    var requestOpen: () -> Void = {}
    var showMenu: () -> Void = {}
    var showEditor: () -> Void = {}

    @Published var openBodyWidth: CGFloat = 580
    static let contentHeight: CGFloat = 168

    var isOpen: Bool { state == .open }
    var openHeight: CGFloat { notchSize.height + Self.contentHeight }

    /// Breite des zusätzlichen Bereichs links und rechts, wenn eine Live-Aktivität läuft
    var activityWing: CGFloat { notchSize.height + 14 }

    var topRadius: CGFloat { isOpen ? 14 : 4 }

    var bottomRadius: CGFloat {
        switch state {
        case .open: return 32
        case .hover: return 13
        case .closed: return activity == .none ? 9 : 12
        }
    }

    /// Gesamtgröße der Form inklusive der nach außen gebogenen oberen Ecken
    var shapeSize: CGSize {
        let flare = 2 * topRadius
        let n = notchSize
        let wings: CGFloat = activity == .none ? 0 : 2 * activityWing
        switch state {
        case .closed:
            return CGSize(width: n.width - 2 + wings + flare, height: n.height - 1)
        case .hover:
            return CGSize(width: n.width + 18 + wings + flare, height: n.height + 5)
        case .open:
            return CGSize(width: openBodyWidth + flare, height: openHeight)
        }
    }
}
