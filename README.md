# MuseGlimmer-Runner

One PowerShell script that runs **Muse Glimmer 1.5 30B Uncensored** locally with
[llama.cpp](https://github.com/ggml-org/llama.cpp) on Windows. You can use it in
[Claude Code](https://claude.com/claude-code), [Hermes Agent](https://github.com/NousResearch/hermes-agent),
[OpenCode](https://github.com/anomalyco/opencode) or llama.cpp's own web chat. An 8 GB card is enough.

The first run sets everything up, asking before each install. Later runs skip setup and go straight to the menu.
It works like [Qwen4-Runner](https://github.com/meamdumy/Qwen4-Runner), and you can have both installed.

## You need

- An NVIDIA GPU with **8 GB** or more, RTX 20 series or newer, with driver 580 or newer
- About **10 GB** of free disk space
- 16 GB of RAM or more
- Windows 10 or 11

It was tested on one PC: an RTX 5060 Ti 8 GB with 32 GB of RAM and Windows 11.

Setup installs the rest for you: llama.cpp's official Windows CUDA build (about 640 MB), the Visual C++ runtime and
Claude Code if they are missing, and the model, which goes in LM Studio's models folder. Every download from GitHub
and Hugging Face is checked against its SHA-256. Hermes Agent and OpenCode are installed only the first time you pick
them.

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
   changes, Windows system folders, registry edits and deleting whole drives.
2. **Claude Code with `--dangerously-skip-permissions`.** It never asks you. The Glimmer check still runs.
3. **Claude Code that asks before commands**, with no model check.
4. **Hermes Agent**, with its own "smart" approvals.
5. **Hermes Agent with `--yolo`.** It never asks.
6. **OpenCode** that asks before commands and file changes.
7. **OpenCode that never asks.**
8. **Web chat** in your browser.

From the command line: `-Claude`, `-SkipPermissions`, `-Manual`, `-Hermes`, `-OpenCode` (add `-SkipPermissions` to either
for no prompts) or `-Web`. Also `-Settings`, `-Status`, `-Stop`, `-Setup` and `-Update` (newest llama.cpp).

## Settings

Open **Muse Glimmer Settings**, run `-Settings`, or pick **Settings** in the harness menu. Changes apply at the next
launch, and the server restarts by itself when it has to.

| Group | What you can change |
|---|---|
| AI model | model, context size, thinking effort, temperature, top P, top K, min P, repetition penalty, longest reply, image input, drafter, context memory format, and whether to ask for the model and context each time |
| Harness | default harness, whether to ask each time, work folder, extra options for Claude Code, Hermes and OpenCode, what to do when the harness closes |
| Runner | port, network access, layers on the GPU, speed check, unload when idle, models folder, extra llama-server options |

One entry puts everything back to the defaults.

## Speed and size on an 8 GB card

Measured on an RTX 5060 Ti 8 GB with a 12,000-token prompt:

| Model file | Context | Reads | Writes |
|---|---|---|---|
| **7.46 GB (default)** | 64K or 128K | 1,080 tokens/s | 42 tokens/s |
| 7.46 GB | 256K, 4 layers on the CPU | 790 | 19 |
| 7.95 GB | 32K | 1,065 | 41 |
| 7.95 GB | 64K, 2 layers on the CPU | 750 | 25 |
| 7.95 GB | 128K, 4 layers on the CPU | 780 | 18 |

The script works out how many layers fit. After loading it checks the speed, and if another program is using the GPU
memory it tries again with fewer layers.

- **These files are heavily compressed.** On 24 short Python tasks, both files got 21 right at temperature 0.4, the
  script's default. At the model's own default of 1.0 the 7.46 GB file got 14 of 24 right and the 7.95 GB file 20 of 21.
  Check what it writes.
- **Now and then a reply fails** with "output that does not match the expected peg-native format": the model garbled its
  own reply format. It happened in 1 to 2 of 100 short test requests. Ask again, or start a new chat in the web page.
- **The DFlash 2 drafter is off.** On this card it leaves less room for the model and made replies slower. Try it in
  Settings on a bigger card.
- **Image input is off** until you turn it on, because it needs another 3.9 GB download. Images are read on the CPU.

## Please read

- **The model is uncensored.** Its refusals have been removed, so it will try to do whatever it is asked.
- **The Glimmer check is a best-effort filter, not a guarantee.** When a delete command was blocked in testing, the model
  tried to get around the block by disguising the command and by putting it in a script. Those tries were caught, but
  don't count on that every time. Decisions are written to `guard.log` in the app folder.
- An 8 GB card can't hold this model and another one at the same time. If Basalt from Qwen4-Runner is running, the
  script offers to stop it.

The model files come from [AtomicChat](https://huggingface.co/AtomicChat/Muse-Glimmer-1.5-30B-Uncensored-GGUF). This
project isn't affiliated with AtomicChat, Meta, llama.cpp, NVIDIA, Nous Research, OpenCode or Anthropic.

## License

[MIT](LICENSE). The license covers this script only. llama.cpp, the model and the other software that setup downloads
each come with their own licenses.
