import Foundation

enum JellyfinError: LocalizedError {
    case invalidServer
    case invalidResponse
    case noPlayableStream
    case decoding
    case http(status: Int, message: String?)
    case network(URLError.Code)

    var errorDescription: String? {
        switch self {
        case .invalidServer:
            return "CHECK THE SERVER ADDRESS."
        case .invalidResponse, .decoding:
            return "THE SERVER SENT AN UNKNOWN RESPONSE."
        case .noPlayableStream:
            return "THIS TITLE HAS NO PLAYABLE STREAM."
        case .http(let status, let message):
            if status == 401 { return "CHECK THE USERNAME OR PASSWORD." }
            if status == 403 { return "THIS ACCOUNT CAN'T OPEN THAT." }
            return message?.uppercased() ?? "SERVER ERROR \(status)."
        case .network(let code):
            switch code {
            case .cannotFindHost, .dnsLookupFailed:
                return "CAN'T FIND THAT SERVER. CHECK THE ADDRESS OR DNS."
            case .cannotConnectToHost:
                return "THE SERVER REFUSED THE CONNECTION. CHECK ITS PORT."
            case .timedOut:
                return "THE SERVER TOOK TOO LONG TO ANSWER."
            case .notConnectedToInternet, .networkConnectionLost:
                return "CHECK THIS DEVICE'S NETWORK CONNECTION."
            default:
                return "CAN'T REACH THE SERVER."
            }
        }
    }
}
