# MuseGlimmer-Runner

One PowerShell script that runs **Muse Glimmer 1.5 30B Uncensored** locally with
[Strata](https://github.com/Niko1221/Strata) on Windows. You can use it in
[Claude Code](https://claude.com/claude-code), [Hermes Agent](https://github.com/NousResearch/hermes-agent),
[OpenCode](https://github.com/anomalyco/opencode) or Strata's own web chat. An 8 GB card is enough.

There are two versions of the script. They have the same menu, settings and web page, and you can have both installed:

| | `muse-glimmer-run.ps1` | `muse-glimmer-basalt-run.ps1` |
|---|---|---|
| Engine | [Strata](https://github.com/Niko1221/Strata) | [Basalt](https://github.com/jesdga95/basalt), changed to fit 8 GB cards |
| GPU | RTX 20 series or newer, 8 GB | RTX 50 series only, 8 GB |
| Model file | 7.46 GB | 11.74 GB (less compressed) |
| Speed at 64K, text / HTML | **41.6 / 41.6** tokens/s | 7.5 / 15.3 tokens/s |
| Images | read on the CPU, extra download | read on the GPU, already in the model file |

**Use the Strata version unless you have a reason not to.** The rest of this page is about that one, up to
[The Basalt version](#the-basalt-version).

The first run sets everything up, asking before each install. Later runs skip setup and go straight to the menu.
It works like [Qwen4-Runner](https://github.com/meamdumy/Qwen4-Runner), and you can have both installed.

## You need

- An NVIDIA GPU with **8 GB** or more, RTX 20 series or newer, with driver 580 or newer
- About **10 GB** of free disk space
- 16 GB of RAM or more
- Windows 10 or 11

It was tested on one PC: an RTX 5060 Ti 8 GB with 32 GB of RAM and Windows 11.

Setup installs the rest for you: Strata's official Windows build for Muse Glimmer (about 615 MB, kept inside the runner's
own folder), Claude Code if it is missing, and the model, which goes in LM Studio's models folder. Every download from
GitHub and Hugging Face is checked against its SHA-256. Hermes Agent and OpenCode are installed only the first time you
pick them.

## Install

Open PowerShell in the folder where you want to keep the script, then run:

```powershell
irm https://raw.githubusercontent.com/meamdumy/MuseGlimmer-Runner/main/muse-glimmer-run.ps1 -OutFile muse-glimmer-run.ps1; powershell -NoProfile -ExecutionPolicy Bypass -File .\muse-glimmer-run.ps1
```

Setup asks where to make the `MuseGlimmer-Runner` folder and creates seven desktop shortcuts: **Muse Glimmer** (asks which
harness), **Claude Code + Muse Glimmer**, **Hermes + Muse Glimmer**, **OpenCode + Muse Glimmer**,
**OpenCode Web + Muse Glimmer**, **Muse Glimmer Chat**
and **Muse Glimmer Settings**.

If you downloaded the file from the browser instead, run `Unblock-File .\muse-glimmer-run.ps1` once before starting it.

## Ways to run it

1. **Claude Code with the Glimmer check.** The model is asked whether each command, and each file change outside the
   work folder, could harm the PC. Fixed rules always block a few things, such as reading credentials, disk and boot
   changes, Windows system folders, registry edits and deleting whole drives. This mode is slow: Strata remembers one chat
   at a time, so after each check the whole chat is read again (about 28 seconds per command in a short session).
2. **Claude Code with `--dangerously-skip-permissions`.** It never asks you. Only the fixed rules still block things. You
   can turn the model's check on here too, in Settings.
3. **Claude Code that asks before commands**, with no model check.
4. **Hermes Agent**, with its own "smart" approvals.
5. **Hermes Agent with `--yolo`.** It never asks.
6. **OpenCode** that asks before commands and file changes.
7. **OpenCode that never asks.**
8. **OpenCode as a web page**, here and on your other devices (see below).
9. **Web chat** in your browser.

From the command line: `-Claude`, `-SkipPermissions`, `-Manual`, `-Hermes`, `-OpenCode` (add `-SkipPermissions` to either
for no prompts) `-OpenCodeWeb` or `-Web`. Also `-Settings`, `-Status`, `-Stop`, `-Setup` and `-Update` (newest Strata).

## OpenCode as a web page, on your other devices too

Pick **OpenCode web page** in the menu, use the **OpenCode Web + Muse Glimmer** shortcut, or run `muse-glimmer-run.ps1 -OpenCodeWeb`. The script starts the
model and OpenCode's own web page, and signs your browser in. If [Tailscale](https://tailscale.com/download) is installed
and connected, your other Tailscale devices can open the page as long as the window stays open. Nothing is opened to the
internet or in Windows Firewall.

On a Mac or Linux computer (or in WSL), with Tailscale signed in to the same account:

```bash
curl -fsSLO https://raw.githubusercontent.com/meamdumy/MuseGlimmer-Runner/main/opencode-remote.sh && chmod +x opencode-remote.sh && ./opencode-remote.sh
```

It finds your PC, asks for the page's password the first time, and opens the page in the default browser. After that,
`./opencode-remote.sh` is enough. For a phone or tablet, press **L** in the PC's window: it shows a link that signs in one
device and works for five minutes. Without a sign-in, the page only says that it finds no server.

- **Whoever is signed in can run commands on your PC.** The first start makes a random password. You can change it in
  Settings > OpenCode web page, and it is saved only in `settings.json` on your PC.
- OpenCode asks on the page before it runs a command or changes a file, unless you turn that off in Settings.
- The page only offers the model on your PC. OpenCode's own cloud models are switched off there unless you turn them on.
- Keep the PC awake. The page stops when it sleeps.

## Settings

Open **Muse Glimmer Settings**, run `-Settings`, or pick **Settings** in the harness menu. Changes apply at the next
launch, and the server restarts by itself when it has to.

| Group | What you can change |
|---|---|
| AI model | model, context size, thinking effort, temperature, top P, top K, min P, longest reply, image input, drafter, context memory format, and whether to ask for the model and context each time |
| Harness | default harness, whether to ask each time, what checks commands when nothing asks you, work folder, extra options for Claude Code, Hermes and OpenCode, what to do when the harness closes |
| OpenCode web page | password, whether to ask before commands, cloud models, Tailscale, port |
| Runner | port, network access, context layers on the GPU, speed check, unload when idle, models folder, extra strata-glimmer options |

One entry puts everything back to the defaults.

## Speed and size on an 8 GB card

Measured on an RTX 5060 Ti 8 GB with the 7.46 GB file, the only one of the three that fits on such a card:

| Context | Chat length | Reads | Writes |
|---|---|---|---|
| any | short | 550 to 690 tokens/s | 40 to 43 tokens/s |
| 48K | 16,000 tokens | 690 | 32 |
| 64K | 50,000 tokens | 360 | 18 |
| 128K | 27,000 tokens | 660 | 21 |

The whole model stays on the GPU. What is left over holds as much of the chat's memory as fits, and the rest goes to RAM,
which is why long chats write more slowly. After loading, the script checks the speed, and if other programs are using the
GPU memory it tries again with the chat's memory in RAM. Close games and other AI programs first: there is almost no GPU
memory to spare.

- **This file is heavily compressed.** On 24 short Python tasks it got 22 right at temperature 0.4, the script's default.
  Check what it writes.
- **Tool calls need help, and get it.** On its own, this file garbled about half of its tool calls in Claude Code, and
  Strata has nothing to prevent that. The script starts Strata through a small Python file (`glimmer-serve.py`) that puts
  in the correct first line of each call. With it, 16 of 16 test calls were right. If a later Strata version doesn't work
  with it, the server log says so.
- **Bigger cards** get a bigger, more exact file: 11.81 GB for 12 GB cards and 12.63 GB for 16 GB and up. Those sizes, and
  the DFlash 2 drafter, have not been tested here.
- **Image input is off** until you turn it on, because it needs another 2.1 GB download. Images are read on the CPU on
  cards under 24 GB. A small test picture took 10 seconds.
- **Thinking can't be turned off** with this model. `low` is the fastest setting.

## The Basalt version

Basalt itself refuses this model on 8 GB cards. `muse-glimmer-basalt-run.ps1` installs a build of Basalt with one change:
the layers that don't fit on the card stay in RAM and are copied over when they are needed. The change is in
[basalt-8gb.patch](basalt-8gb.patch), made for Basalt commit `c7537a6`, and the build is under
[Releases](https://github.com/meamdumy/MuseGlimmer-Runner/releases). It is unofficial, so please don't report its problems
to the Basalt project.

```powershell
irm https://raw.githubusercontent.com/meamdumy/MuseGlimmer-Runner/main/muse-glimmer-basalt-run.ps1 -OutFile muse-glimmer-basalt-run.ps1; powershell -NoProfile -ExecutionPolicy Bypass -File .\muse-glimmer-basalt-run.ps1
```

It needs an RTX 50-series card, 32 GB of RAM and about 14 GB of free disk. It gets its own folder, its own port (8091) and
two shortcuts, **Muse Glimmer Basalt** and **Muse Glimmer Basalt Settings**. The settings have an extra group for Basalt:
guesses per step, model layers in RAM, GPU memory to leave free, chat memory format and place, RAM for parked chats,
unload when idle and extra options.

Measured on an RTX 5060 Ti 8 GB, PCIe 3.0, 64K context, two answers each of about 1,000 tokens:

| Model file | Text | HTML |
|---|---|---|
| 11.74 GB, 2 bits | 7.55 tokens/s (9.94 and 5.91) | 15.3 tokens/s |
| 13.12 GB, 3 bits | 4.75 | 11.4 |

Nearly all of that time is spent copying layers over PCIe, so a faster slot should help. Text is slower than HTML because
the drafter guesses fewer words right.

## Please read

- **The model is uncensored.** Its refusals have been removed, so it will try to do whatever it is asked.
- **The Glimmer check is a best-effort filter, not a guarantee.** When a delete command was blocked in testing, the model
  tried to get around the block by disguising the command and by putting it in a script. Those tries were caught, but
  don't count on that every time. Decisions are written to `guard.log` in the app folder.
- An 8 GB card can't hold this model and another one at the same time. If Basalt from Qwen4-Runner is running, the
  script offers to stop it.
- A web page chat that was started on one model shows it as unavailable when another one is running. Pick the running model
  in that chat, or start a new one.

The model files come from [AtomicChat](https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF) and
[Kujirachan](https://huggingface.co/Kujirachan/Muse-Glimmer-1.5-30B-GSQ-RCO-CHiPS-Abliterated-GGUF), the image reader and
drafter from [ISTA-DASLab](https://huggingface.co/ISTA-DASLab/Muse-Glimmer-1.5-30B-GSQ-RCO-GGUF), and the Basalt files from
[nokeepai](https://huggingface.co/nokeepai/Muse-Glimmer-1.5-30B-Unbound-Basalt) and
[reah74](https://huggingface.co/reah74/Muse-Glimmer-1.5-30B-Uncensored-RCO-STQ-Basalt-16GB). This project isn't
affiliated with them or with Strata, Basalt, Meta, NVIDIA, Nous Research, OpenCode or Anthropic.

## License

[MIT](LICENSE). The license covers the scripts only. Strata and Basalt (both also MIT), the model and the other software that setup downloads
each come with their own licenses.
