# Changelog

All notable changes are generated from the commit history by ./changelog.sh.

## Unreleased

### Added
- watch the running model's log live with log.sh
- generate the changelog with git-cliff and gate it in CI
- generate the changelog from the commit history
- color the status values by meaning
- show weights freshness in status and color terminal reports
- show when each model's weights arrived on disk
- build the help listing from the command files
- point Claude Code at the server during init
- package the Claude Code integration as a halogen plugin
- add local web search and a fuller status report
- manage models from Claude Code with installed, delete, and init
- answer /halogen commands in Claude Code without a model request
- show current model info when swap.sh runs without an argument
- swap the running model in the background with readiness wait
- give Inkling a 512k context window
- switch between Qwen and Inkling with one command


### Changed
- drop the hfs shortcut and the doubled command form
- grow the changelog incrementally from its marker
- start every registry model through one generic run.sh path
- give the status report one coloring helper
- color each served figure and keep decode wording plain
- align the installed listing with the status layout
- merge swap.sh into use.sh with a force flag and a no-op guard
- drop dead variables and generalize usage comments
- one shared lookup for the running model
- read model names from the registry in delete, init, and installed
- move the Claude hook into the halogen plugin
- keep the Claude hook under .claude/hooks
- switch models with /halogen use and an installed check
- report the Halogen Flash server state in swap.sh status


### Documentation
- show argument levels and grouping in the help listing
- describe the search service and the plugin commands


### Fixed
- survive a stale repo pointer and keep cache-copy settings
- gate edge cases, refresh version compare, and doc claims
- align help, docs, and restart wording with real behavior
- setup check tells the truth about downloads and cache copies
- never answer the weights download prompt without a terminal
- clear the shellcheck warnings the CI checker reports
- keep changelog refreshes out of the changelog
- stop the gate from expanding wildcards in command arguments
- wait for the model container before starting the search service
- restore the project hook so /halogen answers without a model


### Maintenance
- fetch the full history so the changelog gate sees every commit
- run with least permissions and no stored credentials
- name the marketplace after the account


### Tests
- cover the start, stop, switch, and settings paths with stand-ins
- add a read-only test suite

## 1.4.2 - 2026-11-24

### Other
- Pin the default Halogen Flash version to 0.20.7

Update the recommended image and the version examples in docs and refresh.sh.

## 1.4.1 - 2026-11-24

### Other
- Document the any-IPv4 BIND_HOST and add the 1.4.1 changelog
- Accept any IPv4 address in BIND_HOST

run.sh only allowed 127.0.0.1 and 0.0.0.0, so a hand-written address such as a Tailscale IP was rejected even though podman publishes a port on one interface happily. Validate any IPv4 address, publish on it, show it in the connection info, and warn when the address is not on this machine.
- Document the low VRAM options and add the 1.4.0 changelog
- show 16-bit KV cache, clearer stop hint, drop weight boilerplate
- Say 'the missing weights' in the download prompts
- Show present weights beside the missing ones

The weights listing now names every file the configuration uses:
missing and incomplete files as warnings, files already on disk at
the right size as present. The header reads 'Some weights missing'.
- Quote the real download size in weight prompts

Download prompts add up only what is missing: a volume that already
holds the shared lookup table (or the vision sidecar) is quoted the
remaining size, not the full quant. Files present but short count by
their missing part. Sizes come from the repo's live listing when
reachable, from published sizes otherwise.

setup.sh --lowvram also names the folder prompt after the model it
sets up: 'Folder for the low VRAM model (about 102 GiB).'
- Add --lowvram: the low VRAM model (ht43) and the 8-bit KV cache

setup.sh --lowvram sets up the smaller model (ht43, ~102 GiB) instead
of v2 and always pairs it with the 8-bit KV cache (HALOGEN_KV8=1),
written into config.env. run.sh --lowvram forces the 8-bit KV cache
for one start without changing the model; an ht43 config gets it
automatically. The download prompts and the disk-space gate follow
the selected model.

