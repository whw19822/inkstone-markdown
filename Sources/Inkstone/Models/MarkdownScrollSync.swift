import Foundation

enum MarkdownScrollSync {
    static let documentIDKey = "documentID"
    static let sourceLocationKey = "sourceLocation"

    static func userInfo(documentID: UUID, sourceLocation: Int) -> [AnyHashable: Any] {
        [
            documentIDKey: documentID,
            sourceLocationKey: sourceLocation
        ]
    }

    static func sourceLocation(from notification: Notification, documentID: UUID) -> Int? {
        guard notification.userInfo?[documentIDKey] as? UUID == documentID else { return nil }
        if let location = notification.userInfo?[sourceLocationKey] as? Int {
            return location
        }
        return (notification.userInfo?[sourceLocationKey] as? NSNumber)?.intValue
    }
}

extension Notification.Name {
    static let editorScrollPositionDidChange = Notification.Name("Inkstone.editorScrollPositionDidChange")
    static let previewScrollPositionDidChange = Notification.Name("Inkstone.previewScrollPositionDidChange")
}
