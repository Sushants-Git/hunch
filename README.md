# Hunch

AI powered pasting :)

Press ⌥V in any text field on your Mac and Hunch pastes the copy that belongs there, not just the last thing you copied. ⌥⇧V does the same for images.

Website: https://hunch.sushant.tech

## Install

1. Download `Hunch.dmg` from the [latest release](https://github.com/Sushants-Git/hunch/releases/latest).
2. Open it and drag Hunch into Applications.
3. Open Hunch. macOS will say it can't check the app, because Hunch isn't signed with a paid Apple developer account. To let it run, do one of these once:
   - Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Hunch.
   - Or run this in Terminal: `xattr -dr com.apple.quarantine /Applications/Hunch.app`
4. Follow the setup. Hunch asks for Accessibility (to paste) and Screen Recording (to see the window you're in).

Needs macOS 15 or later. Works on Apple Silicon and Intel.

## How it works

1. You press ⌥V.
2. Hunch takes one picture of the front window and gathers your recent copies.
3. A model picks the copy that fits the field you're in.
4. Hunch pastes it. If nothing clearly fits, it shows a short list by your cursor.

It works with Claude Code or Codex if you're already signed in to them, or with your own Anthropic, OpenAI or Gemini API key.

## Privacy

- Hunch looks at your screen only when you press the shortcut.
- The picture and your recent copies go straight to the model you chose. There is no Hunch server.
- Copies that look like a password, key or token are never sent. The model is only told that something is hidden. The rules, with examples, are listed in Settings under **Never sent**, and you can add your own patterns (regular expressions) there.
- Copies from password managers are never recorded.
- API keys are stored in the macOS Keychain. Saved copies are encrypted on your Mac.

The checks live in [`Sources/HunchCore/Clip.swift`](Sources/HunchCore/Clip.swift) if you want to read them.

## Build it yourself

Needs Xcode 26 or later.

    swift test                          # logic tests
    .build/debug/Hunch --selftest       # real model, pretend Mac; touches nothing
    .build/debug/Hunch --snapshot DIR   # every screen as a PNG, light and dark
    ./scripts/build.sh --install        # build, put in /Applications, open
    ./scripts/build.sh --dmg            # build build/Hunch.dmg

`Sources/HunchCore` is the thinking (history, secrets, prompt). `Sources/Hunch` is the Mac app. `site` is the website.

The app is signed ad hoc, so macOS asks for Accessibility and Screen Recording again after each rebuild.
