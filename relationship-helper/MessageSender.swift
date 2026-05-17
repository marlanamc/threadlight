import Foundation
import AppKit

struct MessageSender {
    static func send(to recipient: String, message: String) -> String? {
        let escaped = message
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")

        let script = """
        tell application "Messages"
            activate
            set targetBuddy to "\(recipient)"
            set targetService to 1st service whose service type = iMessage
            set theBuddy to buddy targetBuddy of targetService
            send "\(escaped)" to theBuddy
        end tell
        """

        var error: NSDictionary?
        let appleScript = NSAppleScript(source: script)
        appleScript?.executeAndReturnError(&error)
        if let error {
            return error[NSAppleScript.errorMessage] as? String ?? "Messages could not send this message."
        }
        return nil
    }

    static func openConversation(with recipient: String) {
        let cleaned = recipient.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "")
        if let url = URL(string: "imessage://\(cleaned)") {
            NSWorkspace.shared.open(url)
        }
    }
}