(cherry picked from commit bd6b1b0be906330856ada8d80f898506a81fa781)
- Pin the default Halogen Flash version to 0.18.22

Update the recommended image and the version examples in docs and
refresh.sh.

## 1.3.1 - 2026-10-28

### Other
- Pin the default Halogen Flash version to 0.18.17

Update the recommended image and the version examples in the README,
README-96GB.md, docs, and refresh.sh.
- Add a Japanese 96 GB quick start

Mirror the English instructions below an EN | 日本語 switcher so Japanese
readers can follow the same branch switch and setup on the 96 GB machine.
- Add a 96 GB quick start for the experimental branch

Point 128 GB readers at README-96GB.md, which switches to the
strix-halo-96gb branch and runs the 96 GB setup.
- Pull the image without asking twice

Answering yes to an upgrade or a downgrade, or naming a version with --image, now pulls straight away. The pull prompt stays for the case where nothing was asked: config.env already pins a version that is not on disk.
- Say "No changes" when a refresh changed nothing

The closing banner compares a digest of config.env, the model files, and the versions on the machine against the one taken at the start. Declining a prompt, or asking for latest while already on it, now ends on that line instead of a plain finish.
- Flag a downgrade and say "Not deleted" on a decline

The Image section now opens with the yellow warning header when --image names an older version, so the prompt that follows is not missed. Declining the older-version cleanup now answers instead of going quiet.
- Trim the older-versions prompt and confirm a decline

Drops the line about re-downloading, and answers a no with "Keeping them." so the prompt is never left hanging.
- Make the strict prompt honor the default it is given

ask_yes_no_strict printed [Y/n] and read a bare Enter as yes whatever the caller passed, so the downgrade prompt downgraded on Enter. It now shows [y/N] and takes the default on a bare Enter, matching ask_yes_no.
- Name the older version first in the downgrade prompt

The line now reads "Halogen Flash v0.18.14 is older than v0.18.16.", so it leads with the version the prompt then asks about.
- Offer to clear older Halogen Flash versions after a refresh

refresh.sh now lists the older versions left on disk, says how much space they hold, and offers to delete them once the refresh has settled. The newest older version stays as the one to fall back to, so nothing is offered until a second older version exists. Sizes come from podman's per-image unique size: what removal actually frees.
- Swap in the 68 tok/s performance screenshot

docs/assets/performance-68-tok-s.png replaces the 55 tok/s capture; the img size matches the new 850x331 aspect.

## 1.2.2 - 2026-10-26

### Other
- Add the 1.2.2 changelog and refresh the version examples

README documents updating to a specific version. Docs and script hints now show 0.18.16 instead of the older examples.
- Tighten the Quick start goals wording
- Ship Halogen Flash v0.18.16 by default
- Show the version behind `latest` instead of the tag

Every message that printed `…:latest` now names the version.

- lib/common.sh: read the version from the image's own
  org.opencontainers.image.version label (image_version_local,
  image_version), from the registry when the image is not on disk
  (image_version_upstream), and apply it to a `latest` reference
  (resolve_moving_tag). image_display shows a reference with its
  version.
- refresh.sh: a `latest` pin is resolved to the exact version and
  written to config.env, the way a version typed on the command line
  is. A pin newer than the version this repo ships stays put instead
  of being offered a downgrade, and --image with an older version asks
  "Downgrade to vX?" first, defaulting to no.
- run.sh: the start banner shows the version.

## 1.2.1 - 2026-10-15

### Other
- Release v1.2.1
- README.md - new banner image

## 1.2.0-rc.1 - 2026-10-13

### Documentation
- setup no longer hashes the checkpoint


### Other
- Release v1.2.0-rc.1
- Add message style guide for user-facing text; link it from AGENTS.md
- Back up config before setup overwrites it; say when the model is not downloaded

- setup.sh copies config.env to backups/ before writing a new one, and
  prints the backup path
