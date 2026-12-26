<p align="center"><img src="site/icon.png" width="96" alt="Hunch icon"></p>
<h1 align="center">Hunch</h1>
<p align="center">AI powered pasting :)<br>Press ⌥V and the copy that belongs in the field gets pasted, not just the last thing you copied.</p>
<p align="center"><a href="https://hunch.sushant.tech/setup/"><b>Download for Mac</b></a> · <a href="https://hunch.sushant.tech">Website</a></p>

<p align="center"><img src="site/shots/pasted.png" width="330" alt="Hunch pasted an email address and shows what it chose"></p>

| Not sure? It asks | Images too (⌥⇧V) |
| :-: | :-: |
| <img src="site/shots/pick.png" width="380" alt="A short list of copies to pick from"> | <img src="site/shots/images.png" width="380" alt="A short list of copied images"> |

## Install

Download [Hunch.dmg](https://github.com/Sushants-Git/hunch/releases/latest/download/Hunch.dmg), drag Hunch into Applications, then run this once, because the app isn't signed with a paid Apple account:

    xattr -cr /Applications/Hunch.app

No Terminal? Open Hunch, then click **Open Anyway** in System Settings → Privacy & Security. Needs macOS 15 or later.

## Privacy

- Hunch looks at your screen only when you press the shortcut.
- The picture and your recent copies go straight to the model you chose (Claude Code, Codex, or your own Anthropic, OpenAI or Gemini key). There is no Hunch server.
- Copies that look like a password, key or token are never sent. See the list in Settings under **Never sent**, and add your own patterns there.

## Build

    swift test                     # tests
    ./scripts/build.sh --local     # install "Hunch Local", a separate copy for testing
    ./scripts/build.sh --dmg       # make build/Hunch.dmg
