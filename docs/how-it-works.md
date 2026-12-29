# How it works

Details for people who want to know what's actually going on. For the short
version, see the [main README](../README.md).

## The engine

[halogen-flash-server](https://github.com/peonist-ai/halogen-flash-server)
ships as a single prebuilt image,
`ghcr.io/peonist-ai/halogen-flash-server:<version>`. Everything it does is
configured by environment variables read once at startup; the full list with
defaults is its [docs/FLAGS.md](https://github.com/peonist-ai/halogen-flash-server/blob/main/docs/FLAGS.md).

One image serves one checkpoint. The current one is
`qwen38-flash-next-v2.hgn` (62 GiB) with its lookup table
`qwen38-flash-next-ngram.hgn` (48 GiB) beside it — about 110 GiB together,
plus a tokenizer. `HALOGEN_CHECKPOINT` names the file the engine loads, and
setup writes the v2 path into `config.env`. `./setup.sh --lowvram` writes
the smaller `qwen38-flash-next-ht43.hgn` (54 GiB, same lookup table, about
102 GiB together) and turns on the 8-bit KV cache. The 0.14 quant,
`qwen38-flash-next-w4b.hgn` with its 2.4 GiB quality sidecar, is deprecated
upstream since engine 0.16.2; `refresh.sh` offers to replace it with v2 on a
volume that still holds it.

Weights come from Hugging Face on the container's first start
(`HALOGEN_DOWNLOAD=peonist-ai/halogen-qwen3.8-flash-next`). With that
variable set and the volume writable, later starts re-fetch nothing except a
stale sidecar; unset, the container opens no outbound connections.

`setup.sh` and `run.sh` also offer the fetch on the host side, running the
image's bundled `hf`. A completed setup leaves the weights in place, so the
container starts serving instead of downloading.

## What setup.sh does

1. **sudo** — required to install anything. The script never configures it; a
   missing `sudo` stops setup with the commands to set it up.
2. **Tools** — checks `git`, `curl`, `python3`, `podman`, and `tuned` on every
   distro and installs any that are missing in one package-manager call.
   `python3` reads the weights repo's file listing; on Arch, setup installs the
   `python` package, which provides it.
3. **GPU access** — confirms your user can open `/dev/kfd` and a
   `/dev/dri/render*` node. If not, it runs AMD's fix
   (`sudo usermod -aG render,video $USER`).
4. **Kernel** — the engine needs **kernel 7.0+** (the read-only registration of
   the checkpoint is refused on 6.x). On Ubuntu setup offers to install the HWE
   kernel.
5. **Kernel params** — checks the boot command line against the set halogen was
   measured on and offers to add what is missing, using `grubby`, systemd-boot,
   or GRUB. Setup backs up the file it edits and confirms the params landed;
   they take effect at the next boot.
6. **Reboot gate** — when step 3 or 4 changed something, setup stops here so one
   reboot covers the new group memberships, the new kernel, and any new params
   together. With only new params, setup carries on and asks for the reboot at
   the end.
7. **Questions** — network binding, port, an API key, the tuned
   `accelerator-performance` profile, vision, slots, and the weights
   directory (preserved across re-runs).
8. **Checkpoint state** — queries the HF repo for the checkpoint's current
   sha256 and, when a checkpoint is already on disk, judges completeness by
   size. `./refresh.sh --verify` hashes an existing file on request.
9. **Legacy quant** — a volume holding the deprecated w4b files gets one
   prompt to delete them. Without v2 on the volume that is what frees the
   room the download needs. With v2 already installed the two coexist, and
   the same prompt is offered as a space reclaim only — declining leaves
   both weights in place and the server on v2. The vision sidecar and the
   tokenizer are always kept; both quants use them.
10. **Disk check** — the weights are ~110 GiB (~102 GiB with `--lowvram`);
    setup stops under 130 GiB free (120 GiB with `--lowvram`) when a
    download is actually needed.
11. **Write config.env** — before anything is downloaded.
12. **Fetch phase** — offers to `podman pull` the image, then the weights.
    Arrived files are checked by exact byte size against the repo's live
    listing. The download includes only the files the configuration uses.

**`--lowvram`:** `./setup.sh --lowvram` sets up the low VRAM model (ht43)
with the 8-bit KV cache. `./run.sh --lowvram` forces the 8-bit KV cache for
one start without changing the model.

**Ctrl-C is safe**: setup.sh traps it and says where things stand. Before the
config is written, the only change is any bootloader edit you approved — run
`./setup.sh` again to complete setup. After it is written, the message says the
config was saved. An interrupted weights download resumes when you re-run
`./setup.sh` or `./run.sh`.

## config.env reference

`config.env` is a plain `KEY=value` data file that `run.sh` reads. Values are
**data, not code** — they are never evaluated, so a config file can't inject
commands. The loader (`lib/common.sh`) only accepts the keys listed in
`CONFIG_ALLOWED_KEYS` and refuses anything else. Full-line `#` comments and
blank lines are allowed. `setup.sh` creates the file owner-only (mode 0600)
because it can hold `HF_TOKEN`.

**Precedence: environment beats the config file.** Any key that is set in
the shell's environment when a script runs keeps its value instead of what
the config file says — so a one-off start needs no edit:

```bash
HALOGEN_REASONING_EFFORT=medium ./run.sh
```

```bash
# Server
BIND_HOST=127.0.0.1
PORT=8731

# Weights
MODELS_DIR=/home/you/models/halogen-models

# Engine
HALOGEN_IMAGE=ghcr.io/peonist-ai/halogen-flash-server:0.24.0
HALOGEN_CHECKPOINT=/models/qwen38-flash-next-v2.hgn
HALOGEN_KV_SLOTS=4
HALOGEN_VISION_TOWER=1
```

| Variable | Default | Meaning |
|---|---|---|
| `BIND_HOST` | `127.0.0.1` | The host address the API port is published on. `127.0.0.1` publishes on loopback only; `0.0.0.0` publishes on every interface; any other address this machine holds — a Tailscale address, for example — publishes on that address alone. Anything past loopback is reachable by others on that network, which is what the API key is for — setup offers one on every binding. Any IPv4 address is accepted; a host name or an IPv6 address is not. `./setup.sh` writes only `127.0.0.1` or `0.0.0.0`, so a re-run replaces a hand-written address. |
| `PORT` | `8731` | Host port; mapped to the container's fixed API port 8731 (`-p 127.0.0.1:$PORT:8731`). The default matches the image's own API port, so host and container agree on one number. |
| `MODELS_DIR` | `~/models/halogen-models` | Where the weights (~110 GiB) live and download into; mounted at `/models` in the container. setup.sh preserves it across re-runs. |
| `CHECKPOINT_SHA256` | *(written by setup)* | The sha256 the HF repo currently lists for the checkpoint, queried live at every setup run. refresh.sh re-queries and compares — a difference means upstream shipped a new version (or your file is damaged). Offline setups leave it commented. |
| `VISION_SHA256` | *(written by setup, vision only)* | Same idea for the vision sidecar. |
| `HALOGEN_IMAGE` | set by setup | The image (and tag) run.sh starts. One pinned tag; change it via `./refresh.sh`. |
| `HALOGEN_CHECKPOINT` | `/models/qwen38-flash-next-v2.hgn` | The checkpoint the engine loads, as a path inside the container's `/models` volume. setup.sh writes the v2 path, or the ht43 path with `--lowvram`. The scripts read the base name to decide which files to check and which to leave out of a download, so a v2 volume never pulls w4b. Unset, the engine picks its own default. |
| `HALOGEN_API_KEY` | *(setup offers one; unset = no key)* | Require an API key on the API port. Clients send it as `Authorization: Bearer <key>` (OpenAI-shaped clients) or `x-api-key: <key>` (Anthropic-shaped ones). `/health` stays open; every other route answers 401 without the key. Several keys may be comma-separated. **Set but empty refuses to start**, so `run.sh` drops an empty value rather than forwarding it. setup.sh generates `hl-gn-` plus 24 hex characters and never rotates an existing key on a re-run. `HALOGEN_API_KEY_FILE` is the alternative that reads the key from a mounted file so it stays out of the container's environment; set that one *or* `HALOGEN_API_KEY`, not both. |
| `HALOGEN_KV_SLOTS` | `4` | Conversations generating at once. Each stream runs at its own speed; past 8 total throughput stops growing. |
| `HALOGEN_KV8` | *(unset = off)* | The 8-bit KV cache: the attention cache's keys and values are kept in 8 bits instead of 16, which nearly halves its memory for a decode cost of about 1–2%. `./setup.sh --lowvram` writes `1`; `./run.sh --lowvram` forces it on for one start whatever the config says. Needs Halogen Flash 0.18.9 or newer. |
| `HALOGEN_KV_POOL_POSITIONS` | *(unset = the image's default)* | Advanced: the KV pool's size in positions — one pool shared by all slots. Unset uses the image's own sizing. |
| `HALOGEN_VISION_TOWER` | *(unset = off)* | `1` loads the vision sidecar beside the checkpoint and enables image input on `/v1/chat/completions` and `/v1/responses`. |
| `HALOGEN_REASONING_EFFORT` | *(unset = the model's own `xhigh`, recommended by the model card)* | Reasoning effort for a request that names none: `minimal`, `low`, `medium`, `high` or `xhigh`. setup.sh leaves it commented in config.env; uncomment it (e.g. `medium` to think less) or override per start (`HALOGEN_REASONING_EFFORT=medium ./run.sh`). A request that sends `reasoning_effort` wins; `/health` reports the effective default. |
| `HALOGEN_CTX` | *(unset = 262144)* | Advanced: the most context ONE request may use. The native context is the default; there is normally no reason to set this. |
| `HALOGEN_MODEL_ID` | *(unset)* | Advanced: the model id at `/v1/models`. A label; useful to run two stacks on one host. |
| `HALOGEN_EXTRA_ENV` | *(unset)* | Advanced: space-separated `KEY=value` pairs passed as extra `-e` arguments, for any `HALOGEN_*` variable this repo does not name (e.g. `HALOGEN_TEMPERATURE=1.0 HALOGEN_TOP_P=0.95 HALOGEN_TOP_K=20` for the model card's sampling settings). |
| `HALOGEN_CACHE_HOST` | *(unset)* | Host directory mounted at `/cache`, so a disk prompt cache set with `HALOGEN_CACHE_DIR=/cache` in `HALOGEN_EXTRA_ENV` survives a `--rm` container and a restart. Unset, nothing is mounted and the cache stays inside the container. The filesystem must accept direct I/O; the engine refuses a tmpfs or overlay cache. |
| `HALOGEN_NPU_MODELS` | *(unset = NPU off)* | Comma-separated model names or `/models` paths for the NPU. Setting it passes `/dev/accel/accel0` and the list to the engine. The host needs the IOMMU on (`amd_iommu=on iommu=pt`), and the engine must be Halogen Flash 0.18.21 or newer. run.sh stops with an error when the device is missing. |
| `HALOGEN_XRT_LIB_DIR` | *(unset)* | Host directory with the three XRT libraries (`libxrt_coreutil.so.2`, `libxrt_core.so.2`, `libxrt_driver_xdna.so.2`). When set, run.sh mounts them at `/opt/xilinx/xrt/lib` and `/opt/xilinx/lib/x86_64-linux-gnu`, for a host driver that rejects the image's bundled XRT. Use it only with `HALOGEN_NPU_MODELS`. |
| `HALOGEN_NPU_HOST_FLOOR_GIB` | *(unset = engine default)* | Host memory the NPU may keep before it answers `503 host_memory` instead of compacting memory under the GPU engine. Use it only with `HALOGEN_NPU_MODELS`. |
| `HF_TOKEN` | *(unset)* | Optional Hugging Face access token for the weights download, which raises rate limits. Set it in the environment or in config.env. |

## What run.sh starts

The assembled command, with defaults filled in:

```bash
podman run --rm --name halogen-flash \
  --device /dev/kfd --device /dev/dri \
  --group-add keep-groups \
  --ipc=host \
  -p 127.0.0.1:8731:8731 \
  -e HALOGEN_DOWNLOAD=peonist-ai/halogen-qwen3.8-flash-next \
  -e HALOGEN_KV_SLOTS=4 \
  -e HALOGEN_CHECKPOINT=/models/qwen38-flash-next-v2.hgn \
  [-e HALOGEN_API_KEY=hl-gn-...] \
  [-e HALOGEN_KV_POOL_POSITIONS=...] [-e HALOGEN_CTX=...] \
  [-e HALOGEN_MODEL_ID=...] [-e HALOGEN_VISION_TOWER=1] \
  [-e HALOGEN_KV8=1] [-e HALOGEN_REASONING_EFFORT=...] [-e KEY=value ...] \
  -v ~/models/halogen-models:/models \
  ghcr.io/peonist-ai/halogen-flash-server:0.24.0
```

- **`--ipc=host` is load-bearing**: without it the GPU runtime dies during
  startup, and no `shm_size` substitutes. This is measured, not folklore —
  see the image's `docker-compose.yml` comments.
- `--group-add keep-groups` is the podman form of being in the `video` and
  `render` groups.
- The engine's own port (8730) is **never published**: its protocol has no
  authentication. Only the API (8731, mapped to `$PORT` on the `BIND_HOST`
  address) is reachable.
- The models volume is read-**write**: first start downloads into it, and a
  later start re-fetches a stale quality sidecar if it is writable.
- `--name halogen-flash` makes the container findable by `stop.sh` and
  refuses a second run while the first one exists.

Before any of that, `run.sh` checks the weights and offers to download or
repair anything missing or the wrong size, using the same `hf download` setup
uses. A local size pass runs first; anything it flags is checked against the
repo's live byte sizes.

## Kernel params

The engine runs on the amdgpu/KFD stack and its memory design depends on it:
the checkpoint is mapped and registered with the GPU in place, never copied.
The command line this repo recommends (validated on a 128 GiB machine):

| Parameter | What it does |
|---|---|
| `amd_iommu=off` | Disables AMD IOMMU. Worth 13-16% of prefill. **Breaks NPU and DMA isolation.** |
| `ttm.pages_limit=31457280` | Max 4 KiB pages the GPU can pin — the 120 GiB GTT ceiling. **A size, not a constant; tuned to a 128 GiB machine.** |
| `amdgpu.gttsize=122880` | GTT size in MiB (120 GiB), set to match the pages_limit ceiling. |

All of these **require a reboot** — they're read once at boot. `setup.sh` checks
your values and offers to add what is missing: it backs up the bootloader file
it edits, confirms the params landed, and reports a failure rather than a
success when they did not. It never reboots; that stays with you. Verify after
reboot:

```bash
cat /proc/cmdline | tr ' ' '\n' | grep -E 'iommu|ttm|amdgpu'
```

Two more things the engine asks of the host:

- **BIOS UMA carve-out: set it to Auto (its minimum).** A fixed block for the
  iGPU is taken before the kernel boots and never shows up as missing — the
  machine just reports itself smaller. This server does not need it; it
  drives the GPU through GTT.
- **`tuned` profile `accelerator-performance`** (runtime, no reboot) for
  maximum throughput.

## Downloading the weights

The weights are fetched with the engine's own command,
`HF_HUB_OFFLINE=0 hf download peonist-ai/halogen-qwen3.8-flash-next
--local-dir <MODELS_DIR>`, run by the host's `hf` CLI, by `uvx hf`, or by the
image's bundled `hf` (`podman run --entrypoint /usr/local/bin/hf`, which needs
no GPU devices). A resumable `curl` fetch covers a host with none of those.

The download includes only the files the configuration uses: the checkpoint
this deployment runs and its lookup table, the vision sidecar when vision is
on, and the tokenizer. It skips the speed overlay and the MTP head, which
this deployment does not use, and it skips the files of the quant generation
this deployment does not run — so switching to v2 never pulls w4b's 118 GiB
along with it.

`setup.sh` offers the download after it writes the config; `run.sh` offers it
when its pre-flight finds a file missing or the wrong size. Both resume from
`<MODELS_DIR>/.cache/huggingface/`. Set `HF_TOKEN` for higher rate limits.

## Weights integrity

The checkpoint is ~62 GiB and the single most expensive thing on disk, so
every layer of this repo checks it:

1. **Live remote hash** (setup and refresh): the repo's tree API
   (`huggingface.co/api/models/…/tree/main`) lists the sha256 of every LFS
   file. `setup.sh` writes the *current* checkpoint hash into config.env as
   `CHECKPOINT_SHA256` — re-running setup always re-queries, so the pin never
   goes stale when the creators ship a new version. `refresh.sh` re-queries
   and compares three ways:
   - **remote ≠ config's pin** → upstream shipped a new version. Hashing the
     local file (a few minutes) tells a stale pin from a stale disk: if the
     local file *is* the new version, config.env is re-pinned and nothing is
     downloaded; if it is not, refresh.sh offers to stop the server and
     delete **only** the files of the quant this deployment runs; the
     vision sidecar and the tokenizer are left alone, and the current
     ones are re-downloaded (resumable).
   - **remote ≠ local file** → the file is damaged; delete and re-download.
   - **everything matches** → optionally verify the local file against the
     live hash.
2. **Size check** (setup and `run.sh`): the tree API lists each file's byte
   size, so a truncated or partial file is caught without any hashing.
   `setup.sh` compares against the live listing on every run; `run.sh`
   consults it when its local size pass flags a problem. Both offer to
   re-download what fails. With the repo unreachable, the checkpoint is judged
   against its ~110 GiB floor.
3. **Offline fallback**: with the repo unreachable, refresh.sh falls back to
   config's pinned hash, or a hash it recorded once into
   `<MODELS_DIR>/checkpoint.sha256`, or the size check alone.

`VISION_SHA256` works the same way for the vision sidecar (0.84 GiB), which
the engine **never downloads itself** — the container's entrypoint refuses
to start with `HALOGEN_VISION_TOWER=1` and no sidecar file beside the
checkpoint. setup.sh offers to fetch and verify it when you enable vision;
refresh.sh repairs or updates it if it goes missing or stale.

All network steps are best-effort: offline never blocks setup or refresh, and
the checkpoint is hashed only when you ask for it (`./refresh.sh --verify`).

## Container updates

After `git pull`, `./refresh.sh`:

1. Turns a `latest` pin into the exact version it points at and writes that
   version to `config.env`, so every message names a number. Then compares the
   version in `config.env` with the one this repo ships: a newer one stays put,
   an equal one is confirmed, and an older one asks **Upgrade to v0.24.0?** —
   yes takes it, no stays put. The prompt accepts only yes or no; a typed
   version is rejected and the question repeats. Another version is set with
   `./refresh.sh --image 0.16.2`, which expands a bare tag such as `0.24.0` or
   `:latest` to a full reference. Naming a version older than the one in use
   asks **Downgrade to v0.16.2?** first, and the default is no. `config.env` is
   backed up to `backups/` first
2. Offers to `podman pull` the image (the default is yes when the version
   changed)
3. **Quant switch** — when the pinned image is 0.15.0 or newer and the volume
   still holds the deprecated w4b checkpoint, one prompt offers to move to
   v2: stop the server, delete the w4b files, and download v2 and its lookup
   table in their place. The prompt defaults to **no**; declining changes
   nothing. The vision sidecar and the tokenizer are kept — both quants use
   them. `config.env` is rewritten **before** anything is deleted, so an
   interrupted transfer leaves the config pointing at v2 and every repair
   path leads forward to completing it rather than back to a half-deleted
   w4b. Nothing is offered when the pinned image predates 0.15.0.

   **A volume holding both quants is never deleted from.** When v2 is
   already installed there is nothing to download, so the destructive path
   does not apply. With `HALOGEN_CHECKPOINT` unset the server already runs
   v2 and the w4b files are left alone. If `config.env` still names w4b, a
   prompt offers to repoint it to v2 — a config-only change that stops
   nothing, deletes nothing, and downloads nothing. Keeping both weights
   side by side is a supported choice. A v2 file that is present but under
   its size floor counts as not installed, so a truncated download still
   routes to the switch that re-fetches it.
4. **API key** — only for a deployment that never got one. With no
   `HALOGEN_API_KEY` in `config.env`, one prompt offers to generate a key and
   write it into the Engine section. A key that already exists is reported and
   left alone: rotating it would 401 every client and agent configured with
   the old value, which a refresh never does on its own. Rotate by running
   `./setup.sh` or editing `config.env`.
5. Re-checks the checkpoint and the vision sidecar against the repo
   (Weights integrity above)

An update is `git pull`, `./refresh.sh`, `./run.sh`: `run.sh` pulls the image
when it is missing. Weights are never re-fetched for a new tag.
