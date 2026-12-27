internal import Foundation

/// The command line tool: opens files in the app, and does the everyday jobs right in the terminal.
///
/// docs/decisions/0010-command-line-tool.md says why there is one tool for both. `Commands` holds the jobs and `AppLink` the
/// way to the app.
@main
struct Hexf {
    static func main() async {
        do throws(Failure) {
            var arguments = Arguments(Array(CommandLine.arguments.dropFirst()))
            if arguments.takeFlag("--help", "-h") { return print(help) }
            if arguments.takeFlag("--version") { return print("hexf \(version)") }
            let name = arguments.peek ?? ""
            guard let command = commands[name] else { return try AppLink.open(&arguments) }
            _ = arguments.takeValue()
            let status = try await command(&arguments)
            // `print` does not report that the disk is full; writing out what it still holds does.
            guard fflush(nil) == 0 else { throw Failure("the output could not be written") }
            exit(status)
        } catch {
            FileHandle.standardError.write(Data("hexf: \(error.message)\n".utf8))
            exit(2)
        }
    }

    /// The same as `MARKETING_VERSION` of the app, which a test compares it with.
    static let version = "3.0"

    /// A command gets the arguments after its name and returns the exit status.
    typealias Command = @Sendable (inout Arguments) async throws(Failure) -> Int32

    /// Anything that is not one of these names is a file to open.
    static let commands: [String: Command] = [
        "dump": Commands.dump, "find": Commands.find, "diff": Commands.diff, "inspect": Commands.inspect,
        "template": Commands.template, "compare": AppLink.compare,
        // What this was called for years.
        "-d": AppLink.compare, "--diff": AppLink.compare,
    ]

    static let help = """
        Usage: hexf [--offset <offset>] [<file> ...]
               hexf <command> [<option> ...] <argument> ...

        Without a command, opens files in Hex Fiend. With no files either, opens what comes in through a pipe.

        In the app
          compare <left> <right>      Compare two files side by side

        In the terminal
          dump <file>                 Print bytes in hexadecimal and as text
            -r, --range <a:b>           Only from offset a up to b; both may be left out
            -c, --columns <count>       Bytes per line (16)
            -e, --encoding <name>       How to read the text (ascii)
          find <pattern> <file> ...   Print the offsets of all matches, like grep: exits with 1 if there are none
            -x, --hex                   The pattern is hexadecimal, with ? for any digit: "DE AD ?? EF"
            -E, --regex                 The pattern is a regular expression over bytes
            -i, --ignore-case           Ignore the difference between a and A
            -e, --encoding <name>       How the text is stored in the file (utf-8)
            -m, --max <count>           Stop after this many matches
            -n, --count                 Print only how many there are
          diff <left> <right>         Print where two files differ; exits with 1 if they do
            --fixed                     Compare byte by byte, without looking for insertions
          inspect <file> [<offset>]   Print what the bytes at an offset mean as numbers, dates and more
            -b, --big-endian            The most significant byte comes first
          template <template> <file>  Apply a template and print what it finds
            --templates <folder>        Also look for templates here
          template auto <file>        The same with the template that suits the file best
          template list               Print the names of all templates

        Offsets may be decimal, hexadecimal like 0x1F, or relative to the end like end-512.
        """
}

/// A failure to print and exit with.
struct Failure: Error {
    let message: String

    init(_ message: String) { self.message = message }
    init(_ error: any Error) { self.message = "\(error)" }
}
