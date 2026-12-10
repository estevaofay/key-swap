# Key Swap

A tiny macOS menu bar app that swaps the `§` key and the `` ` ``/`~` key on a MacBook's built-in ISO keyboard.

On ISO MacBooks (Dutch, British, German, and others), the key next to `1` types `§`/`±`, and `` ` ``/`~` sits on a small key next to the left Shift. If you type with a US layout, such as US International – PC, you usually want `` ` ``/`~` next to `1`. Key Swap moves it there, and moves `§`/`±` to the key next to Shift so you don't lose it.

## Why an app and not `hidutil`

The usual fix is a one-line `hidutil property --set '{"UserKeyMapping": ...}'` command. On recent macOS versions the mapping is accepted but has no effect unless the process that sets it has **Input Monitoring** permission. Key Swap sets the same `UserKeyMapping` property from inside a signed app that holds that permission. It also adds itself as a login item, so the swap comes back after every restart.

## What it does

- A keyboard icon in the menu bar, with a **Swap § and ` Keys** toggle and an **Open at Login** toggle.
- A status line that says whether the swap is on, off, or waiting for permission.
- Only the built-in keyboard is changed. External keyboards are left alone.
- The swap is re-applied after sleep and removed when you quit.

## Build and install

Requires macOS 14 or later on Apple silicon, and Xcode or the Xcode Command Line Tools.

```bash
./build.sh
open ~/Applications/"Key Swap.app"
```

When macOS asks, turn on **Key Swap** in **System Settings → Privacy & Security → Input Monitoring**.

`build.sh` signs the app with a self-signed certificate that it creates on the first run. The certificate is stored in its own keychain in `.signing/`, and your login keychain is not touched. Every rebuild uses the same certificate, so macOS keeps the Input Monitoring permission across rebuilds.

> **Keep `.signing/` private.** It holds the certificate's private key and the keychain password. Anyone with both can sign an app that macOS treats as Key Swap, which would inherit its Input Monitoring permission. The folder is in `.gitignore`. Never commit it.

## Uninstall

Choose **Quit Key Swap** from the menu, which also removes the swap. Then:

```bash
rm -rf ~/Applications/"Key Swap.app"
security delete-keychain .signing/keyswap.keychain-db
rm -rf .signing build
```

Remove Key Swap from **Input Monitoring** and **Login Items** in System Settings.

## Changing the keys

The swap is the `swapSectionAndGrave` table at the top of `Sources/main.swift`. Each entry maps one HID usage to another. Keyboard usages are `0x700000000` plus the usage ID from the USB HID Usage Tables. For example, `0x64` is the ISO `§` key and `0x35` is `` ` ``/`~`.

## License

[MIT](LICENSE)
