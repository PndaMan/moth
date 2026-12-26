# MothKit

Gives [Moth](../../README.md) an app's logs, network calls, screens and taps while the screen is recorded.

1. Add `https://github.com/PndaMan/moth` as a package and take `MothKit`.
2. Give the app the shared Keychain group in its entitlements:
   ```xml
   <key>keychain-access-groups</key>
   <array>
     <string>$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)</string>
     <string>$(AppIdentifierPrefix)com.pndaman.moth.shared</string>
   </array>
   ```
   Keep the app's own group first: that's where its Keychain items go by default.
3. Call `MothKit.start()` when the app launches.

If the app already logs its own calls, leave that category out with `MothKit.start(skipping: ["network"])`.

`Logger` lines, `URLSession` calls and screens with a navigation title come by themselves. Add `.mothScreen("Player")` to a
screen without a title, and `MothKit.contents(data, of: response)` for calls made with a session delegate.

**What leaves the app:** nothing, unless Moth is on the phone, signed by the same team, and recording. Moth proves that
with a key only those apps can read, before the app says a word, and the line between them is encrypted. Secrets are taken
out inside the app: headers go by a short allowlist, tokens, passwords, cookies, addresses and long random strings become
`hidden`, and contents are kept only for a failed call, at most 16 KB.