- setup.sh summary says 'Setup complete. The model is not downloaded.'
  when the model is missing, and tells the user to run ./run.sh
- refresh.sh: 'Latest model version found.'
- Name the product consistently in setup and refresh

- Setup banner: Qwen3.8-Flash-Next (Halogen Flash server)
- API-key prompt in setup.sh and refresh.sh: Halogen Server
- approved wording for the w4b switch, newer checkpoint, and unknown model file
- Tighten refresh, stop, and shared messages; name Halogen Flash

- Use Halogen Flash for the program, and name the model where a
  version number appears (Qwen 3.8 Flash model v2)
- refresh.sh: shorter flag and config errors; Halogen Flash prompts;
  upgrade prompt shows versions without image URLs; quant switch
  reports Switched model to v2 and Old model deleted; the update prompt
  states the destructive steps and lists the files it deletes;
  vision messages say 'vision file'; model download wording
- stop.sh: 'Stopping Halogen Flash...'
- lib/common.sh: shorter config and download messages; no developer
  pointers in user-facing errors
- Tighten setup.sh wording: startup, boot, GPU, and model messages

- Ctrl-C handler: one line per branch, names ./setup.sh
- sudo missing: shorter text, Arch commands unchanged
- Missing tools: one summary line; still-missing error names the
  manual install command for the detected distro
- GPU, kernel, reboot, network, API key, vision, slots, and model
  folder messages shortened; command displays kept
- Model check: the 'model found' line prints only when the size check
  passes
- Colour the Ready line

No is bold red, the same code as [ERR ]. Yes is bold green, the same
code as [ OK ].
- Say "select Yes when prompted to download"

Replaces "take the download" in both the decline message and the
Ready: no summary line.
- Refresh fetches missing or broken weights instead of describing them

The Weights section reported problems and pointed at another command. Now
it fixes them. Every file the quant needs is checked against its own size
floor, and anything missing, truncated or mismatched gets one offer:

  The checkpoint is not ready:
    qwen38-flash-next-v2.hgn     missing
    qwen38-flash-next-ngram.hgn  only 5.6 GiB, expect more than 42 GiB

  Download now? (~110 GiB, resumes if interrupted) [Y/n]:

Taking it clears any file that is present but wrong, downloads the set and
re-checks. Declining says what that means:

  Halogen cannot run without the checkpoint.
  Run ./refresh.sh again and take the download.

The lookup table was never checked before. A volume holding v2 without its
ngram reported "Checkpoint present and config.env matches the repo" and
exited green, leaving the server without the file it needs.

The closing block now carries the outcome, so "Refresh finished" cannot be
read as ready when it is not:

  Ready:      yes — ./run.sh
  Ready:      no — the checkpoint is not complete.
              Run ./refresh.sh again and take the download.

Offline, a volume that cannot be fetched says so rather than offering a
download that would fail.
- Stop the server first; drop the stale-server notes

Refresh changes the image, the checkpoint and the API key, and a running
container keeps whatever it started with. Rather than change things under a
live server and then explain what is stale, refresh now stops it up front:

  A Halogen Server instance is currently running. Stop it? (Required for
  updating) [Y/n]:

Declining exits without changing anything. With the server stopped before
any work starts, nothing downstream is stale, so the closing
"The server is running. To use the new image" note is gone.

The defensive stop inside stop_and_delete stays. It is redundant now that
the server is already down, but it keeps that function safe on its own.

API keys use the hl-gn- prefix instead of sk-lm-. Existing keys keep
working: nothing parses the prefix, and the scripts never rotate a key
that is already set.
- Spell out what the v2 switch does in the prompt

The prompt now carries the consequence at the decision point:

  Switch this volume to v2 now? (RECOMMENDED; deletes older quant and
  downloads new version ~110 GiB) [y/N]:
- Reword the API key and quant switch prompts

The API key section leads with the exposure rather than the mechanism:

  === Set API key ===
  Currently no API key is set. Any program can access Halogen without a key or password
  Generate an API key? (RECOMMENDED) [Y/n]:

