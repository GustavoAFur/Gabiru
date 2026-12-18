import HaishinKit
import RTMPHaishinKit

enum StreamEngine {
    static let isLinked: Bool = {
        _ = RTMPConnection.self
        _ = RTMPStream.self
        return true
    }()
}
