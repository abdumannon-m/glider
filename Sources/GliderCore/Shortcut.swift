import Foundation

public enum Shortcut: Equatable {
    case launch(String)
    case website(URL)
    case files(String)
    case drive(String)
    case gmail(String)
    case calendar(String)
    case draft(String, String)
    case tab(String)
    case cell(String)
    case invalid
    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let lower = trimmed.lowercased()
        let bare = lower.trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
        let destinations = [
            "open gmail inbox":"https://mail.google.com/mail/#inbox",
            "open gmail drafts":"https://mail.google.com/mail/#drafts",
            "open gmail sent":"https://mail.google.com/mail/#sent",
            "open gmail starred":"https://mail.google.com/mail/#starred",
            "open google sheets":"https://docs.google.com/spreadsheets/",
            "open google calendar":"https://calendar.google.com/calendar/",
            "open google drive":"https://drive.google.com/drive/my-drive",
        ]
        if let literal = destinations[bare], let url = URL(string:literal) {
            self = .website(url);return
        }
        if ["next browser tab", "previous browser tab", "new browser tab"].contains(bare) {
            self = .tab(bare)
            return
        }
        for prefix in [
            "launch ", "open app ", "open website ", "search files for ", "search gmail for ",
            "draft calendar event ", "draft email to ", "go to cell ", "search drive for ", "search google drive for ",
        ] where lower.hasPrefix(prefix) {
            let arg = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            guard !arg.isEmpty, arg.count <= 280,
                !arg.unicodeScalars.contains(where: {
                    CharacterSet.controlCharacters.contains($0) || CharacterSet.illegalCharacters.contains($0)
                        || $0.properties.isBidiControl
                }), !arg.contains(where: \.isNewline)
            else {
                self = .invalid
                return
            }
            switch prefix {
            case "launch ", "open app ":
                let appName = arg.trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
                guard !appName.isEmpty, appName.count <= 70, !arg.contains("/"), !arg.contains(":"), !arg.hasPrefix(".") else {
                    self = .invalid
                    return
                }
                self = .launch(appName)
            case "open website ":
                guard !arg.contains(where: \.isWhitespace), !arg.contains("\\"),
                    let url = URL(string: arg.contains("://") ? arg : "https://" + arg),
                    url.scheme == "https", url.user == nil, url.password == nil, let host = url.host,
                    host.contains(".")
                else {
                    self = .invalid
                    return
                }
                self = .website(url)
            case "search drive for ", "search google drive for ":self = .drive(arg)
            case "search files for ": self = .files(arg)
            case "search gmail for ": self = .gmail(arg)
            case "draft calendar event ": self = .calendar(arg)
            case "draft email to ":
                guard let space = arg.firstIndex(of: " ") else {
                    self = .invalid
                    return
                }
                let email = String(arg[..<space])
                guard
                    email.range(
                        of: #"^[A-Za-z0-9._+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#, options: .regularExpression)
                        != nil
                else {
                    self = .invalid
                    return
                }
                self = .draft(email, String(arg[space...].dropFirst()))
            default:
                let cell = arg.trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
                guard cell.range(of: #"^[a-zA-Z]{1,3}[1-9][0-9]{0,6}$"#, options: .regularExpression) != nil
                else {
                    self = .invalid
                    return
                }
                self = .cell(cell.uppercased())
            }
            return
        }
        return nil
    }
    public var url: URL? {
        func encoded(_ text: String) -> String {
            text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        }
        switch self {
        case .website(let u): return u
        case .drive(let q):return URL(string:"https://drive.google.com/drive/search?q="+encoded(q))
        case .gmail(let q): return URL(string: "https://mail.google.com/mail/#search/" + encoded(q))
        case .calendar(let title):
            return URL(
                string: "https://calendar.google.com/calendar/render?action=TEMPLATE&text=" + encoded(title))
        case .draft(let address, let body): return URL(string: "mailto:" + address + "?body=" + encoded(body))
        default: return nil
        }
    }
}
