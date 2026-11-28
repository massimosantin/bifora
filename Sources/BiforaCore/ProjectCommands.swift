import Foundation

/// A command a project offers: a script of package.json, a target of a
/// Makefile, a recipe of a justfile, `swift test`, `cargo build`…
public struct ProjectCommand: Equatable, Sendable {
    /// What the menu shows: the name of the script or target.
    public let title: String
    /// The line given to the shell.
    public let command: String
    /// Where it runs: the folder of the project file.
    public let directory: URL
    /// What it does, when the file says: the body of a script, a comment.
    public let detail: String?

    public init(title: String, command: String, directory: URL, detail: String? = nil) {
        self.title = title
        self.command = command
        self.directory = directory
        self.detail = detail
    }
}

/// The commands of one project file.
public struct ProjectCommandGroup: Equatable, Sendable {
    /// The file they come from, as "package.json" or "Makefile".
    public let source: String
    /// The tool that runs them, as "pnpm" or "make".
    public let tool: String
    public let directory: URL
    public let commands: [ProjectCommand]
}

/// Finds the commands of the projects a folder belongs to.
public enum ProjectCommands {
    /// The groups of `folder` and of the folders above it, up to the top
    /// of its repository (`root`), nearest first; without a repository,
    /// those of `folder` only.
    public static func groups(for folder: URL, root: URL?) -> [ProjectCommandGroup] {
        var result: [ProjectCommandGroup] = []
        var current = folder.standardizedFileURL
        let top = root?.standardizedFileURL.path ?? current.path
        while true {
            result += groups(in: current, lockSearchTop: top)
            if current.path == top || current.path == "/" || !current.path.hasPrefix(top) { break }
            current = current.deletingLastPathComponent()
        }
        return result
    }