The quant switch carries the same tag: "Switch this volume to v2 now?
(RECOMMENDED) [y/N]:".

setup.sh matches, so a fresh install and a refresh read the same way. The
DeepSeek Harness note is gone from both.
- Short version labels in the image section

Adds version_label, which prefixes the tag with "v" when it looks like a
version number and leaves other tags alone, so a :latest or a sha tag
never reads as "vlatest".

  config.env is on the recommended version: v0.17.4

  Pull the v0.17.4 image now? [Y/n]:

Blank line between the config state and the pull question. The upgrade
prompt and the Image present line use the same label.
- Say "Please enter y/n" at the upgrade prompt

Shorter and directive. The accepted forms stay as they were - y, Y, yes,
n, N, no, in any case - the message just does not spell them out.
- Reject anything but yes or no at the upgrade prompt

ask_yes_no with a yes default reads any answer not starting with "n" as
yes. At the engine upgrade that is the wrong shape: a user who types
0.16.2 means something this script will not do, and silently getting
0.17.4 alongside "config.env updated to ...0.17.4" reads as consent to
their own input.

ask_yes_no_strict accepts only a clear yes or no and re-asks otherwise.
Enter still means yes, whitespace is stripped, full words are
case-insensitive, and end of input falls back to the default so a piped
or closed stdin cannot hang the script.

Used at the upgrade prompt only. Every other yes/no prompt keeps the
lenient behaviour.
- Ask "Upgrade to v0.17.4?" instead of a raw image prompt

The old prompt showed the full reference twice, then asked for an image
with the whole registry path as the default. Replace it with a yes/no:

  config.env pins:      ghcr.io/peonist-ai/halogen-flash-server:0.11.5
  This repo recommends: ghcr.io/peonist-ai/halogen-flash-server:0.17.4

  Upgrade to v0.17.4? [Y/n]

Declining now says so instead of silently doing nothing. Any other version
is set with --image, which still expands a bare tag or :latest to a full
reference.
- Never delete from a volume that holds both quants

A volume can hold w4b and v2 at the same time, and that is a supported
state. Two paths treated it as a reason to delete.

With the config explicitly pinned to w4b while v2 sat on the volume, the
switch offered to delete w4b and re-download the v2 that was already
there. Now a volume with v2 installed takes a config-only repoint: no
stop, no delete, no download. With HALOGEN_CHECKPOINT unset the engine
already prefers v2, so that case was left alone all along.

setup.sh offered the delete on the presence of w4b alone, framed as
freeing space for a download that might not be needed. With v2 installed
the same prompt is a space reclaim only.

v2_installed checks the size floor as well as existence. A truncated or
zero-byte v2 is not "already downloaded", and calling it that would skip
a transfer that is genuinely needed; those still route to the switch
that re-fetches.

The repoint clears the CHECKPOINT_SHA256 pin when the repo is unreachable
rather than leaving w4b's hash pointing at a v2 file, which would report
a mismatch on a good file. The Weights section re-pins it when online.
- Add API key setup to setup.sh and refresh.sh

Engine 0.17.4 can require a key on the API port. Clients send it as
Authorization: Bearer <key> or x-api-key: <key>; /health stays open and
every other route answers 401 without the key.

setup.sh offers a key on both bindings and writes it under # Engine. A
declined key is written as a commented placeholder, never an empty
assignment: the engine refuses to start on HALOGEN_API_KEY set to empty,
so forwarding one would take the server down. run.sh drops an empty value
for the same reason.

An existing key is never rotated by a re-run. setup.sh extracts it with
grep before overwriting config.env, and refresh.sh reports it and leaves
it alone. Rotating would 401 every client and agent configured with the
old value, which is never something a refresh should do on its own.

Keys are sk-lm- plus 24 hex characters from /dev/urandom, read with od so
no pipe closes early under pipefail.

