// Checks a release's download the way an installed Tinktone does: with the public key in the app.
//   swift check-update.swift <download> <signature> <public key>
// The signature and the key are in base64. It needs nothing from the keychain.
import CryptoKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4, let download = FileManager.default.contents(atPath: arguments[1]),
  let signature = Data(base64Encoded: arguments[2]), let key = Data(base64Encoded: arguments[3]),
  let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key)
else {
  print("The download, its signature or the public key can't be read.")
  exit(2)
}
guard publicKey.isValidSignature(signature, for: download) else {
  print("The signature doesn't match the download and the public key.")
  exit(1)
}
print("The download's signature matches the public key in the app.")
