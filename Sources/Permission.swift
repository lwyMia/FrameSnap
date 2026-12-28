import Foundation
import ScreenCaptureKit

enum CapturePermission {
    static func denied(_ error: Error) -> Bool {
        var cause: NSError? = error as NSError
        for _ in 0..<5 {
            guard let e = cause else { return false }
            if e.domain == SCStreamErrorDomain && e.code == SCStreamError.Code.userDeclined.rawValue {
                return true
            }
            cause = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}
