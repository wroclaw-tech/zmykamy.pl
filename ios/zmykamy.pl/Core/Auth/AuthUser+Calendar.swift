import Foundation

extension AuthUser {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "pl_PL")
        calendar.firstWeekday = Calendar.current.firstWeekday
        return calendar
    }
}
