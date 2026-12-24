import Foundation
import AppKit

enum FinderError: Error {
    case noSelection
    case notPermitted
    case scriptError(String)
}

struct FinderIntegrator {
    
    static func getSelectedFilePaths() -> Result<[String], FinderError> {
        // Ask for URLs rather than aliases: coercing to an alias follows symlinks, which would
        // move the folder that a link points to instead of the link.
        let scriptSource = """
        tell application "Finder"
            set urlList to {}
            repeat with theItem in (selection as list)
                set end of urlList to URL of theItem
            end repeat
            return urlList
        end tell
        """
        
        var error: NSDictionary?
        guard let script = NSAppleScript(source: scriptSource) else {
            return .failure(.scriptError("Failed to initialize AppleScript"))
        }
        
        let output = script.executeAndReturnError(&error)
        
        if let error {
            // errAEEventNotPermitted
            if error[NSAppleScript.errorNumber] as? Int == -1743 {
                return .failure(.notPermitted)
            }
            return .failure(.scriptError(error[NSAppleScript.errorMessage] as? String ?? "Unknown AppleScript error"))
        }

        guard output.numberOfItems > 0 else { return .failure(.noSelection) }
        let paths = (1...output.numberOfItems).compactMap { path(fromFinderURL: output.atIndex($0)?.stringValue) }
        guard !paths.isEmpty else { return .failure(.noSelection) }

        return .success(paths)
    }

    /// Items without a file, such as "Computer", have no usable URL.
    static func path(fromFinderURL string: String?) -> String? {
        guard let string, let url = URL(string: string), url.isFileURL, !url.path.isEmpty else { return nil }
        return url.path
    }
}
