import UIKit

@objc(SPTFreeTierPlaylistEncoreHeaderViewController)
final class SnapHeader: UIViewController {
    @objc var parentScrollView: UIScrollView?
    @objc var accessoryHeight: CGFloat = 134
    @objc var finalAccessoryHeight: NSNumber?
    @objc var snapOffset: CGPoint {
        CGPoint(x: 0, y: accessoryHeight - (parentScrollView?.contentInset.top ?? 0))
    }
}

@objc(_TtC35ListUXPlatform_FreeTierPlaylistImpl17FTPViewController)
final class PlaylistController: UIViewController, UIScrollViewDelegate {
    @objc var headerController: NSObject?
    private var currentHeaderSnapOffset = CGPoint.zero
    private var listView: UIScrollView?
    private var headerViewController: SnapHeader?
    private var entityHeaderViewController: EntityHeader?

    @objc(attachHeader:)
    func attach(_ header: SnapHeader) {
        listView = header.parentScrollView
        headerViewController = header
        entityHeaderViewController = EntityHeader(header)
    }

    // FTP 9.2.6 and 9.2.10 compare the snap with their stored point, even while moving.
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        guard let header = headerViewController, header === entityHeaderViewController?.contentViewController,
              let list = listView else { return }
        var offset = list.contentOffset
        if currentHeaderSnapOffset != header.snapOffset {
            currentHeaderSnapOffset = header.snapOffset
            if let measured = header.finalAccessoryHeight {
                header.accessoryHeight = measured.doubleValue
                header.finalAccessoryHeight = nil
            }
            offset.y = header.snapOffset.y
        }
        list.contentOffset = offset
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint,
                                   targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
        if target.pointee.y < -506 { target.pointee.y = target.pointee.y <= -573 ? -640 : -506 }
    }
}

@objc(SPTEntityHeaderViewController)
final class EntityHeader: NSObject {
    @objc let contentViewController: SnapHeader
    init(_ header: SnapHeader) { contentViewController = header }
}
