import Foundation
import AppKit

enum FinderError: Error {
    case noSelection
    case scriptError(String)
}

struct FinderIntegrator {
    
    static func getSelectedFilePaths() -> Result<[String], FinderError> {
        // 1. Get Selected Paths using AppleScript
        let scriptSource = """
        tell application "Finder"
            set theSelection to (selection as list)
            if theSelection is {} then
                return "NO_SELECTION"
            end if
            
            set pathList to {}
            repeat with theItem in theSelection
                try
                    set end of pathList to POSIX path of (theItem as alias)
                on error
                    -- Skip items that can't be converted to alias
                end try
            end repeat
            
            if count of pathList is 0 then
                return "NO_SELECTION"
            end if

            set AppleScript's text item delimiters to "|||"
            return pathList as string
        end tell
        """
        
        var error: NSDictionary?
        guard let script = NSAppleScript(source: scriptSource) else {
            return .failure(.scriptError("Failed to initialize AppleScript"))
        }
        
        let output = script.executeAndReturnError(&error)
        
        if let error = error {
             let errorMessage = error[NSAppleScript.errorMessage] as? String ?? "Unknown AppleScript error"
             print("AppleScript Error: \(errorMessage)")
             return .failure(.scriptError(errorMessage))
        }
        
        guard let resultString = output.stringValue else {
            print("AppleScript returned no string output")
            return .failure(.scriptError("No output from AppleScript"))
        }
        
        print("AppleScript Raw Output: \(resultString)")
        
        if resultString == "NO_SELECTION" {
            return .failure(.noSelection)
        }
        
        let paths = resultString.components(separatedBy: "|||")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            
        return .success(paths)
    }
}
