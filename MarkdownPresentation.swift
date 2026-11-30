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
    replaceMatches(in: text, pattern: #"&(?:amp|quot|apos|lt|gt|#[0-9]+|#[xX][0-9a-fA-F]+);"#) { match, source in
        guard let range = Range(match.range, in: source) else { return nil }
        let entity = String(source[range])
        switch entity {
        case "&amp;": return "&"
        case "&quot;": return "\""
        case "&apos;": return "'"
        case "&lt;": return "<"
        case "&gt;": return ">"
        default: break
        }
        let number = String(entity.dropFirst(2).dropLast())
        let isHex = number.hasPrefix("x") || number.hasPrefix("X")
        guard let value = UInt32(isHex ? String(number.dropFirst()) : number, radix: isHex ? 16 : 10),
              let scalar = UnicodeScalar(value) else { return nil }
        return String(scalar)
    }
}

private func escapedHTML(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

private let codeKeywords: Set<String> = [
    "async", "await", "break", "case", "catch", "class", "const", "continue", "def", "do",
    "else", "enum", "except", "export", "false", "fn", "for", "from", "func", "function",
    "guard", "if", "impl", "import", "in", "interface", "let", "match", "mut", "nil",
    "null", "private", "public", "return", "self", "static", "struct", "super", "switch",
    "throw", "throws", "true", "try", "type", "var", "while"
]

private func highlightedCode(_ code: String, language: String) -> String {
    let hashComments = ["python", "py", "bash", "sh", "shell", "ruby", "yaml", "yml"].contains(language)
    let commentPattern = hashComments ? #"|#[^\n]*"# : ""
    let pattern = #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|/\*[\s\S]*?\*/|//[^\n]*"#
        + commentPattern
        + #"|\b[A-Za-z_][A-Za-z_0-9]*\b|\b\d+(?:\.\d+)?\b"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else { return escapedHTML(code) }
    var result = ""
    var cursor = code.startIndex
    for match in regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
        guard let range = Range(match.range, in: code) else { continue }
        result += escapedHTML(String(code[cursor..<range.lowerBound]))
        let token = String(code[range])
        let style: String?
        if token.hasPrefix("\"") || token.hasPrefix("'") {
            style = "syntax-string"
        } else if token.hasPrefix("//") || token.hasPrefix("/*") || (hashComments && token.hasPrefix("#")) {
            style = "syntax-comment"
        } else if codeKeywords.contains(token) {
            style = "syntax-keyword"
        } else if token.first?.isNumber == true {
            style = "syntax-number"
        } else {
            style = nil
        }
        let escaped = escapedHTML(token)
        result += style.map { "<span class=\"\($0)\">\(escaped)</span>" } ?? escaped
        cursor = range.upperBound
    }
    result += escapedHTML(String(code[cursor...]))
    return result
}

func preparedMarkdown(_ markdown: String, relativeTo fileURL: URL?) -> (html: String, headings: [MarkdownHeading], codeBlocks: [String]) {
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

    var codeBlocks: [String] = []
    html = replaceMatches(in: html, pattern: #"<pre><code(?: class="language-([^"]*)")?>(.*?)</code></pre>"#) { match, source in
        guard let bodyRange = Range(match.range(at: 2), in: source) else { return nil }
        let language = Range(match.range(at: 1), in: source).map { decodedHTMLAttribute(String(source[$0])) } ?? ""
        let code = decodedHTMLAttribute(String(source[bodyRange]))
        let index = codeBlocks.count
        codeBlocks.append(code)
        let label = language.isEmpty ? "Code" : language.uppercased()
        return """
        <div class="code-block"><div class="code-header"><span>\(escapedHTML(label))</span><a href="morrow-code://copy/\(index)">Copy code</a></div><pre><code>\(highlightedCode(code, language: language.lowercased()))</code></pre></div>
        """
    }

    guard let directory = fileURL?.deletingLastPathComponent() else { return (html, headings, codeBlocks) }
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
    return (html, headings, codeBlocks)
}
