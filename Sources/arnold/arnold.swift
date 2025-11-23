import ArgumentParser

@main
struct arnold: ParsableCommand {
    mutating func run() throws {
        print("Hello, world!")
    }
}
