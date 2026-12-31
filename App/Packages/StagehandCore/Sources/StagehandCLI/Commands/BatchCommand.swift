#if os(macOS)
import ArgumentParser
import Dependencies
import Foundation
import StagehandCore

struct BatchCommand: ToolCommand {
    static let configuration = CommandConfiguration(
        commandName: "batch",
        abstract: "Make many edits as one: either all of them are saved, or none.",
        discussion: """
        Each line is a command without `stagehand` and without --project, written as in a shell or as a JSON array of arguments. Blank lines and lines starting with # are skipped. It's much faster than separate commands, and one undo step when the project is open in the app.
        
        Examples:
          stagehand batch edits.txt -p Shots.stagehand
          stagehand batch - -p Shots.stagehand
        
        edits.txt:
          slide add --title "Read the Land" --primary "Read the land"
          ["slide", "text", "1", "--secondary", "Topo maps with every trail"]
          style color accent "#FF9F40"
        """
    )
    
    @OptionGroup var output: OutputOptions
    @OptionGroup var edit: EditOptions
    
    @Argument(help: "A file of commands, or - to read standard input.")
    var file: String
    
    func execute() async throws -> CommandResult {
        @Dependency(\.fileManager) var fileManager
        
        guard ProjectSession.shared == nil else {
            throw CommandError(.usage, "A batch can't contain another.")
        }
        
        let data: Data
        
        if file == "-" {
            data = FileHandle.standardInput.readDataToEndOfFile()
        } else if let contents = try? fileManager.read(Paths.url(file)) {
            data = contents
        } else {
            throw CommandError(.notFound, "\(Paths.url(file).plainPath) couldn't be read.")
        }
        
        let commands = try Self.parse(String(decoding: data, as: UTF8.self))
        
        guard !commands.isEmpty else {
            throw CommandError(.usage, "There are no commands to run.")
        }
        
        return try await ProjectSession.edit(commands.count == 1 ? "Edit from Command Line" : "\(commands.count) Edits from Command Line", edit) { session in
            var lines: [String] = []
            var results: [JSONValue] = []
            var warnings: [String] = []
            
            for (line, command) in commands {
                do {
                    let result = try await ProjectSession.$shared.withValue(session) { try await command.execute() }
                    
                    guard result.status == .success else {
                        throw CommandError(result.status, result.text)
                    }
                    
                    lines.append(result.text)
                    results.append(["line": .int(line), "message": .string(result.text), "data": result.data])
                    warnings += result.warnings.map { "Line \(line): \($0)" }
                } catch let error as CommandError {
                    throw CommandError(error.status, "Line \(line): \(error.message)\nNothing was saved.", hint: error.hint)
                }
            }
            
            return CommandResult(lines.joined(separator: "\n"), data: ["results": .array(results)], warnings: warnings)
        }
    }
    
    // MARK: - Parsing
    
    /// Parses every line before any runs, so a typo on the last one is found first.
    static func parse(_ text: String) throws -> [(line: Int, command: any ToolCommand)] {
        var commands: [(line: Int, command: any ToolCommand)] = []
        
        for (index, line) in text.components(separatedBy: .newlines).enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else {
                continue
            }
            
            var arguments: [String]
            
            if trimmed.hasPrefix("[") {
                guard let decoded = try? JSONDecoder().decode([String].self, from: Data(trimmed.utf8)) else {
                    throw CommandError(.usage, "Line \(index + 1) isn't a JSON array of strings.")
                }
                
                arguments = decoded
            } else {
                arguments = try ShellWords.split(trimmed, line: index + 1)
            }
            
            if arguments.first == "stagehand" {
                arguments.removeFirst()
            }
            
            for option in ["--project", "-p", "--dry-run", "--library"] where arguments.contains(where: { $0 == option || $0.hasPrefix(option + "=") }) {
                throw CommandError(.usage, "Line \(index + 1): \(option) goes on `stagehand batch`, not on its lines.")
            }
            
            do {
                guard let command = try StagehandCommand.parseAsRoot(arguments) as? any ToolCommand else {
                    throw CommandError(.usage, "Line \(index + 1) isn't a complete command.")
                }
                
                commands.append((index + 1, command))
            } catch let error as CommandError {
                throw error
            } catch {
                throw CommandError(.usage, "Line \(index + 1): \(StagehandCommand.message(for: error))")
            }
        }
        
        return commands
    }
}

/// Splits a line into words the way a shell does for quotes and backslashes, with no expansion of any kind.
enum ShellWords {
    static func split(_ line: String, line number: Int = 1) throws -> [String] {
        var words: [String] = []
        var word = ""
        var isInWord = false
        var quote: Character?
        var isEscaped = false
        
        for character in line {
            if isEscaped {
                // Inside double quotes, a backslash only escapes a quote or another backslash.
                if quote == "\"" && character != "\"" && character != "\\" {
                    word.append("\\")
                }
                
                word.append(character)
                isEscaped = false
            } else if character == "\\" && quote != "'" {
                isEscaped = true
                isInWord = true
            } else if let open = quote {
                if character == open {
                    quote = nil
                } else {
                    word.append(character)
                }
            } else if character == "\"" || character == "'" {
                quote = character
                isInWord = true
            } else if character.isWhitespace {
                if isInWord {
                    words.append(word)
                    word = ""
                    isInWord = false
                }
            } else {
                word.append(character)
                isInWord = true
            }
        }
        
        guard quote == nil, !isEscaped else {
            throw CommandError(.usage, "Line \(number) has a quote that isn't closed.")
        }
        
        return isInWord ? words + [word] : words
    }
}
#endif
