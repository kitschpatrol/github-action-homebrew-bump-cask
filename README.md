<!-- badges({ githubRelease: true }) -->

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/license/mit)
[![GitHub Release](https://img.shields.io/github/v/release/kitschpatrol/github-action-homebrew-bump-cask?label=Release)](https://github.com/kitschpatrol/github-action-homebrew-bump-cask/releases/latest)

<!-- /badges -->

Fork of [macauley/action-homebrew-bump-cask/forks](https://github.com/macauley/action-homebrew-bump-cask/forks) merging some fixes from [other forks](https://github.com/macauley/action-homebrew-bump-cask/forks).

This fork keeps at most one open bump pull request per cask, in both modes:

- If an open pull request already proposes the new version, the Action skips the cask instead of failing to push over its branch.
- Once a newer version's pull request is open, the Action closes the cask's older bump pull requests from the same author with a "Superseded by #N" comment, and deletes their branches. If the bump fails, the older pull requests stay open. With `dryrun`, nothing is closed.

If any cask fails to bump, the Action still tries the rest, then fails with a list of the casks that didn't bump.

The `package.json` is included simply to track metadata and run scripts.

Original readme below:

---

# Homebrew bump cask GitHub Action

_This action was adapted from <https://github.com/dawidd6/action-homebrew-bump-formula> to work for casks rather than formula_

An action that wraps `brew bump-cask-pr` to ease the process of updating the cask on new project releases.

Runs on `ubuntu` and `macos`.

## Usage

One should use the [Personal Access Token](https://github.com/settings/tokens/new?scopes=public_repo,workflow) for `token` input to this Action, not the default `GITHUB_TOKEN`, because `brew bump-cask-pr` creates a fork of the cask's tap repository (if needed) and then creates a pull request.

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

The Action will extract all needed informations by itself, you just need to specify the following step in your workflow:

```yaml
- name: Update Homebrew cask
  uses: eugenesvk/action-homebrew-bump-cask@6b066272df85c164f0496877387ecc8d989a194f #3.8.6, commit to avoid security issues since tags can be changed
  with:
    token: ${{secrets.TOKEN}} # Required, custom personal GitHub access token with the 'public_repo' and 'workflow' scopes
    cask: CASK # Required  Cask name
    tap: USER/REPO # Optional, defaults to homebrew/core
    user_name: name # Optional, will commit with this user name
    user_email: email@example.com # Optional, will commit with this user email
    org: ORG # Optional, will create tap repo fork in organization
    no_fork: false # Optional, use the origin repository instead of forking
    tag: ${{github.ref}} # Optional, will be determined automatically
    revision: ${{github.sha}} # Optional, will be determined automatically
    force: false # Optional, if don't want to check for already open PRs
```

### Livecheck mode

If `livecheck` input is set to `true`, the Action will run `brew livecheck` to check if any provided casks are outdated or if tap contains any outdated casks and then will run `brew bump-cask-pr` on each of those casks with proper arguments to bump them.

Might be a good idea to run this on schedule in your tap repo, so one gets automated PRs updating outdated casks.

If there are no outdated casks, the Action will just exit.

```yaml
- name: Update Homebrew cask
  uses: eugenesvk/action-homebrew-bump-cask@6b066272df85c164f0496877387ecc8d989a194f #3.8.6, commit to avoid security issues since tags can be changed
  with:
    token: ${{secrets.TOKEN}} # Required, custom personal GitHub access token with only the 'public_repo' scope enabled
    cask: CASK-1, CASK-2, CASK-3, ... # Bump only these casks if outdated
    tap: USER/REPO # Bump all outdated casks in this tap
    user_name: name # Optional, will commit with this user name
    user_email: email@example.com # Optional, will commit with this user email
    org: ORG # Optional, will create tap repo fork in organization
    force: false # Optional, if don't want to check for already open PRs
    livecheck: true # Need to set this input if want to use `brew livecheck`
```

If only `tap` input is provided, all casks in given tap will be checked and bumped if needed.

## Examples

<https://github.com/eugenesvk/homebrew-bump/blob/main/.github/workflows/bump_homebrew_cask.yml>

## Known issues

- `livecheck` mode in Homebrew fails to get the latest version if target repo's versioning scheme changed (e.g., `0.1.0` from today will be sorted as an older version than some `20201023201011-abcdefg` )
