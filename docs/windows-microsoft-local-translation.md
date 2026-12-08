# Microsoft local translation investigation — 2026-10-05

Microsoft documents an on-device [Translator API in Edge](https://learn.microsoft.com/en-us/microsoft-edge/web-platform/translator-api). A language-pair model is downloaded initially; runtime availability must be queried for the actual source/target pair. This documentation does not establish that English–Vietnamese works in the WebView2 runtime used by a desktop application.

[Edge and WebView2 differ](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/browser-features). Microsoft lists the browser's Translate feature as disabled and not configurable in WebView2. That browser feature is not sufficient evidence about the newer JavaScript Translator API either way. Do not conflate Azure's supported-language list, Edge page translation and local Translator API availability.

## Compatibility probe

`windows/tests/EdgeTranslationProbe` is an isolated WPF test tool using the official WebView2 SDK. It is not included in the application or installer. No experimental flags, browser profile changes, cloud fallback or API keys are used. Its dedicated profile is under `%LOCALAPPDATA%\TransTools-TranslationProbe\WebView2`.

```powershell
dotnet run --project windows/tests/EdgeTranslationProbe
```

Alternatively download the `Windows-Local-Translation-Probe` CI artifact and launch `EdgeTranslationProbe.exe`. Keep the `page` folder and dependencies alongside the executable. An installed WebView2 Runtime is required.

The same page can be tested in the full Edge browser by serving its `page` directory on localhost, using a development HTTP server, and opening `http://localhost:<port>/index.html`. Do not use `file://` to draw conclusions about a secure-context API.

1. On both Windows 10 and Windows 11, record the runtime version and whether the API exists. Test the current stable runtime first.
2. Query English → Vietnamese and Vietnamese → English availability independently.
3. Click Prepare & Translate to permit initial model download. Verify both translation results for meaning with a competent speaker.
4. Disconnect the network, reload the page and translate different text in both directions. Retain screenshots, JSON evidence and the network-disconnection evidence.
5. Cancel a request and retry. Close the tool, reopen and repeat offline to establish model persistence.
6. Record download space, idle/active RAM, processing latency and the effect of switching language pairs.

The JSON report records runtime user agent, API presence, pair availability, success/error and elapsed time. It deliberately does not save input/output text. `navigator.onLine` is only a hint; the tool never automatically marks offline verification passed. Runtime success must be established separately for Edge and WebView2.

## Integration decision

Current result: runtime verification pending, because no Windows machine is available. Do not expose this as a working Windows offline translation provider yet.

If WebView2 supplies the API and both pairs pass offline tests, implement one shared translator session with bounded requests, explicit model preparation, cancellation and idle unload. If the API is missing or the required pair is unavailable, use an independently supported local translation backend. Do not silently call cloud translation under a Local label. Offline translation remains part of the Windows completion target.


## Automated availability evidence — 2026-10-12

`EdgeTranslationProbe --availability-report <path>` now opens the standard WebView2 runtime with a secure virtual host and queries `Translator.availability` for en→vi and vi→en. It writes JSON, records absent API or runtime-start errors, and exits after a 30-second timeout. It never calls create/translate, downloads models or asserts offline verification. Existing Windows validation workflow executes it in branch commit 3af6d65; run 38205115402 remains pending at this observation. The new standalone dispatch workflow cannot be dispatched until available on the repository default branch; no merge was performed.

Rechecked the official Microsoft Translator API documentation on 2026-10-12: API existence, supported pair, model preparation, cancellation and session destroy remain distinct gates. Availability evidence on a hosted runner cannot prove Windows 10/11 compatibility, real translation quality or offline behavior.


Observed report from successful run 38205115402: secure WebView2 Edge153 runtime exposes availability API, but both en→vi and vi→en return unavailable. No model download attempted; offlineVerified=false. This contradicts using that hosted runtime as the required English/Vietnamese offline backend. Other Windows runtimes still need device testing; an alternative backend is required unless stronger runtime evidence emerges.
