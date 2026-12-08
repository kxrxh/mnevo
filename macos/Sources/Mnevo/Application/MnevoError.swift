import Foundation

struct MnevoError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
