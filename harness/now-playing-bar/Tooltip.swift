import SwiftUI

@objc(HarnessInformation)
final class HarnessInformation: NSObject {
    private struct Item: Hashable {
        let id: String
        let title: String
        let subtitle: String
    }

    @objc(itemWithID:title:subtitle:)
    static func item(id: String, title: String, subtitle: String) -> Any {
        Item(id: id, title: title, subtitle: subtitle)
    }

    @MainActor @objc(bindPlaylistIn:id:title:subtitle:)
    static func bindPlaylist(in list: UICollectionView, id: String?, title: String, subtitle: String) -> NSObject {
        guard let id else { return bind(0, in: list) }
        return bind(Item(id: id, title: title, subtitle: subtitle), in: list)
    }

    @MainActor private static func bind<T: Hashable & Sendable>(_ item: T, in list: UICollectionView) -> NSObject {
        let source = UICollectionViewDiffableDataSource<Int, T>(collectionView: list) { view, path, _ in
            view.dequeueReusableCell(withReuseIdentifier: "information", for: path)
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, T>()
        snapshot.appendSections([0])
        snapshot.appendItems([item])
        source.apply(snapshot, animatingDifferences: false)
        return source
    }
}

private struct ElementView: View {
    struct Props {
        struct Title { let text: String }
        let text: Title
    }
    let props: Props
    var body: some View {
        HStack {
            Text(props.text.text)
            Button("Change") {}
        }
    }
}

@objc(SGHarnessTooltip)
final class SGHarnessTooltip: NSObject {
    @MainActor @objc(hostWithTitle:)
    static func host(title: String) -> UIViewController {
        let element = ElementView(props: .init(text: .init(text: title)))
        return UIHostingController(rootView: AnyView(AnyView(element).environment(\.colorScheme, .light)))
    }
}
