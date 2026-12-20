<div align="center"><a name="readme-top"></a>

<img src=".github/capa-en.png" alt="KCU Automáticos" width="100%">

# KCU Automáticos

**Scripts that keep Windows PCs running by themselves.**

**English** · [Português (Portugal)](README.pt-PT.md)

[▶️ YouTube](https://www.youtube.com/@KCUuLab) · [💬 Discord](https://discord.gg/PB48nVT9Ze) · [🎬 KCU Estúdio](https://whop.com/kcu-estudio-8e1c/) · [💡 Ideas](https://github.com/orgs/KCUuLAB/discussions/categories/ideas)

[![Check](https://github.com/KCUuLAB/kcu-automaticos/actions/workflows/verificar.yml/badge.svg)](https://github.com/KCUuLAB/kcu-automaticos/actions/workflows/verificar.yml) [![][licenca]](LICENSE) [![][commit]](https://github.com/KCUuLAB/kcu-automaticos/commits) [![][discord]][discord-link] [![][youtube]][youtube-link] [![][instagram]][instagram-link]

</div>

<details>
<summary><kbd>Contents</kbd></summary>

- [How it works](#how-it-works)
- [What is here](#what-is-here)
- [Install](#install)
- [Precautions](#precautions)
- [Episodes](#episodes)
- [FAQ](#faq)
- [More from KCU Lab](#more-from-kcu-lab)
- [💬 Community](#-community)
- [Licence](#licence)

</details>

**Scripts that keep a Windows PC running by itself.** They clear the RAM when needed, shut the PC down in the small hours without interrupting anyone's work, do maintenance, restart services that go down, watch temperatures and disks, and warn on Discord when something goes wrong, saying what is happening and what to do.

> Each folder is independent: install only the ones you need. The times are the defaults and you can change them when installing. Do not use `desligar-noite` or `reinicio-reserva` on a PC that works at night.

## How it works

```mermaid
flowchart LR
    agenda["🗓️ Task Scheduler<br/>folder \KCU\"] --> vbs["👻 iniciar_oculto.vbs<br/>runs without a window"]
    vbs --> ram["🧹 Clear RAM<br/>every 30 min"]
    vbs --> noite["🌙 Night shutdown<br/>01:00"]
    vbs --> manut["🧽 Maintenance<br/>daily and weekly"]
    vbs --> vigia["👀 Service watchdog<br/>every 5 min"]
    vbs --> arr["🚀 Startup<br/>when you log in to Windows"]
    vbs --> maq["🖥️ Machine status<br/>every 10 min"]
    vbs --> sens["🌡️ Sensors<br/>every 5 min"]
    vbs --> pag["📊 Status page<br/>7 states"]
    vigia --> gpu["🎮 Free the GPU<br/>ComfyUI idle"]
    vigia -- "went down?" --> rearr["🔁 Starts again<br/>up to 3 times in 24 h"]
    rearr -- "used up" --> ajuda["🆘 Asks for help"]
    noite -- "busy?" --> espera["⏳ Checks again<br/>in 15 min"]
    maq -- "estado.json" --> pag
    sens -- "sensores.json" --> pag
    vigia -- "attempts" --> pag
    otim["🛠️ Optimise Windows<br/>by hand, once"] -. "-Desfazer" .-> otim
    sens & ajuda -- "opened / closed" --> alertas["🧾 Alerts<br/>problem, impact, solution"]
    alertas --> discord["💬 Discord"]
    noite & manut & vigia & maq -. "only when it matters" .-> discord
```

## What is here

| Folder | What it does | When (you can change it) |
|---|---|---|
| [`limpar-ram`](limpar-ram) | Empties the RAM "standby list" **only** when there is less than 1 GB free. It does not touch the programs' memory. | every 30 min |
| [`desligar-noite`](desligar-noite) | Shuts the PC down in the small hours, **unless** someone is using it, the GPU or the CPU are busy, Claude Code is working or a program from your list is open. It tries again every 15 min. | 01:00 |
| [`atualizar-ao-desligar`](atualizar-ao-desligar) | Before shutting down at night, it checks what is in Windows Update and winget and says what it **would install** (only security software and the programs on your list). For now it is only a rehearsal: it installs nothing. | with the night shutdown |
| [`reinicio-reserva`](reinicio-reserva) | Restarts the PC if it was left on and has been idle for 30 min. | 05:00 |
| [`manutencao`](manutencao) | Cleans temporary files, error reports, the update cache and Docker. Watches disk health and free space. | daily at 13:30, weekly on Sunday at 14:00 |
| [`vigia-servicos`](vigia-servicos) | Checks whether your services respond. If one fails twice in a row, it starts it again, **at most 3 times in 24 h** and each time further apart (right away, 30 min, 60 min); then it stops and asks for help on Discord. It warns you if the PC shut down suddenly (a power cut). | every 5 min |
| [`sensores`](sensores) | Reads the CPU and GPU temperatures (LibreHardwareMonitor) and the disks' health (smartctl). Limits in a file of your own. It warns when an alert opens and when it closes, never repeating itself. A heartbeat for Healthchecks, if you want. | every 5 min |
| [`alertas`](alertas) | The format of the notices, in Python and PowerShell, with a catalogue: each notice gives equipment, service, time, problem, evidence, impact, history, probable cause, solution and state, with level `CRITICAL`, `HIGH`, `MEDIUM` or `LOW`. | used by the others |
| [`libertar-gpu`](libertar-gpu) | When ComfyUI is idle with models on the card, it unloads them so games get the whole GPU. | with the watchdog |
| [`arranque`](arranque) | When you log in to Windows, it opens the programs and services on your list, **only** if they are not open yet. It checks by port or by process. | at login |
| [`acordar-wol`](acordar-wol) | Turns on another PC in the house by Wake-on-LAN and waits for it to answer. | by hand |
| [`estado-maquinas`](estado-maquinas) | Checks whether the machines on your list are on (ping or port) and whether they have pending updates: this PC (Windows Update), Linux with apt, Mac, or a command of your own over SSH. It writes `estado.json` and `estado.html` and warns when one goes down. | every 10 min (updates every 6 h) |
| [`estado-pagina`](estado-pagina) | A small "operations centre", **only on this PC** (127.0.0.1): each service and each machine with one of 7 states (Healthy, Warning, Degraded, Recovering, Outdated, Failed, Off), from your checks, `estado-maquinas`, `vigia-servicos` and `sensores`. Python, with nothing to install besides Python. | at login |
| [`medir-fps`](medir-fps) | Measures a game's FPS with Intel's official PresentMon: average FPS, 1% low, frametimes and what is limiting it (CPU or GPU). It saves a JSON summary to compare before and after. | by hand |
| [`driver-nvidia`](driver-nvidia) | Updates the NVIDIA Game Ready (WHQL) driver when the PC is idle: only from `download.nvidia.com`, only with NVIDIA's signature, with a restore point first and the previous installer kept for `-Reverter`. It does not install with games open or the card busy, and it never restarts. | 04:00 and after startup |
| [`otimizar-windows`](otimizar-windows) | Removes telemetry, ads and suggestions, sets up weekly automatic cleaning and (if you ask) gaming tweaks. Only documented settings, all with `-Desfazer`. Full list in the [folder's README](otimizar-windows/README.md). | by hand, once |
| [`comum`](comum) | Shared pieces: running hidden, creating tasks, warning on Discord. | - |

## Install

You need Windows 10 or 11. The PowerShell that comes with it is enough. Start with a single folder.

1. **Download** the repository to a fixed folder, for example `C:\kcu-automaticos`.
2. **Read the README of the folder** you want to use and prepare its configuration, if it needs one (the `.exemplo.json` files).
3. **Rehearse.** Open **PowerShell as administrator**. These commands show what they would do, without deleting or shutting down anything:

   ```powershell
   cd C:\kcu-automaticos
   powershell -ExecutionPolicy Bypass -File limpar-ram\limpar_ram.ps1 -Ensaio
   powershell -ExecutionPolicy Bypass -File desligar-noite\desligar_noite.ps1 -Ensaio
   powershell -ExecutionPolicy Bypass -File manutencao\manutencao.ps1 -Semanal -Ensaio
   powershell -ExecutionPolicy Bypass -File estado-maquinas\estado_maquinas.ps1 -Ensaio -Completo
   powershell -ExecutionPolicy Bypass -File sensores\sensores.ps1 -Ensaio
   powershell -ExecutionPolicy Bypass -File driver-nvidia\driver_nvidia.ps1 -Ensaio
   powershell -ExecutionPolicy Bypass -File otimizar-windows\otimizar_windows.ps1 -Ensaio
   ```

   `vigia-servicos`, `libertar-gpu` and `reinicio-reserva` have no rehearsal mode: read the folder's README before installing them.
4. **Check** that what appeared is really what you want.
5. **Install** only the tasks you chose:

   ```powershell
   powershell -ExecutionPolicy Bypass -File limpar-ram\instalar.ps1
   powershell -ExecutionPolicy Bypass -File manutencao\instalar.ps1
   powershell -ExecutionPolicy Bypass -File desligar-noite\instalar.ps1 -Hora 01:00
   ```

6. **Verify** that the tasks were created:

   ```powershell
   Get-ScheduledTask -TaskPath '\KCU\'
   ```

7. **To remove**, run the same `instalar.ps1` with `-Remover`. To pause for a few days, disable the task in Task Scheduler, in the `KCU` folder.

### Discord notices (optional)

Create a webhook in your channel (Channel Settings → Integrations → Webhooks) and keep it **in an environment variable**, never in the code:

```powershell
[Environment]::SetEnvironmentVariable('KCU_DISCORD_WEBHOOK', 'https://discord.com/api/webhooks/...', 'User')
```

### Turning the PC on by itself in the morning

The night shutdown only makes sense if the PC turns itself back on. In the BIOS, look for **"RTC Alarm"**, **"Power On By RTC"** or **"Resume by Alarm"** and set the time (for example, 09:00). The name changes from brand to brand.

### Service watchdog

Copy `servicos.exemplo.json` to `servicos.json` and put your services in it. Each one needs:
- a way to check whether it is alive: `url` (does it respond?) or `processo` (is it open?);
- a way to start it again: `tarefa` (a scheduled task) or `programa` (an .exe);
- optionally, `matar`: a piece of the command text of the processes to close before starting again.

A service that does not come back is not restarted forever: the watchdog tries **at most 3 times in 24 h** (the 1st right away, the 2nd 30 min later, the 3rd 60 min after that). After that it leaves it alone and asks for help **once** on Discord, in the format of [`alertas`](alertas); when the service comes back, it tells you too. The attempts are kept in `vigia_servicos.estado.json`, which the status page reads.

### Machine status

Copy `maquinas.exemplo.json` to `maquinas.json`. Each machine has a `nome` and:
- `host` (does it answer ping?) and/or `porta` (does the TCP port accept a connection? this counts for more than ping, because some networks block it). With neither of the two, it is this PC;
- optionally `atualizacoes`: `windows` (this PC), `apt` (Debian, Ubuntu, Proxmox), `macos`, or `comando` with a `comando` of your own that writes one line per pending update. The last three need `ssh` (`utilizador@host`) **with a key, no password**: test first with `ssh utilizador@host echo ok`. Do not use double quotes in the `comando` (PowerShell 5.1 breaks them).

Nothing is installed: it only looks for what is pending. The result goes in `estado.json` and `estado.html`, next to the script.

### Status page

It needs Python 3.8 or newer. Copy `verificacoes.exemplo.json` to `verificacoes.json` and put your services in it (`url` or `porta`, and `host` if it is not this PC). If `maquinas`, `vigia` and `sensores` point to the files of `estado-maquinas`, `vigia-servicos` and `sensores`, the page brings it all together and gives each service and each machine one of **7 states** (the rules are in the [folder's README](estado-pagina/README.md)). Open `http://127.0.0.1:8765`. The page only listens on this PC; it is not visible on the network.

```powershell
powershell -File estado-pagina\arrancar_pagina.ps1 -Ensaio   # runs the checks once and shows them
```

### Sensors

It needs LibreHardwareMonitor (the `.dll` files in `sensores\lhm\`) and smartmontools. The steps are in the [folder's README](sensores/README.md).

## Precautions

- **Read before you run.** These are scripts with administrator permissions. They are commented line by line so you can understand them.
- **Clearing RAM does not speed up a PC with little RAM.** It only avoids the stutters when the Windows cache takes up all the memory. If your PC is always at its limit, the fix is more RAM.
- **The scripts only use ASCII** (no accents), because PowerShell 5.1 reads files without a BOM badly.

<div align="right">

[![][voltar]](#readme-top)

</div>

## Episodes

| Ep. | Video | Code | What changed |
|---|---|---|---|
| 00 | *coming soon* | [ep00](../../tree/ep00) | First public version |

What changed in each version is in the [CHANGELOG](CHANGELOG.md).

## FAQ

**Does it work on Windows 10?**
Yes, on 10 and on 11. The PowerShell version that already comes with Windows is enough.

**The night shutdown turned my PC off in the middle of a game!**
It should not: it does not shut down if you used the mouse or the keyboard in the last 20 min, or with the GPU above 30%. If it happened, open an *issue* with the `desligar_noite.log`.

**Can I put this on a server that nobody uses?**
Yes. In that case, remove `desligar-noite` and keep the watchdog, the maintenance and the RAM clearing.

**I have an idea.**
Go to the [Discussions](https://github.com/orgs/KCUuLAB/discussions/categories/ideas).

## More from KCU Lab

Want to build a home server? The guide is [kcu-stack](https://github.com/KCUuLAB/kcu-stack). Other tools at [github.com/KCUuLAB](https://github.com/KCUuLAB) and the videos on [YouTube](https://www.youtube.com/@KCUuLab).

## 💬 Community

| | |
|---|---|
| 💬 **[KCU Estúdio Discord](https://discord.gg/PB48nVT9Ze)** | Chat, ask questions and get private help by ticket. |
| 💡 **[Ideas on GitHub](https://github.com/orgs/KCUuLAB/discussions/categories/ideas)** | Suggest improvements: the good ones go in, with your name. |
| ▶️ **[KCU Lab on YouTube](https://www.youtube.com/@KCUuLab)** | Full videos, from start to finish, with no cuts. |

<div align="right">

[![][voltar]](#readme-top)

</div>

## Licence

[PolyForm Noncommercial 1.0.0](LICENSE): you can use, study, change and share this **for personal, non-commercial use**. Selling, reselling or using this in a business needs permission: talk to us on Instagram [@kcuu.lab](https://www.instagram.com/kcuu.lab).

**Brand and images:** the KCU name, the logos and the product images belong to KCU Lab, all rights reserved. The licence covers only the code and the documentation. See [MARCA.md](MARCA.md).

<div align="right">

[![][voltar]](#readme-top)

</div>

[voltar]: https://img.shields.io/badge/BACK_TO_TOP-151515?style=flat-square&labelColor=black
[discord]: https://img.shields.io/badge/Discord-community-5865F2?style=flat-square&labelColor=black&logo=discord&logoColor=white
[discord-link]: https://discord.gg/PB48nVT9Ze
[instagram]: https://img.shields.io/badge/Instagram-kcuu.lab-E4405F?style=flat-square&labelColor=black&logo=instagram&logoColor=white
[instagram-link]: https://www.instagram.com/kcuu.lab/
[youtube]: https://img.shields.io/badge/YouTube-KCU_Lab-FF0000?style=flat-square&labelColor=black&logo=youtube&logoColor=white
[youtube-link]: https://www.youtube.com/@KCUuLab
[loja]: https://img.shields.io/badge/Store-Whop-FA4616?style=flat-square&labelColor=black
[loja-link]: https://whop.com/kcu-services/
[licenca]: https://img.shields.io/badge/licence-PolyForm_NC_1.0-E2B04A?style=flat-square&labelColor=black
[commit]: https://img.shields.io/github/last-commit/KCUuLAB/kcu-automaticos?style=flat-square&labelColor=black&color=E2B04A&label=updated