Backups now get mode 700. They hold the whole config, key included; cp -a
already kept each file's 0600, but the directory was listable.

Docs: the claim that no API key exists in this engine is no longer true.
Reworded the bind row, added the HALOGEN_API_KEY row, the run.sh flag,
and the refresh step.
- Ship 0.17.4 and place added config keys in the right section

Bump the pinned engine from 0.17.3 to 0.17.4.

rewrite_config_key takes an insert-after key. A config.env written by an
older setup.sh has no HALOGEN_CHECKPOINT, and appending it dropped the new
key under the "# Advanced (uncomment to override)" header, where it read
as part of the commented-out block. It now lands directly below
HALOGEN_IMAGE, inside the Engine section.

Docs: engine 0.17.4 added opt-in API keys, so the claim that no key
exists in the engine is no longer true. Reworded to say this repo sets
none, and point at HALOGEN_API_KEY for anyone who wants one.
- Ship engine 0.17.3 and move the default quant from w4b to v2

The engine changed its default checkpoint to qwen38-flash-next-v2.hgn at
0.15.0 and deprecated w4b at 0.16.2. Bump the shipped version and make
this repo's file checks, download excludes and prompts follow whichever
quant a deployment runs.

lib/common.sh: v2 and its n-gram lookup table are now the default names,
with the w4b pair kept as the legacy set. selected_checkpoint mirrors the
engine's auto-detect so an unpinned volume reports the quant it actually
serves. weights_check, hf_download_excludes and the curl fallback take the
quant, so a v2 download never pulls w4b's 118 GiB and vice versa. Local
size floors are per file. rewrite_config_key moved here from refresh.sh.

refresh.sh: a volume still on w4b gets one prompt to move to v2 -- stop
the server, delete the w4b files, download v2 in their place. Defaults to
no. config.env is rewritten before anything is deleted, so an interrupted
transfer leaves the config pointing at v2 and every repair path leads
forward. The pinned hash and the vision hash are now kept in sync with the
shell, which stops a spurious mismatch right after the switch.

run.sh: passes -e HALOGEN_CHECKPOINT and checks the quant it is about to
run. setup.sh: installs v2, writes the checkpoint path, and offers the
w4b delete before the disk gate, since that delete is what frees the room
the v2 download needs.
- point the documentation links at halogen-flash-server
- add Halogen creator X handle
- Added banner image
- Improve, clean up README.md
- drop the checkpoint sha256 checks; clarify the kernel-param prompt

## 1.1.0-rc.3 - 2026-09-29

### Documentation
- bring how-it-works in line with the setup changes


### Other
- bullet the setup questions and note the kernel-param prompt
- report weights sizes in GiB
- default the kernel-param prompt to yes
- offer to add the kernel params
- honour a computed checkpoint hash mismatch
- show the kernel-param commands where the check runs

## 1.1.0-rc.2 - 2026-09-29

### Documentation
- list kernel params last; changelog 1.1.0-rc.2


### Other
- require python3 to read the repo's file listing

## 1.1.0-rc.1 - 2026-09-28

### Documentation
- bring the docs in line with the preflight


### Other
- drop the inert --ulimit memlock flag
- preflight phase — universal tool check, sudo gate, Ubuntu HWE kernel
- offer to install curl
- try 'uvx hf' as a downloader when the host hf CLI is absent
- offer to install tuned; make the GRUB rebuild command family-aware

## 1.0.0-rc.4 - 2026-09-24

### Other
- stay quiet when up to date; add --image and --verify

## 1.0.0-rc.3 - 2026-09-23

### Other
- trim the prompts and apply the chosen version directly

## 1.0.0-rc.2 - 2026-09-23

### Other
- fix the Ubuntu 24.04 list item
- note the kernel 7.0 install for Ubuntu 24.04
- Pin engine 0.13.5; refresh.sh upgrades to it

