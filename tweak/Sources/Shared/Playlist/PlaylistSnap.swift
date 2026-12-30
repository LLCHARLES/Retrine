import UIKit

extension SGStoredField {
    @MainActor @objc(playlistSnapOffsetOn:)
    static func playlistSnapOffset(on page: UIViewController) -> Int {
        // Swift leaves this ivar's Objective-C encoding empty. Require the stored
        // value itself to be a CGPoint, not an Optional or an Objective-C box.
        let name = "currentHeaderSnapOffset"
        guard let current = child(page, name), type(of: current) == CGPoint.self,
              let field = class_getInstanceVariable(type(of: page), name) else { return 0 }
        let offset = ivar_getOffset(field)
        guard offset > 0, offset + MemoryLayout<CGPoint>.size <= class_getInstanceSize(type(of: page)) else { return 0 }
        return offset
    }
}
