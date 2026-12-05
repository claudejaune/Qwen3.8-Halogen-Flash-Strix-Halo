# Qwen3.8-Flash-Next on AMD Strix Halo (Halogen Flash Server)

<img width="1280" height="640" alt="Halogen_ Qwen 3 8 Flash Banner-wizard-colorfix-resized" src="https://github.com/user-attachments/assets/0695b759-9f55-4368-87bb-a988c57b1260" />

Local inference can be intimidating at first. So many engines, so many models, each with a thousand different custom quants.

So we made a set of convenience scripts for running Qwen3.8-Flash-Next on a single Strix Halo machine through [Halogen Flash Server](https://github.com/peonist-ai/halogen-flash-server) — a [high-performance](#performance) inference engine by [Peonist.ai](https://x.com/high52weeks), custom-built for Qwen 3.8 Flash.

**The short-term goal** is to give you an *excellent* starting point for local inference on a fresh Fedora, Ubuntu, or Arch install on an AMD Strix Halo. No prior experience with running local AI models needed — the scripts guide you through every step.

**The long-term goal** is to make you so good at this that you don't need these scripts anymore (but feel free to keep using them if you prefer!)

## Quick start

> These instructions apply to 128 GB Strix Halo. If you have the 96 GB version, see [README-96GB.md](README-96GB.md) (experimental).

### Prerequisites

- AMD Strix Halo with 128 GB RAM
- 130 GiB free disk minimum
- `podman`, `python3`, Kernel 7.0 or newer (handled by script if missing)
- Arch Linux specific: `sudo` installed and configured (missing in minimal install)

### Set up and run

Clone the repo and run the setup

```bash
git clone https://github.com/claudejaune/Qwen3.8-Halogen-Flash-Strix-Halo
cd Qwen3.8-Halogen-Flash-Strix-Halo
./setup.sh
```

The setup script will ask you questions, configure your system accordingly, and download the weights (~122 GiB; resumes if interrupted). Once configured, just run the server:

```bash
./run.sh
```

To stop the server, press Ctrl-c from the same terminal, or run `./stop.sh`.

### What setup.sh asks you

- Network binding: `localhost` (default) or all interfaces (0.0.0.0). `config.env` also takes a single address, such as a Tailscale IP, to publish on that interface only.
- The port to run it on
- Vision on/off
- Parallel slots (maximum allowed concurrent requests)
- Weights directory (default `~/models/halogen-models`, preserved across re-runs)
- Optimized kernel boot params: offered when missing

### Updating

From inside the repo, run:

```bash
git pull
./refresh.sh
```

Offers to stop the server and guides you through the rest of the process.

#### Updating to a specific version

To update to a specific Halogen Flash version (e.g., to try versions newer than the pinned ones or roll back to an older version in case of a regression), run:

```bash
git pull
./refresh.sh --image 0.18.17
```

You can also pull the latest Halogen Flash version offered by upstream:

```bash
git pull
./refresh.sh --image latest
```

## Using with coding agents (Pi, OpenCode, etc)

Point your harness to the IP address, port (`http://127.0.0.1:8731/v1` by default), and API key you chose, or tell your agent to add it to your harness' models list. It should then appear as `Halogen Qwen 3.8 Flash` (or whatever you named it) in your list.

### Using with Claude Code

Run `./claude-config.sh` after setup to point Claude Code at this server. It adds the server address, the API key, and the model names to `~/.claude/settings.json`, leaves everything else in that file untouched, and changes nothing when the values already match. Restart Claude Code to apply.

The repo ships a `/halogen` integration that answers from local scripts, without a request to the server: status, `start`, `stop`, `restart`, `use qwen|inkling`, `models`, `installed`, `delete qwen|inkling`, `init`, and `help`. Open Claude Code in this repo's folder and the commands work as they are (approve the project hook when asked, once).

To use the commands from any folder, install the integration as a plugin from your own marketplace:

```
/plugin marketplace add RAprogramm/ccplugins
/plugin install halogen@ra
```

Then the commands are `/halogen:status`, `/halogen:start`, `/halogen:stop`, `/halogen:use qwen`, `/halogen:models`, `/halogen:installed`, `/halogen:delete`, `/halogen:init`, and `/halogen:help` — or just type `hfs` from any folder (`hfs status`, `hfs use inkling`, `hfs stop`).

No clone needed: on a machine without Halogen Flash, `/halogen` says so, `/halogen init` starts the setup and the download of Qwen3.8-Flash-Next in the background, `/halogen status` shows the progress, and `/halogen start` starts the server once it is done.

Claude Code's built-in web search answers through a search service of your own: run `./search.sh install` once (needs Halogen Flash v0.21.0 or newer). Queries then go to your machine's search service and nowhere else. `./search.sh status` shows the state and `./search.sh test` runs one live search. After a server restart, run `./search.sh start` while the model is still loading — the server checks for the service once at startup; `./swap.sh` does it for you.

## Saving VRAM

Strix Halo has plenty of VRAM, but you can save some in case you want to run other models while Halogen Flash stays loaded.

### Use the 8-bit KV cache

You can save ~6-7 GB of VRAM by using the 8-bit KV cache instead of the default 16-bit. Expect a (very slight) intelligence/quality loss.

Run the server as follows:

```bash
./run.sh --lowvram
```

Same quant, nothing to download. You can switch back to 16-bit KV cache by running `run.sh` without the `--lowvram` option.

### Use the smaller quant

Halogen Flash also offers a smaller quant called `ht43`. It's ~8.4 GB smaller than the full-size `v2` one. Expect a (very slight) intelligence/quality loss.

Run `setup.sh` as follows:

```bash
./setup.sh --lowvram
```

This will modify your config file to use the smaller `ht43` model and offer to download it (~53.7 GiB). It'll also switch the KV cache to 8-bit to save even more VRAM. 

Run Halogen Flash as usual:

```bash
./run.sh
```

## Performance

Stable, sustained 65+ tok/s decode on multi-turn development on *real* codebases, without benchmark number trickery.

<img width="784" height="305" alt="Halogen Flash performance at 68 tok/s" src="docs/assets/performance-68-tok-s.png" />

Need raw numbers anyway? Look at the [official stats](https://github.com/peonist-ai/halogen-flash-server#measured) or [benchmark it yourself](https://github.com/peonist-ai/halogen-flash-server#measuring-a-checkpoint) (and let us know what you find!) 

## Documentation

- [Environment flags](https://github.com/peonist-ai/halogen-flash-server/blob/main/docs/FLAGS.md): for advanced users
- [Troubleshooting](docs/troubleshooting.md): if you get stuck
- [How it works](docs/how-it-works.md): deets for nerds and clankers

## Credits

- Official Halogen Flash repo: [peonist-ai/halogen-flash-server](https://github.com/peonist-ai/halogen-flash-server). Halogen Flash is the real powerhouse. This repo is just a set of convenience scripts.

## License

- This repo: MIT — see [LICENSE](LICENSE)
- Halogen Flash: [EULA](https://github.com/peonist-ai/halogen-flash-server/blob/main/LICENSE.md)
