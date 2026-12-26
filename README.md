<p align="center"><img src="site/icon.png" width="96" alt="Hunch icon"></p>
<h1 align="center">Hunch</h1>
<p align="center">AI powered pasting :)<br>Press ⌥V and the copy that belongs in the field gets pasted, not just the last thing you copied.</p>
<p align="center"><a href="https://hunch.sushant.tech/setup/"><b>Download for Mac</b></a> · <a href="https://hunch.sushant.tech">Website</a></p>

<p align="center"><img src="site/shots/pasted.png" width="330" alt="Hunch pasted an email address and shows what it chose"></p>

| Not sure? It asks | Images too (⌥⇧V) |
| :-: | :-: |
| <img src="site/shots/pick.png" width="380" alt="A short list of copies to pick from"> | <img src="site/shots/images.png" width="380" alt="A short list of copied images"> |

## Install

Download [Hunch.dmg](https://github.com/Sushants-Git/hunch/releases/latest/download/Hunch.dmg), open it, drag Hunch into Applications and eject the Hunch disk. The app isn't signed with a paid Apple account, so macOS blocks it the first time. You only do this once:

1. Open Hunch. macOS says it was not opened. Click **Done**, not Move to Trash.
2. Open **System Settings**, pick **Privacy & Security** in the sidebar and scroll a long way down to **Security**.
3. Click **Open Anyway** beside "Hunch was blocked", then **Open Anyway** again in the box that appears.
4. Confirm with Touch ID or your password. Hunch opens.

Rather use Terminal? Run this before you open the disk image and macOS won't block Hunch at all:

    xattr -c ~/Downloads/Hunch.dmg

Then follow Hunch's own setup. It asks for two permissions, Accessibility and Screen Recording. Click **Grant** beside each.

- **Accessibility.** On macOS 27.3 this opens a page titled "System & App Protection Override", and Hunch is not in the list. Click **+**, pick Hunch, click **OK** beside each of the five warnings, then **Allow System & App Protection Override**, and confirm with Touch ID. Allow it for all apps, not chosen ones. On older macOS, switch Hunch on in the list.
- **Screen Recording.** Switch Hunch on in the list that opens.

Needs macOS 15 or later.

### If something gets in the way

- **macOS offers "Move to Trash".** That is the highlighted button on both warnings. Click **Done** on the first and **Open Anyway** on the second.
- **Hunch isn't in the permission list.** Click **+** under the list and pick Hunch from Applications.
- **Open Anyway isn't there.** It only shows up after you've clicked **Done** on the first warning. Open Hunch again, click Done, then look.
- **System Settings opens on Software Update.** It does that when an update is waiting. Pick **Privacy & Security** in the sidebar.
- **There are several Hunch disks in Finder's sidebar.** They're left over from earlier installs. Eject them all.
- **`xattr -cr /Applications/Hunch.app` says "Operation not permitted".** macOS stops a terminal from changing apps in Applications, with or without `sudo`. Use the steps above, or clear the flag on the disk image before you open it, as shown.
- **The download is named `Hunch (1).dmg`.** You had an older copy in Downloads. Open the newest one; for the Terminal command, put its name in quotes: `xattr -c ~/Downloads/"Hunch (1).dmg"`.

## Privacy

- Hunch looks at your screen only when you press the shortcut.
- The picture and your recent copies go straight to the model you chose (Claude Code, Codex, or your own Anthropic, OpenAI or Gemini key). There is no Hunch server.
- Copies that look like a password, key or token are never sent. See the list in Settings under **Never sent**, and add your own patterns there.

## Build

    swift test                     # tests
    ./scripts/build.sh --local     # install "Hunch Local", a separate copy for testing
    ./scripts/build.sh --dmg       # make build/Hunch.dmg
