import UIKit

private enum Plugin { case albumYouMightAlsoLike }
private enum Section: Hashable { case afterItemListSection(Plugin) }

@objc(FooterFixture)
final class FooterFixture: NSObject {
    @MainActor @objc(sourceFor:)
    static func source(for list: UICollectionView) -> NSObject {
        let source = UICollectionViewDiffableDataSource<Section, Int>(collectionView: list) { _, _, _ in nil }
        var snapshot = NSDiffableDataSourceSnapshot<Section, Int>()
        snapshot.appendSections([.afterItemListSection(.albumYouMightAlsoLike)])
        snapshot.appendItems([0, 1])
        source.applySnapshotUsingReloadData(snapshot)
        return source
    }
}
