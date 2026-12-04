# Changelog

All notable changes are generated from the commit history by ./changelog.sh.

<!-- changelog: ed21ac2306f205403c3c47381db0220889e70dd6 -->

## 2026-12-04

### Added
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

### Fixed
- stop the gate from expanding wildcards in command arguments
- wait for the model container before starting the search service
- restore the project hook so /halogen answers without a model

### Changed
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
- grow the changelog incrementally from its marker

### Documentation
- show argument levels and grouping in the help listing
- describe the search service and the plugin commands

### Tests
- cover the start, stop, switch, and settings paths with stand-ins
- add a read-only test suite

### Maintenance
- name the marketplace after the account

## 2026-11-24

### Other
- Pin the default Halogen Flash version to 0.20.7
- Document the any-IPv4 BIND_HOST and add the 1.4.1 changelog
- Accept any IPv4 address in BIND_HOST

## 2026-11-02

### Other
- Document the low VRAM options and add the 1.4.0 changelog
- Banner: show 16-bit KV cache, clearer stop hint, drop weight boilerplate
- Say 'the missing weights' in the download prompts
- Show present weights beside the missing ones
- Quote the real download size in weight prompts
- Add --lowvram: the low VRAM model (ht43) and the 8-bit KV cache
- Pin the default Halogen Flash version to 0.18.22

## 2026-10-28

### Other
- Pin the default Halogen Flash version to 0.18.17

## 2026-10-27

### Other
- Add a Japanese 96 GB quick start
- Add a 96 GB quick start for the experimental branch

## 2026-10-26

### Other
- Fold the release candidates into 1.3.0
- Add the 1.3.0-rc.2 changelog entry
- Pull the image without asking twice
- Add the 1.3.0-rc.1 changelog entry
- Say "No changes" when a refresh changed nothing
- Flag a downgrade and say "Not deleted" on a decline
- Trim the older-versions prompt and confirm a decline
- Make the strict prompt honor the default it is given
- Name the older version first in the downgrade prompt
- Offer to clear older Halogen Flash versions after a refresh
- Swap in the 68 tok/s performance screenshot
- Add the 1.2.2 changelog and refresh the version examples
- Tighten the Quick start goals wording
- Ship Halogen Flash v0.18.16 by default
- Show the version behind `latest` instead of the tag

## 2026-10-15

### Other
- Release v1.2.1

## 2026-10-13

### Other
- README.md - new banner image
- Release v1.2.0-rc.1
- Add message style guide for user-facing text; link it from AGENTS.md

## 2026-10-12

### Other
- Back up config before setup overwrites it; say when the model is not downloaded
- Name the product consistently in setup and refresh
- refresh.sh: approved wording for the w4b switch, newer checkpoint, and unknown model file
- Tighten refresh, stop, and shared messages; name Halogen Flash
- Tighten setup.sh wording: startup, boot, GPU, and model messages

## 2026-10-10

### Other
- Colour the Ready line
- Say "select Yes when prompted to download"
- Refresh fetches missing or broken weights instead of describing them
- Stop the server first; drop the stale-server notes
- Spell out what the v2 switch does in the prompt
- Reword the API key and quant switch prompts
- Short version labels in the image section
- Say "Please enter y/n" at the upgrade prompt
- Reject anything but yes or no at the upgrade prompt
- Ask "Upgrade to v0.17.4?" instead of a raw image prompt
- Never delete from a volume that holds both quants
- Add API key setup to setup.sh and refresh.sh
- Ship 0.17.4 and place added config keys in the right section
- Ship engine 0.17.3 and move the default quant from w4b to v2

## 2026-10-01

### Other
- README: point the documentation links at halogen-flash-server
- add Halogen creator X handle
- Added banner image
- Improve, clean up README.md

## 2026-09-29

### Documentation
- setup no longer hashes the checkpoint
- bring how-it-works in line with the setup changes
- list kernel params last; changelog 1.1.0-rc.2

### Other
- changelog: 1.1.0-rc.4
- setup.sh: drop the checkpoint sha256 checks; clarify the kernel-param prompt
- README: bullet the setup questions and note the kernel-param prompt
- lib/common.sh: report weights sizes in GiB
- setup.sh: default the kernel-param prompt to yes
- setup.sh: offer to add the kernel params
- setup.sh: honour a computed checkpoint hash mismatch
- setup.sh: show the kernel-param commands where the check runs
- setup.sh: require python3 to read the repo's file listing

## 2026-09-28

### Documentation
- bring the docs in line with the preflight

### Other
- run.sh: drop the inert --ulimit memlock flag
- setup.sh: preflight phase — universal tool check, sudo gate, Ubuntu HWE kernel
- setup.sh: offer to install curl
- common.sh: try 'uvx hf' as a downloader when the host hf CLI is absent
- setup.sh: offer to install tuned; make the GRUB rebuild command family-aware

## 2026-09-24

### Other
- refresh.sh: stay quiet when up to date; add --image and --verify

## 2026-09-23

### Other
- refresh.sh: trim the prompts and apply the chosen version directly
- README: fix the Ubuntu 24.04 list item
- README: note the kernel 7.0 install for Ubuntu 24.04
- Pin engine 0.13.5; refresh.sh upgrades to it
- Add CHANGELOG.md
- cleaned up README.md
- Added coding agents usage instructions to README
- setup.sh: trim the vision, concurrency, and weights prompts
- Add AGENTS.md
- setup.sh downloads the weights; run.sh repairs incomplete ones

## 2026-09-22

### Other
- Setup: Ubuntu/GRUB gets a one-command kernel-param line
- Kernel params: recommend the validated 3-param set
- README.md: GiB to GB
- Sizes and units: ~122 GiB for the fetch, GiB everywhere
- Free-disk requirement is 130 GiB everywhere (units)
- README: port question is asked second, list order matches setup.sh
- Clean up README.md
- Disk gate: flat 130 GiB hard stop, no override band
- Raise the free-disk gate to 125 GiB (the fetch is 122.5 GiB)
- Docs: merge the vision sections, drop llama.cpp leftovers and the memory model
- run.sh: --log saves the engine output to logs/ (off by default)
- GPU access check in setup.sh; drop leftover llama.cpp comments

## 2026-09-21

### Other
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

## 2026-09-19

### Other
- Live sha256 from the HF tree API; setup fetches the vision sidecar
- Configurable weights dir (MODELS_DIR) and checkpoint integrity checks
- Environment overrides config.env keys (per-start reasoning effort etc.)
- Default reasoning effort to medium instead of the template's xhigh
- Use ~/halogen-models for weights, matching the upstream quickstart

## 2026-09-18

### Other
- Initial commit: Qwen3.8-Flash-Next on Strix Halo via halogen-flash-server
