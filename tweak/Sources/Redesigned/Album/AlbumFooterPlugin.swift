import UIKit

@MainActor private protocol AlbumSections {
    func isRecommendation(_ index: Int) -> Bool
}

extension UICollectionViewDiffableDataSource: AlbumSections {
    fileprivate func isRecommendation(_ index: Int) -> Bool {
        guard let section = sectionIdentifier(for: index),
              let plugin = Mirror(reflecting: section).descendant("afterItemListSection") else { return false }
        return String(describing: plugin) == "albumYouMightAlsoLike"
    }
}

@objc(SGRAlbumFooterPlugin)
final class SGRAlbumFooterPlugin: NSObject {
    @MainActor @objc(isRecommendation:inList:)
    static func isRecommendation(_ index: Int, in list: UICollectionView) -> Bool {
        (list.dataSource as? AlbumSections)?.isRecommendation(index) == true
    }
}
