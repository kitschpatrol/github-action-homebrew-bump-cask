<!-- title -->

# github-action-homebrew-bump-cask

<!-- /title -->

<!-- badges({ githubRelease: true }) -->

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/license/mit)
[![CI](https://github.com/kitschpatrol/github-action-homebrew-bump-cask/actions/workflows/ci.yml/badge.svg)](https://github.com/kitschpatrol/github-action-homebrew-bump-cask/actions/workflows/ci.yml)
[![GitHub Release](https://img.shields.io/github/v/release/kitschpatrol/github-action-homebrew-bump-cask?label=Release)](https://github.com/kitschpatrol/github-action-homebrew-bump-cask/releases/latest)

<!-- /badges -->

<!-- short-description -->

**GitHub Action to bump Homebrew casks on new releases.**

<!-- /short-description -->

## Overview

An action that wraps [`brew bump-cask-pr`](https://docs.brew.sh/Manpage#bump-cask-pr-options-cask) to ease the process of updating the cask on new project releases. It can also run on a schedule, using [`brew livecheck`](https://docs.brew.sh/Brew-Livecheck) to find and bump outdated casks.

Runs on Ubuntu and macOS runners.

This is a fork of [eugenesvk/action-homebrew-bump-cask](https://github.com/eugenesvk/action-homebrew-bump-cask) by [Evgeny](https://github.com/eugenesvk), which builds on [macauley/action-homebrew-bump-cask](https://github.com/macauley/action-homebrew-bump-cask) by [Eric Macauley](https://github.com/macauley), adapted from [dawidd6/action-homebrew-bump-formula](https://github.com/dawidd6/action-homebrew-bump-formula) by [Dawid Dziurla](https://github.com/dawidd6) to work for casks rather than formulae.

## Fork changes

Changes from the original version this fork was based on:

- **One open pull request per cask**\
  If an open pull request already proposes the new version, the Action skips the cask instead of failing to push over its branch. Once a newer version's pull request is open, the Action closes the cask's older bump pull requests from the same author with a "Superseded by #N" comment, and deletes their branches. If the bump fails, the older pull requests stay open. With `dryrun`, nothing is closed.
- **Failure summary**\
  If any cask fails to bump, the Action still tries the rest, then fails with a list of the casks that didn't bump.
- **Homebrew 5 and later**\
  Restore compatibility with Homebrew 5.0 and later, including releases that removed the global `safe_system` helper.
- **No `brew style --fix`**\
  Skip `brew style --fix` in both modes to avoid RuboCop infinite loops on casks with custom URL methods.
- **Removed inputs**\
  Remove the `force` and `revision` inputs, which `brew bump-cask-pr` doesn't support.
- **Required `tap`**\
  Require the `tap` input. Without it, the Action tapped `homebrew/core`, which has no casks.
- **Development tooling**\
  Unit tests for pull request matching, and a CI dry run of the Action against [kitschpatrol/homebrew-tap](https://github.com/kitschpatrol/homebrew-tap). [Fork Tender](https://github.com/kitschpatrol/github-action-fork-tender) keeps the fork in sync with upstream. Releases get notes from `changelog.md`, and major version tags like `v4` follow the latest release.

## Getting started

To keep a tap's casks up to date, add a scheduled workflow to the tap repository's `.github/workflows` directory:

```yaml
name: Bump Homebrew Casks

on:
  schedule:
    - cron: '0 7 * * *'
  workflow_dispatch: {}

permissions: {}

concurrency: bump-casks

jobs:
  bump-casks:
    runs-on: macos-latest
    steps:
      - name: Trust tap
        run: brew trust USER/REPO

      - name: Bump casks
        uses: kitschpatrol/github-action-homebrew-bump-cask@v4
        with:
          token: ${{ secrets.TOKEN }}
          tap: USER/REPO
          livecheck: true
```

Since Homebrew 6.0.0, commands that load casks from a non-official tap fail until the tap is trusted, so the workflow trusts it first. See [Tap Trust](https://docs.brew.sh/Tap-Trust).

One should use the [Personal Access Token](https://github.com/settings/tokens/new?scopes=public_repo,workflow) for `token` input to this Action, not the default `GITHUB_TOKEN`, because `brew bump-cask-pr` creates a fork of the cask's tap repository (if needed) and then creates a pull request. The workflow's own `GITHUB_TOKEN` isn't used, so it needs no permissions.

The `concurrency` group stops a manual run from overlapping a scheduled one, which would push the same branch twice.

## Usage

> There are two ways to use this Action.

### Standard mode

Use if you want to simply bump the cask, when a new release happens.

Listen for new tags in workflow:

```yaml
on:
  release: # trigger when release got released (preferred)
    types: [released]
  # push:  # trigger on tag push
  #   tags:
  #     - '*'
```

The Action will extract all needed information by itself, you just need to specify the following step in your workflow:

```yaml
- name: Update Homebrew cask
  uses: kitschpatrol/github-action-homebrew-bump-cask@v4 # Or pin a commit SHA to avoid security issues, since tags can be changed
  with:
    token: ${{secrets.TOKEN}} # Required, custom personal GitHub access token with the 'public_repo' and 'workflow' scopes
    cask: CASK # Required, cask name
    tap: USER/REPO # Required, tap containing the cask
    user_name: name # Optional, will commit with this user name
    user_email: email@example.com # Optional, will commit with this user email
    org: ORG # Optional, will create tap repo fork in organization
    no_fork: false # Optional, use the origin repository instead of forking
    tag: ${{github.ref}} # Optional, will be determined automatically
    message: Text # Optional, will be added to the pull request description
    dryrun: false # Optional, print what would be done instead of pushing and opening pull requests
```

For a non-official tap, trust it in an earlier step, as in [Getting started](#getting-started).

### Livecheck mode

If `livecheck` input is set to `true`, the Action will run `brew livecheck` to check if any provided casks are outdated or if tap contains any outdated casks and then will run `brew bump-cask-pr` on each of those casks with proper arguments to bump them.

Might be a good idea to run this on schedule in your tap repo, so one gets automated PRs updating outdated casks.

If there are no outdated casks, the Action will just exit.

```yaml
- name: Update Homebrew cask
  uses: kitschpatrol/github-action-homebrew-bump-cask@v4 # Or pin a commit SHA to avoid security issues, since tags can be changed
  with:
    token: ${{secrets.TOKEN}} # Required, custom personal GitHub access token with only the 'public_repo' scope enabled
    cask: CASK-1, CASK-2, CASK-3, ... # Bump only these casks if outdated
    tap: USER/REPO # Required, bump all outdated casks in this tap
    user_name: name # Optional, will commit with this user name
    user_email: email@example.com # Optional, will commit with this user email
    org: ORG # Optional, will create tap repo fork in organization
    no_fork: false # Optional, use the origin repository instead of forking
    message: Text # Optional, will be added to the pull request description
    dryrun: false # Optional, print what would be done instead of pushing and opening pull requests
    livecheck: true # Need to set this input if want to use `brew livecheck`
```

If only `tap` input is provided, all casks in the given tap will be checked and bumped if needed.

## Examples

- <https://github.com/kitschpatrol/homebrew-tap/blob/main/.github/workflows/bump-casks.yml>
- <https://github.com/eugenesvk/homebrew-bump/blob/main/.github/workflows/bump_homebrew_cask.yml>

## Background

### Implementation notes

The `package.json` is included simply to track metadata and run scripts.

The Action runs `main.rb` with `brew ruby`. Pull request matching lives in `lib/bump_pull_requests.rb`. To run its tests:

```sh
brew install-bundler-gems --add-groups=formula_test
brew ruby test/bump_pull_requests_test.rb
```

### Known issues

- `livecheck` mode in Homebrew fails to get the latest version if target repo's versioning scheme changed (e.g., `0.1.0` from today will be sorted as an older version than some `20201023201011-abcdefg`)
- With `dryrun`, `brew bump-cask-pr` still forks the tap unless `no_fork` is set.

## Maintainers

[kitschpatrol](https://github.com/kitschpatrol)

## Acknowledgments

Thanks to [Dawid Dziurla](https://github.com/dawidd6) for the original [action-homebrew-bump-formula](https://github.com/dawidd6/action-homebrew-bump-formula), [Eric Macauley](https://github.com/macauley) for adapting it to casks in [action-homebrew-bump-cask](https://github.com/macauley/action-homebrew-bump-cask), and [Evgeny](https://github.com/eugenesvk) for the [fork](https://github.com/eugenesvk/action-homebrew-bump-cask) this one follows.

## License

[MIT](license.txt) © Dawid Dziurla (Original action)

[MIT](license.txt) © [Eric Mika](https://ericmika.com) (Fork changes)
