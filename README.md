<p align="center"><img src="site/icon.png" width="96" alt="Hunch icon"></p>
<h1 align="center">Hunch</h1>
<p align="center">AI powered pasting :)<br>Press ⌥V and the copy that belongs in the field gets pasted, not just the last thing you copied.</p>
<p align="center"><a href="https://hunch.sushant.tech/setup/"><b>Download for Mac</b></a> · <a href="https://hunch.sushant.tech">Website</a></p>

<p align="center"><img src="site/shots/demo.gif" width="720" alt="You copy an address, then a promo code. Normal paste puts the code in the address field. Hunch puts the address there, then the code in the promo field."></p>

| Not sure? It asks | Images too (⌥⇧V) |
| :-: | :-: |
| <img src="site/shots/pick.png" width="380" alt="A short list of copies to pick from"> | <img src="site/shots/images.png" width="380" alt="A short list of copied images"> |

## Install

1. Download [Hunch.dmg](https://github.com/Sushants-Git/hunch/releases/latest/download/Hunch.dmg) and drag Hunch into Applications.
2. Open it. macOS blocks it the first time, because the app isn't signed with a paid Apple account. The [setup page](https://hunch.sushant.tech/setup/) shows how to get past that, with pictures.
3. Grant the two permissions Hunch asks for, then connect a model.

Needs macOS 15 or later.

## Privacy

- Hunch looks at your screen only when you press the shortcut.
- What it sees goes straight to the model you chose: Claude Code, Codex, or your own Anthropic, OpenAI or Gemini key. There is no Hunch server.
- Passwords, keys and tokens are never sent.
- Hunch is provided as is, with no warranty. See the [licence](LICENSE).

## Build

    swift test                     # tests
    ./scripts/build.sh --local     # install "Hunch Local", a separate copy for testing
    ./scripts/build.sh --dmg       # make build/Hunch.dmg

## Licence

[MIT](LICENSE). Free to use, change and share. Provided as is, with no warranty.
