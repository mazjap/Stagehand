#if os(macOS)
import StagehandCLI

CommandLineTool.runAndExit(Array(CommandLine.arguments.dropFirst()))
#endif