HALOGEN_RECOMMENDED_IMAGE in lib/common.sh is the single source of truth: setup.sh writes it into a new config.env, and refresh.sh compares it with an existing one and offers the update. refresh.sh takes the recommended version on Enter, expands a bare tag (0.13.5, :latest) to a full reference, and backs up config.env before changing it.

An existing install upgrades with git pull, ./refresh.sh, ./run.sh -- no setup.sh re-run.
- cleaned up README.md
- Added coding agents usage instructions to README
- trim the vision, concurrency, and weights prompts
- Add AGENTS.md
- setup.sh downloads the weights; run.sh repairs incomplete ones

setup.sh offers the weights download during setup, using the engine image's own hf, so a completed setup starts serving instead of downloading. The download skips the sidecars the configuration does not use: the vision sidecar unless vision is on, the speed overlay, and the MTP head.

run.sh checks the weights before starting and offers to download or repair anything missing or the wrong size, including a checkpoint that is present but truncated. Both check exact byte size against the repo's live listing and offer the checkpoint's sha256. HF_TOKEN raises rate limits.
- Ubuntu/GRUB gets a one-command kernel-param line
- Kernel params: recommend the validated 3-param set

ttm.pages_limit=31457280 / amdgpu.gttsize=122880 (the matched 120 GiB pair in use on the reference Strix Halo), amd_iommu=off. vm_update_mode, noretry and sg_display are dropped: the engine runs fine at their defaults.
- GiB to GB
- Sizes and units: ~122 GiB for the fetch, GiB everywhere

Every user-facing size now says ~122 GiB (the real HF repo total incl. sidecars) instead of ~118, and the 128 GB machine/RAM references become 128 GiB to match what btop/df report.
- Free-disk requirement is 130 GiB everywhere (units)

The check was already GiB (df -B1G); the README line now says GiB too, so it matches what btop/df report. Also fixes a stale code comment left at 125.
- port question is asked second, list order matches setup.sh
- Clean up README.md
- Disk gate: flat 130 GiB hard stop, no override band

The fetch is 122.5 GiB (weights plus sidecars), so 130 is the floor with real slack. Under it, setup stops; the 125-130 'continue anyway' prompt is gone.
- Raise the free-disk gate to 125 GiB (the fetch is 122.5 GiB)

Hard stop under 125 GiB free when a download is needed, still skipped when the checkpoint is already on disk. The HF repo totals 122.51 GiB (checkpoint + quality/overlay-speed sidecars + MTP head + vision), so 120 was below the real fetch size.
- merge the vision sections, drop llama.cpp leftovers and the memory model
- --log saves the engine output to logs/ (off by default)
- GPU access check in setup.sh; drop leftover llama.cpp comments

Test actual device access (/dev/kfd, /dev/dri/render*) rather than group membership, offer AMD's documented fix, and stop until a fresh session applies it.
- Default port 8731, matching the image's own API port
- Leave reasoning effort at the engine default (xhigh); document the override
- Step 5: verify existing checkpoint; skip the disk gate when no download is needed
- Default weights dir to ~/models/halogen-models
- Recommend 1-8 in the slots re-prompt message
- Step 5: show the real fallback default after 'choose a different directory'
- Step 5: three-option menu (create / choose different / exit), bounded retries on invalid dirs
- Clarify the tuned-profile prompt
- Step 5: explicit create-or-exit menu for the weights directory, Ctrl-C reminder
- Non-root ports only; slots >8 need explicit confirmation; drop the KV pool question
- Slot bounds: warn past 8, reject 0; Ctrl-C trap in setup.sh; run.sh range checks
- Live sha256 from the HF tree API; setup fetches the vision sidecar
- Configurable weights dir (MODELS_DIR) and checkpoint integrity checks
- Environment overrides config.env keys (per-start reasoning effort etc.)
- Default reasoning effort to medium instead of the template's xhigh
- Use ~/halogen-models for weights, matching the upstream quickstart
- Initial commit: Qwen3.8-Flash-Next on Strix Halo via halogen-flash-server

