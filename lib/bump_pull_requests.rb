# frozen_string_literal: true

# Keeps at most one open `brew bump-cask-pr` pull request per cask: a version
# that already has an open pull request is skipped, and once a newer version's
# pull request is open, the older ones are closed.
module BumpPullRequests
  module_function

  # The branch `brew bump-cask-pr --version` pushes, mirroring `branch_name` in
  # Homebrew's `dev-cmd/bump-cask-pr.rb`. Unlike the pull request title, it
  # keeps the whole version, including anything after a comma.
  #
  # @param token [String] cask token, e.g. `marked-quick-look`
  # @param version [#to_s] new version, e.g. `1.0.32,57`
  # @return [String] e.g. `bump-marked-quick-look-1.0.32-57`
  def branch_name(token, version)
    "bump-#{token}-#{version.to_s.tr(",:", "-")}"
  end

  # Selects a cask's bump pull requests. `brew bump-cask-pr` titles them
  # `<token> <version>`, so checking the title as well as the branch keeps
  # `nurb` from matching `nurb-cli`.
  #
  # @param pull_requests [Array<Hash>] GitHub REST pull request objects
  # @param token [String] cask token
  # @return [Array<Hash>]
  def for_cask(pull_requests, token)
    pull_requests.select do |pull_request|
      pull_request.dig("head", "ref").to_s.start_with?("bump-#{token}-") &&
        pull_request["title"].to_s.start_with?("#{token} ")
    end
  end

  # Bumps a cask unless an open pull request already proposes the version.
  # Once the new pull request is open, closes the cask's older bump pull
  # requests from the same author. If the bump fails, they stay open.
  #
  # @param github [#open_pull_requests, #close_superseded] GitHub API access
  # @param repo [String] the tap's repository, e.g. `kitschpatrol/homebrew-tap`
  # @param token [String] cask token
  # @param version [#to_s] new version
  # @param dry_run [Boolean] leave older pull requests open
  # @yield runs `brew bump-cask-pr`
  # @return [void]
  def bump(github:, repo:, token:, version:, dry_run:)
    branch = branch_name(token, version)
    previous = for_cask(github.open_pull_requests(repo), token)

    existing = previous.find { |pull_request| pull_request.dig("head", "ref") == branch }
    if existing
      puts "Skipping #{token} #{version}, pull request already open: #{existing["html_url"]}"
      return
    end

    yield
    return if previous.empty?

    if dry_run
      puts "Dry run, so leaving older pull requests open: #{urls(previous)}"
      return
    end

    replacement =
      for_cask(github.open_pull_requests(repo), token).find do |pull_request|
        pull_request.dig("head", "ref") == branch
      end
    if replacement.nil?
      warn "Could not find the new pull request on #{branch}, so leaving older ones open: #{urls(previous)}"
      return
    end

    author = replacement.dig("user", "login")
    previous
      .select { |pull_request| pull_request.dig("user", "login") == author }
      .each { |pull_request| github.close_superseded(repo, pull_request, replacement) }
  end

  # @param pull_requests [Array<Hash>]
  # @return [String] the pull requests' URLs, space-separated
  def urls(pull_requests)
    pull_requests.map { |pull_request| pull_request["html_url"] }.join(" ")
  end
end
