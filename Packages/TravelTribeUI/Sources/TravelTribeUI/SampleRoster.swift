import TTDomain
import TTTestSupport

/// Maps traveller ids to display names for the seeded demo trip.
///
/// Milestone 1 has no real member directory — that arrives with accounts and the sync
/// backend — so the app resolves the handful of sample travellers here. Real membership
/// lookup will replace this with a `MembershipRepository` query.
enum SampleRoster {
    static let mia = SampleData.traveler(2, name: "Mia").id
    static let leo = SampleData.traveler(3, name: "Leo").id
    static let ava = SampleData.traveler(4, name: "Ava").id

    static func members(currentUser: TravelerID) -> [TravelerID] {
        [currentUser, mia, leo, ava]
    }

    static func name(for id: TravelerID, currentUser: TravelerID) -> String {
        switch id {
        case currentUser: "You"
        case mia: "Mia"
        case leo: "Leo"
        case ava: "Ava"
        default: "Traveller"
        }
    }

    static func initials(for id: TravelerID, currentUser: TravelerID) -> String {
        let name = name(for: id, currentUser: currentUser)
        return String(name.prefix(2)).uppercased()
    }

    static func emoji(for id: TravelerID, currentUser: TravelerID) -> String {
        switch id {
        case currentUser: "🧭"
        case mia: "📷"
        case leo: "🍕"
        case ava: "🎉"
        default: "🙂"
        }
    }
}
