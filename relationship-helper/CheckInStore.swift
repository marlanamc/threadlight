import Foundation
import Observation
import SwiftUI

struct CheckInPerson: Identifiable, Codable {
    var id: UUID = UUID()
    var name: String
    var phone: String
    var intervalDays: Int
    var lastCheckIn: Date?

    var daysSince: Int {
        guard let last = lastCheckIn else { return Int.max }
        return Calendar.current.dateComponents([.day], from: last, to: Date()).day ?? 0
    }

    var isDue: Bool { daysSince >= intervalDays }

    var statusLabel: String {
        guard let _ = lastCheckIn else { return "Never reached out" }
        if daysSince == 0 { return "Checked in today" }
        return "\(daysSince)d ago — due every \(intervalDays)d"
    }
}

@Observable
class CheckInStore {
    var people: [CheckInPerson] = []

    private let key = "checkin_people"

    init() { load() }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([CheckInPerson].self, from: data)
        else {
            people = [CheckInPerson(name: "Mom", phone: "", intervalDays: 7, lastCheckIn: nil)]
            return
        }
        people = decoded
    }

    func save() {
        if let encoded = try? JSONEncoder().encode(people) {
            UserDefaults.standard.set(encoded, forKey: key)
        }
    }

    func markCheckedIn(_ person: CheckInPerson) {
        if let i = people.firstIndex(where: { $0.id == person.id }) {
            people[i].lastCheckIn = Date()
            save()
        }
    }

    func add(_ person: CheckInPerson) {
        people.append(person)
        save()
    }

    func delete(at offsets: IndexSet) {
        people.remove(atOffsets: offsets)
        save()
    }

    func delete(_ person: CheckInPerson) {
        people.removeAll { $0.id == person.id }
        save()
    }
}
