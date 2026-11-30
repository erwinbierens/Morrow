import Foundation
import UniformTypeIdentifiers

struct MarkdownHeading: Identifiable {
    let id: String
    let level: Int
    let title: String
}

private func replaceMatches(
    in source: String,
    pattern: String,
    transform: (NSTextCheckingResult, String) -> String?
) -> String {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
        return source
    }
    var result = source
    for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)).reversed() {
        guard let range = Range(match.range, in: source), let replacement = transform(match, source) else { continue }
        result.replaceSubrange(range, with: replacement)
    }
    return result
}

private func decodedHTMLAttribute(_ text: String) -> String {
    text.replacingOccurrences(of: "&amp;", with: "&")
        .replacingOccurrences(of: "&quot;", with: "\"")
        .replacingOccurrences(of: "&#39;", with: "'")
        .replacingOccurrences(of: "&lt;", with: "<")
        .replacingOccurrences(of: "&gt;", with: ">")
}

func preparedMarkdown(_ markdown: String, relativeTo fileURL: URL?) -> (html: String, headings: [MarkdownHeading]) {
    var html = renderMarkdown(markdown)
    var headings: [MarkdownHeading] = []
    html = replaceMatches(in: html, pattern: #"<h([1-6])>(.*?)</h\1>"#) { match, source in
        guard let levelRange = Range(match.range(at: 1), in: source),
              let bodyRange = Range(match.range(at: 2), in: source),
              let level = Int(source[levelRange]) else { return nil }
        let id = "morrow-heading-\(headings.count)"
        let body = String(source[bodyRange])
        let title = decodedHTMLAttribute(body.replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression))
        headings.append(MarkdownHeading(id: id, level: level, title: title))
        return "<h\(level) id=\"\(id)\">\(body)</h\(level)>"
    }
    headings.reverse()

    guard let directory = fileURL?.deletingLastPathComponent() else { return (html, headings) }
    html = replaceMatches(in: html, pattern: #"<img\b[^>]*\bsrc="([^"]*)"[^>]*>"#) { match, source in
        guard let full = Range(match.range, in: source),
              let srcRange = Range(match.range(at: 1), in: source) else { return nil }
        let raw = decodedHTMLAttribute(String(source[srcRange]))
        guard let url = URL(string: raw, relativeTo: directory)?.absoluteURL,
              url.isFileURL,
              let data = try? Data(contentsOf: url),
              data.count <= 20_000_000 else { return nil }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        guard mime.hasPrefix("image/") else { return nil }
        let tag = String(source[full])
        return tag.replacingOccurrences(
            of: "src=\"\(source[srcRange])\"",
            with: "src=\"data:\(mime);base64,\(data.base64EncodedString())\""
        )
    }
    return (html, headings)
}
