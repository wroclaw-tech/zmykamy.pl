import Foundation

nonisolated struct TripProgress: Decodable, Sendable {
    struct Packing: Decodable, Sendable {
        let mine: Count
        let shared: Count
    }

    struct Count: Decodable, Equatable, Sendable {
        let packedCount: Int
        let totalCount: Int
    }

    struct Tasks: Decodable, Sendable {
        let doneCount: Int
        let totalCount: Int
    }

    struct Polls: Decodable, Sendable {
        let openCount: Int
        let awaitingMyVoteCount: Int
    }

    let packing: Packing
    let tasks: Tasks
    let polls: Polls
}

nonisolated struct TripDetailsResponse: Decodable, Sendable {
    let progress: TripProgress
}
