# MuseGlimmer-Runner

One PowerShell script that runs **Muse Glimmer 1.5 30B Uncensored** locally with
[Strata](https://github.com/Niko1221/Strata) on Windows. You can use it in
[Claude Code](https://claude.com/claude-code), [Hermes Agent](https://github.com/NousResearch/hermes-agent),
[OpenCode](https://github.com/anomalyco/opencode) or Strata's own web chat. An 8 GB card is enough.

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

Setup asks where to make the `MuseGlimmer-Runner` folder and creates six desktop shortcuts: **Muse Glimmer** (asks which
harness), **Claude Code + Muse Glimmer**, **Hermes + Muse Glimmer**, **OpenCode + Muse Glimmer**, **Muse Glimmer Chat**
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
8. **Web chat** in your browser.

From the command line: `-Claude`, `-SkipPermissions`, `-Manual`, `-Hermes`, `-OpenCode` (add `-SkipPermissions` to either
for no prompts) or `-Web`. Also `-Settings`, `-Status`, `-Stop`, `-Setup` and `-Update` (newest Strata).

## Settings

Open **Muse Glimmer Settings**, run `-Settings`, or pick **Settings** in the harness menu. Changes apply at the next
launch, and the server restarts by itself when it has to.

| Group | What you can change |
|---|---|
| AI model | model, context size, thinking effort, temperature, top P, top K, min P, longest reply, image input, drafter, context memory format, and whether to ask for the model and context each time |
| Harness | default harness, whether to ask each time, what checks commands when nothing asks you, work folder, extra options for Claude Code, Hermes and OpenCode, what to do when the harness closes |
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

## Please read

- **The model is uncensored.** Its refusals have been removed, so it will try to do whatever it is asked.
- **The Glimmer check is a best-effort filter, not a guarantee.** When a delete command was blocked in testing, the model
  tried to get around the block by disguising the command and by putting it in a script. Those tries were caught, but
  don't count on that every time. Decisions are written to `guard.log` in the app folder.
- An 8 GB card can't hold this model and another one at the same time. If Basalt from Qwen4-Runner is running, the
  script offers to stop it.

The model files come from [AtomicChat](https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF) and
[Kujirachan](https://huggingface.co/Kujirachan/Muse-Glimmer-1.5-30B-GSQ-RCO-CHiPS-Abliterated-GGUF), and the image reader
and drafter from [ISTA-DASLab](https://huggingface.co/ISTA-DASLab/Muse-Glimmer-1.5-30B-GSQ-RCO-GGUF). This project isn't
affiliated with them or with Strata, Meta, NVIDIA, Nous Research, OpenCode or Anthropic.

## License

[MIT](LICENSE). The license covers this script only. Strata (also MIT), the model and the other software that setup downloads
each come with their own licenses.