    /// The groups of the project files in one folder.
    public static func groups(in folder: URL, lockSearchTop: String? = nil) -> [ProjectCommandGroup] {
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        func text(_ name: String) -> String? {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)), data.count < 4 << 20 else { return nil }
            return String(decoding: data, as: UTF8.self)
        }
        func group(_ source: String, _ tool: String, _ commands: [ProjectCommand]) -> ProjectCommandGroup? {
            commands.isEmpty ? nil : ProjectCommandGroup(source: source, tool: tool, directory: folder, commands: commands)
        }
        func plain(_ title: String, _ command: String) -> ProjectCommand {
            ProjectCommand(title: title, command: command, directory: folder)
        }
        var found: [ProjectCommandGroup?] = []

        if names.contains("package.json"), let json = text("package.json") {
            let manager = packageManager(json: json, folder: folder, top: lockSearchTop ?? folder.path)
            found.append(group("package.json", manager, orderedObject("scripts", in: json).map { name, body in
                ProjectCommand(title: name, command: manager + " run " + ShellQuote.quote(name), directory: folder, detail: body)
            }))
        }
        for name in ["deno.json", "deno.jsonc"] where names.contains(name) {
            guard let json = text(name) else { continue }
            found.append(group(name, "deno", orderedObject("tasks", in: json).map { task, body in
                ProjectCommand(title: task, command: "deno task " + ShellQuote.quote(task), directory: folder, detail: body)
            }))
        }
        if let name = ["GNUmakefile", "makefile", "Makefile"].first(where: names.contains), let makefile = text(name) {
            found.append(group(name, "make", makeTargets(makefile).map { target, comment in
                ProjectCommand(title: target, command: "make " + ShellQuote.quote(target), directory: folder, detail: comment)
            }))
        }
        if let name = ["justfile", "Justfile", ".justfile"].first(where: names.contains), let justfile = text(name) {
            found.append(group(name, "just", justRecipes(justfile).map { recipe, comment in
                ProjectCommand(title: recipe, command: "just " + ShellQuote.quote(recipe), directory: folder, detail: comment)
            }))
        }
        if names.contains("Package.swift") {
            var commands = [plain("build", "swift build"), plain("test", "swift test"), plain("build (release)", "swift build -c release")]
            let executables = swiftExecutables(text("Package.swift") ?? "")
            if executables.count == 1 {
                commands.append(plain("run", "swift run"))
            } else {
                commands += executables.map { plain("run " + $0, "swift run " + ShellQuote.quote($0)) }
            }
            found.append(group("Package.swift", "swift", commands))
        }
        if names.contains("Cargo.toml") {
            found.append(group("Cargo.toml", "cargo", [
                plain("build", "cargo build"), plain("check", "cargo check"), plain("test", "cargo test"), plain("run", "cargo run"),
            ]))
        }
        if names.contains("go.mod") {
            var commands = [plain("build", "go build ./..."), plain("test", "go test ./..."), plain("vet", "go vet ./...")]
            if names.contains("main.go") { commands.append(plain("run", "go run .")) }
            found.append(group("go.mod", "go", commands))
        }
        let dotnetProjects = names.filter { ["csproj", "fsproj", "vbproj"].contains(($0 as NSString).pathExtension.lowercased()) }.sorted()
        let solutions = names.filter { ["sln", "slnx"].contains(($0 as NSString).pathExtension.lowercased()) }.sorted()
        if let source = dotnetProjects.first ?? solutions.first {
            var commands = [plain("build", "dotnet build"), plain("test", "dotnet test")]
            if !dotnetProjects.isEmpty { commands.append(plain("run", "dotnet run")) }
            // With more than one, dotnet needs to be told which.
            if dotnetProjects.count + solutions.count > 1 {
                commands = (solutions + dotnetProjects).flatMap { file in
                    [plain("build " + file, "dotnet build " + ShellQuote.quote(file)), plain("test " + file, "dotnet test " + ShellQuote.quote(file))]
                } + dotnetProjects.map { plain("run " + $0, "dotnet run --project " + ShellQuote.quote($0)) }
            }
            found.append(group(source, "dotnet", commands))
        }
        return found.compactMap { $0 }
    }

    // MARK: - package.json

    /// npm, pnpm, yarn or bun: as `packageManager` says, else by the lock
    /// file here or in a folder above, up to `top`.
    static func packageManager(json: String, folder: URL, top: String) -> String {
        if let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
           let declared = (object["packageManager"] as? String)?.split(separator: "@").first.map(String.init),
           ["npm", "pnpm", "yarn", "bun"].contains(declared) {
            return declared
        }
        var current = folder.standardizedFileURL
        while true {
            let names = Set((try? FileManager.default.contentsOfDirectory(atPath: current.path)) ?? [])
            if names.contains("pnpm-lock.yaml") { return "pnpm" }
            if names.contains("yarn.lock") { return "yarn" }
            if names.contains("bun.lockb") || names.contains("bun.lock") { return "bun" }
            if names.contains("package-lock.json") { return "npm" }
            if current.path == top || current.path == "/" || !current.path.hasPrefix(top) { return "npm" }
            current = current.deletingLastPathComponent()
        }
    }

    /// The string members of the object `key` at the top of a JSON text,
    /// in the order they are written (which JSONSerialization loses).
    static func orderedObject(_ key: String, in json: String) -> [(String, String)] {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let members = object[key] as? [String: Any] else { return [] }
        // The keys at the second level, in order, inside the member `key`.
        var order: [String] = []
        var depth = 0
        var inside = false
        var expectKey = false
        var index = json.startIndex
        var lastString: String?
        func readString() -> String {
            var value = ""
            index = json.index(after: index)
            while index < json.endIndex, json[index] != "\"" {
                if json[index] == "\\" {
                    index = json.index(after: index)
                    guard index < json.endIndex else { break }
                }
                value.append(json[index])
                index = json.index(after: index)
            }
            return value
        }
        while index < json.endIndex {
            let character = json[index]
            switch character {
            case "\"":
                let value = readString()
                lastString = value
                if inside, depth == 2, expectKey { order.append(value) }
                expectKey = false
            case ":":
                if depth == 1, lastString == key { inside = true }
                lastString = nil
            case "{", "[":
                depth += 1
                if depth == 2, inside { expectKey = true }
            case "}", "]":
                if depth == 2, inside { inside = false }
                depth -= 1
            case ",":
                if inside, depth == 2 { expectKey = true }
                if depth == 1 { inside = false }
            default:
                break
            }
            index = json.index(after: index)
        }
        let known = order.filter { members[$0] is String }
        let rest = members.keys.filter { !known.contains($0) && members[$0] is String }.sorted()
        return (known + rest).map { ($0, members[$0] as! String) }
    }

    // MARK: - Makefile and justfile

    /// The targets a Makefile names, in order, with the `## comment` on
    /// their line when there is one; special targets, patterns and
    /// variables left out.
    static func makeTargets(_ text: String) -> [(String, String?)] {
        let rule = try! NSRegularExpression(pattern: #"^([A-Za-z0-9_][A-Za-z0-9_./+-]*(?:[ \t]+[A-Za-z0-9_][A-Za-z0-9_./+-]*)*)[ \t]*::?(?![=:])(.*)$"#)
        var seen = Set<String>()
        var result: [(String, String?)] = []
        for line in text.components(separatedBy: .newlines) {
            guard let first = line.first, first != "\t", first != " ", first != "#" else { continue }
            let range = NSRange(line.startIndex..., in: line)
            guard let match = rule.firstMatch(in: line, range: range),
                  let namesRange = Range(match.range(at: 1), in: line), let restRange = Range(match.range(at: 2), in: line) else { continue }
            let rest = String(line[restRange])
            // `name: VAR = value` is a variable for a target, not a rule.
            if rest.contains("=") && !rest.contains("##") { continue }
            let comment = rest.range(of: "##").map { rest[$0.upperBound...].trimmingCharacters(in: .whitespaces) }
            for name in line[namesRange].split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            where !name.hasPrefix(".") && seen.insert(name).inserted {
                result.append((name, comment?.isEmpty == false ? comment : nil))
            }
        }
        return result
    }

    /// The recipes of a justfile that can run without arguments, with the
    /// comment written above them; private ones (`_name`, `[private]`) left out.
    static func justRecipes(_ text: String) -> [(String, String?)] {
        let recipe = try! NSRegularExpression(pattern: #"^@?([A-Za-z][A-Za-z0-9_-]*)((?:[ \t]+[^:]*)?)[ \t]*:(?!=)"#)
        let keywords: Set<String> = ["set", "alias", "export", "import", "mod"]
        var result: [(String, String?)] = []
        var comment: String?
        var isPrivate = false
        for line in text.components(separatedBy: .newlines) {
            if line.hasPrefix("#") {
                comment = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
                continue
            }
            if line.hasPrefix("[") {
                if line.contains("private") { isPrivate = true }
                continue
            }
            defer {
                if !(line.first?.isWhitespace ?? true) {
                    comment = nil
                    isPrivate = false
                }
            }
            guard let first = line.first, !first.isWhitespace else { continue }
            let range = NSRange(line.startIndex..., in: line)
            guard let match = recipe.firstMatch(in: line, range: range),
                  let nameRange = Range(match.range(at: 1), in: line), let parametersRange = Range(match.range(at: 2), in: line) else { continue }
            let name = String(line[nameRange])
            if keywords.contains(name) || isPrivate { continue }
            // Every parameter needs a default, or the recipe asks for arguments.
            let parameters = line[parametersRange].split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parameters.contains(where: { !$0.contains("=") && !$0.hasPrefix("*") }) { continue }
            result.append((name, comment?.isEmpty == false ? comment : nil))
        }
        return result
    }

    // MARK: - Package.swift

    /// The executables a Package.swift declares, by name.
    static func swiftExecutables(_ text: String) -> [String] {
        let pattern = try! NSRegularExpression(pattern: #"\.(?:executableTarget|executable)\s*\(\s*name:\s*"([^"]+)""#)
        var seen = Set<String>()
        return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }.filter { seen.insert($0).inserted }
    }
}
