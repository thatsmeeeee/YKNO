import Foundation

struct ErrorPresentation: Equatable {
    let title: String
    let message: String
    let recoverySuggestion: String?

    init(title: String, message: String, recoverySuggestion: String? = nil) {
        self.title = title
        self.message = message
        self.recoverySuggestion = recoverySuggestion
    }
}

protocol ErrorPresentable {
    var presentation: ErrorPresentation { get }
}

extension Error {
    var presentation: ErrorPresentation {
        if let presentable = self as? ErrorPresentable {
            return presentable.presentation
        }
        return ErrorPresentation(
            title: "Something went wrong",
            message: localizedDescription,
            recoverySuggestion: nil
        )
    }
}
