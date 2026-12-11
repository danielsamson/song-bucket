// Release signing. The private key stays on your Mac, outside the repository.
//   swift sign.swift keygen <keyfile>          creates a key and prints the public half
//   swift sign.swift sign <keyfile> <file>     writes <file>.sig
//   swift sign.swift public <keyfile>          prints the public half
import CryptoKit
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
func load(_ path: String) throws -> Curve25519.Signing.PrivateKey {
    let text = try String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    return try Curve25519.Signing.PrivateKey(rawRepresentation: Data(base64Encoded: text) ?? Data())
}

switch args.first {
case "keygen" where args.count == 2:
    let path = args[1]
    guard !FileManager.default.fileExists(atPath: path) else { fatalError("\(path) already exists; not overwriting it") }
    let key = Curve25519.Signing.PrivateKey()
    try FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(),
                                            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard FileManager.default.createFile(atPath: path, contents: Data(key.rawRepresentation.base64EncodedString().utf8),
                                         attributes: [.posixPermissions: 0o600]) else { fatalError("couldn't write the key") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "public" where args.count == 2:
    print(try load(args[1]).publicKey.rawRepresentation.base64EncodedString())
case "sign" where args.count == 3:
    let signature = try load(args[1]).signature(for: Data(contentsOf: URL(fileURLWithPath: args[2])))
    try Data(signature.base64EncodedString().utf8).write(to: URL(fileURLWithPath: args[2] + ".sig"))
default:
    FileHandle.standardError.write(Data("usage: keygen <key> | public <key> | sign <key> <file>\n".utf8))
    exit(2)
}
