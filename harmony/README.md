# URLCheck for HarmonyOS (unofficial)

Native ArkTS/ArkUI companion to [URLCheck](https://github.com/TrianguloY/URLCheck), originally created by [TrianguloY](https://github.com/TrianguloY/) and the [URLCheck contributors](https://github.com/TrianguloY/URLCheck/graphs/contributors). The independent HarmonyOS implementation is licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), like the parent project (see [LICENSE](../LICENSE)). It adds an ArkUI editor, standalone URL inspection/cleanup logic and original port artwork; it does not reuse the Android package, signing identity, icon, or tracker database. Neither the port nor `org.communityports.urlcheck` is an official URLCheck release.

## What works

- Type or paste a URL. The editor displays its scheme, hostname, port, path, query and fragment. Copy returns the current editor text to the local-device clipboard. Clipboard reads use the system Paste button’s gesture, not a persistent permission.
- In other apps, share one HTTP(S) hyperlink or a plain-text record containing only that link. URLCheck screens for its supported link format. If it passes, choose **Import shared link** to load the text for editing, not to open it. Share Kit must be supported by the source app and system. Incomplete links, files, prose, and batches of URLs are not imported.
- Review a cleanup preview, then choose **Apply cleanup**. The fixed list covers common UTM fields and click IDs. Kept query fields retain their raw spelling, escaping, ordering, duplicates and empty fields. The path and fragment stay unchanged. **Undo cleanup** restores the pre-cleanup URL until the next edit.
- Opening is separate from importing. Before showing a confirmation and again after the user confirms, URLCheck applies the format check and compares the inspected origin with the system URL parser. The dialog shows the destination origin and explains that the entire URL will be sent to the default browser. If the checks pass, URLCheck sends the original snapshot to the HarmonyOS [default browser](https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-ability-58) via an implicit browsable `startAbility` request. HarmonyOS resolves the receiving browser; URLCheck does not pin a package or fall back to app linking. There is no web view, automatic launch, internet permission, network lookup, or history storage.

## Limits

- This port does not implement the Android default link intercept, Android modules, ClearURLs catalogs, remote redirection expansion, URL reputation, VirusTotal, domain blocklists, settings, backups or upstream translations. It is not a URL reputation checker. A URL can pass these format checks and still be unsafe.
- Warnings explain plain HTTP, IP/local hosts, Punycode and unusual hostname conventions. User information, ambiguous numeric hosts, malformed escapes and whitespace are blocked. Use an ASCII Punycode hostname for an internationalized domain and percent-encoding for non-ASCII paths or other components. The format check does not verify IDNA rules, DNS, or site reachability. It can accept an invalid `xn--` label for editing that a URL parser later rejects.
- Possible signed URLs are skipped when recognized through common signature/access-token query fields or path markers. Semicolon-delimited queries and undecodable query names are also skipped. No offline list can identify every site-specific signature scheme; retain the original if unsure. Cleanup is never automatic.

## Build and test

Use the HarmonyOS command-line tools or DevEco Studio with HarmonyOS 6.1.1 (API 24) SDK and JDK 17. From `harmony/`, with `DEVECO_SDK_HOME` and `JAVA_HOME` configured, run on Windows:

```powershell
& "$env:DEVECO_SDK_HOME\bin\hvigorw.bat" assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
node --test tests/url-inspector.test.mjs
```

The output is `entry/build/default/outputs/default/entry-default-unsigned.hap`. The host tests require Node.js 24+ and import the same `.ets` model compiled into the HAP. They do not exercise system services. The ArkTS checker can warn about `READ_PASTEBOARD`; this port intentionally omits that permission and reads the clipboard only via [temporary PasteButton authorization](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/pastebutton). To install the debug HAP on a real device or emulator, set up a signing configuration locally without committing signing data.

Device smoke checks once signed: launch from home; type or paste and copy `https://example.org/?utm_source=demo&x=a%2bb#stay`; preview, apply, and undo cleanup. While cold and already open, share that link and verify that import requires a tap; share `https://` as text and verify there is no import button. Share `https://xn--a.example/` and verify the format check allows editing with the Punycode warning and does not launch anything. Cancel an open confirmation and check that nothing launches, then confirm and verify the configured browser receives the untouched URL. Repeat with a URL associated with another installed app, and after changing the device’s default browser if supported. If no browser can resolve the request, verify that URLCheck remains open with a copyable link. Check text scaling, focus and screen-reader labels.
