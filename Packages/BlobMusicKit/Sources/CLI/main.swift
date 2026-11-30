import Foundation
import Core
import Providers

let args = CommandLine.arguments.dropFirst()
guard let raw = args.first else {
  print("uso: blobmusic-cli <carpeta>")
  exit(64)
}

let root = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
let scanned = try LocalScanner(reader: AVFileTagReader()).scan([root])
let tracks = LibraryAssembler.assemble(scanned)
print(Report.render(tracks, fileCount: scanned.count))
