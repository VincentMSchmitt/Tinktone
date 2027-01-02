# Sign Tinktone for a release

How the maintainer keeps the certificate that signs Tinktone and the key that signs its updates, and
brings them to another Mac. Why there are two is in
[ADR 12](adr/0012-sign-with-a-certificate-of-our-own.md) and
[ADR 13](adr/0013-update-tinktone-with-sparkle.md). To build Tinktone for yourself, you don't
need them: see [Install](../README.md#install).

`make build` signs with the certificate named Tinktone in your login keychain. It is valid until
December 2046. Its SHA-1 fingerprint is
`64:3E:89:56:0E:60:DF:BE:DE:08:D2:6A:11:6C:1A:B8:8E:54:D4:49`; macOS recognises Tinktone by it, and
keeps the permissions only as long as it stays the same.

Each update is signed with the update key, which Sparkle's tools find in the login keychain under the
account `tinktone`. Its public half is `SUPublicEDKey` in `packaging/Info.plist`.

## Keep the backups

The certificate and its private key are in a file protected by a password, `Tinktone.p12`. Keep the
file and the password in a safe place outside this Mac, such as a password manager. Never add them to
the repository: whoever has both can sign an app that macOS takes for Tinktone.

If they are lost, make a new certificate. Everyone then has to allow Microphone and Accessibility
again after the next update.

The update key is in `Tinktone-update-key.enc`, protected by a password too. Keep it the same way. If
it is lost, installed versions can't update any more, and people have to download Tinktone again.

## Bring it to another Mac

1. Copy `Tinktone.p12` to the Mac and double-click it. Add it to the **login** keychain and type its
   password.
2. Run `make build`. macOS asks whether `codesign` may use the key: type your Mac's password and
   click **Always Allow**.
3. Check the fingerprint:

   ```sh
   security find-certificate -c Tinktone -p | openssl x509 -noout -fingerprint -sha1
   ```

4. Bring the update key too. Decrypt it, add it to the keychain with Sparkle's `generate_keys`, and
   delete the decrypted file:

   ```sh
   openssl enc -d -aes-256-cbc -pbkdf2 -iter 600000 -in Tinktone-update-key.enc -out update-key
   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account tinktone -f update-key
   rm update-key
   ```

## Make a new certificate

Only when the old one is lost or someone else may have it. In Keychain Access, choose
**Certificate Assistant → Create a Certificate…**, with the name `Tinktone`, the identity type
Self-Signed Root and the certificate type Code Signing, and override the defaults to make it valid
for 20 years. Export it as `Tinktone.p12`, and write its fingerprint on this page.
