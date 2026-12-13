# Installing StreamWelder Native Messaging

Native Messaging connects the browser extension to the Windows desktop application. Tampermonkey is not required.

## Development installation

1. Install and launch the StreamWelder Windows application at least once.
2. Open `chrome://extensions` in Chrome.
3. Enable Developer mode and load the `browser-extension` folder unpacked.
4. Copy the extension ID shown on the extension card.
5. Open PowerShell in the StreamWelder installation folder and run:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-native-host.ps1 -ChromeExtensionId "YOUR_32_CHARACTER_EXTENSION_ID"
```

6. Restart the browser.

## How it works

When the extension sends a link, the browser starts the Native Messaging host. If StreamWelder is not running, the host launches it. The two processes communicate through a named pipe restricted to the current Windows user.

## Store release

Use the final extension ID assigned by the Chrome Web Store. Separate IDs for Edge and Opera can be passed as optional parameters:

```powershell
.\install-native-host.ps1 -ChromeExtensionId "CHROME_ID" -EdgeExtensionId "EDGE_ID" -OperaExtensionId "OPERA_ID"
```

The installer creates the Native Messaging host manifest in the application folder and registers it under the current user's registry keys for the supported browsers.
