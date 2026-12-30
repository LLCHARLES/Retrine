import UIKit

// UIKit's Swift generic source doesn't expose itemIdentifierForIndexPath: to Objective-C.
@MainActor private protocol BarInformationSource {
    associatedtype ItemIdentifierType
    func itemIdentifier(for indexPath: IndexPath) -> ItemIdentifierType?
}

extension UICollectionViewDiffableDataSource: BarInformationSource {}

extension SGStoredField {
    @MainActor @objc(barItemAt:source:)
    static func barItem(at path: IndexPath, source: AnyObject?) -> Any? {
        (source as? any BarInformationSource)?.itemIdentifier(for: path)
    }
}
