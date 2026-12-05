//
//  ComponentsCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// `woodcase components <file>`: a read verb listing the document's components, each
/// variants set with its axes and variants.
struct ComponentsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "components",
        abstract: "Read: the components of a .pen file, with each variants set's axes and variants.",
        discussion: """
        A read verb: it takes a shared lock and writes nothing. Each row is a component's \
        path, id, kind and instance count. A variants set lists its axes, the first value \
        of each the default, and its variants indented under it with the values that \
        select them ("any" matches every choice).

          woodcase components design.pen
          Button  btn  variants  size=small|large tone=red|blue  1 instance
            Button/SmallRed  sr  variant  size=small tone=red  0 instances

        Switch an instance with `woodcase set design.pen <instance> \\
        'kind.variant={"size":"large"}'`; `woodcase schema variants` shows how a set is written.
        """
    )

    @Argument(help: "The .pen file to read.")
    var file: PenFilePath

    @OptionGroup var output: OutputOptions

    func run() async throws {
        let url = try file.existingFile()
        try await runReportingFailures(editing: url) {
            let catalog = try await CommandTransaction.read(at: url, fonts: .shared) { document in
                ComponentCatalog(of: document)
            }.value
            try print(output.json ? CanonicalJSON.text(catalog) : "docrev \(catalog.documentRevision)\n\(catalog.text)")
        }
    }
}
