import Foundation

struct MnevoError: LocalizedError {
    let message: String
    var retryable = false
    var errorDescription: String? { message }
}
