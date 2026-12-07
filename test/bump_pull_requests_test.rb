# frozen_string_literal: true

# Run with `brew ruby test/bump_pull_requests_test.rb`

require "minitest/autorun"
require_relative "../lib/bump_pull_requests"

REPO = "kitschpatrol/homebrew-tap"
HEX_MIRROR_VERSION = "3.6.1,569fc3d07e963dbd3035a42237725d466b12e03a6769ba0955c325924db41998"

def pull_request(number, title, branch, author: "kitschpatrol")
  {
    "number" => number,
    "title" => title,
    "html_url" => "https://github.com/#{REPO}/pull/#{number}",
    "head" => {
      "ref" => branch,
      "repo" => {
        "full_name" => "#{author}/homebrew-tap",
      },
    },
    "user" => {
      "login" => author,
    },
  }
end

# Stands in for the GitHub API: returns each listing in turn and records closes.
class FakeGitHub
  attr_reader :closed

  def initialize(*listings)
    @listings = listings
    @closed = []
  end

  def open_pull_requests(repo)
    raise ArgumentError, "unexpected repo #{repo}" unless repo == REPO
    raise "listed open pull requests more often than expected" if @listings.empty?

    @listings.shift
  end

  def close_superseded(_repo, pull_request, replacement)
    @closed << [pull_request["number"], replacement["number"]]
  end

  def listings_left
    @listings.length
  end
end

class BranchNameTest < Minitest::Test
  def test_plain_version
    assert_equal "bump-nurb-1.24.1", BumpPullRequests.branch_name("nurb", "1.24.1")
  end

  def test_comma_version_keeps_the_part_after_the_comma
    assert_equal "bump-marked-quick-look-1.0.32-57",
                 BumpPullRequests.branch_name("marked-quick-look", "1.0.32,57")
  end

  def test_colon_version
    assert_equal "bump-example-1.0-2", BumpPullRequests.branch_name("example", "1.0:2")
  end

  def test_matches_hex_mirror_pull_request_211
    assert_equal "bump-hex-mirror-3.6.1-569fc3d07e963dbd3035a42237725d466b12e03a6769ba0955c325924db41998",
                 BumpPullRequests.branch_name("hex-mirror", HEX_MIRROR_VERSION)
  end
end

class ForCaskTest < Minitest::Test
  def test_selects_only_the_casks_bump_pull_requests
    nurb = pull_request(210, "nurb 1.18.1", "bump-nurb-1.18.1")
    others = [
      pull_request(300, "nurb-cli 2.0.0", "bump-nurb-cli-2.0.0"),
      pull_request(301, "Update dependencies.", "update-dependencies"),
      pull_request(302, "nurb: fix caveats", "bump-nurb-caveats"),
    ]

    assert_equal [nurb], BumpPullRequests.for_cask([*others, nurb], "nurb")
  end

  def test_shorter_token_does_not_match_longer_one
    hex_mirror =
      pull_request(
        211,
        "hex-mirror 3.6.1",
        BumpPullRequests.branch_name("hex-mirror", HEX_MIRROR_VERSION),
      )

    assert_empty BumpPullRequests.for_cask([hex_mirror], "hex")
  end

  def test_no_pull_requests
    assert_empty BumpPullRequests.for_cask([], "nurb")
  end
end

class BumpTest < Minitest::Test
  def bump(github, token, version, dry_run: false, &block)
    BumpPullRequests.bump(github:, repo: REPO, token:, version:, dry_run:, &(block || proc {}))
  end

  def test_skips_when_comma_version_already_has_an_open_pull_request
    # Pull request 209 is titled with the short version, the branch with the full one
    open = pull_request(209, "marked-quick-look 1.0.32", "bump-marked-quick-look-1.0.32-57")
    github = FakeGitHub.new([open])
    bumped = false

    assert_output(%r{Skipping marked-quick-look 1\.0\.32,57.*pull/209}) do
      bump(github, "marked-quick-look", "1.0.32,57") { bumped = true }
    end
    refute bumped
    assert_empty github.closed
  end

  def test_bumps_when_no_pull_request_is_open
    github = FakeGitHub.new([])
    bumped = false

    bump(github, "nurb", "1.24.1") { bumped = true }

    assert bumped
    assert_empty github.closed
    assert_equal 0, github.listings_left
  end

  def test_closes_older_pull_requests_once_the_new_one_is_open
    older = [
      pull_request(210, "nurb 1.18.1", "bump-nurb-1.18.1"),
      pull_request(212, "nurb 1.22.0", "bump-nurb-1.22.0"),
    ]
    replacement = pull_request(213, "nurb 1.24.1", "bump-nurb-1.24.1")
    github = FakeGitHub.new(older, [*older, replacement])

    bump(github, "nurb", "1.24.1")

    assert_equal [[210, 213], [212, 213]], github.closed
  end

  def test_leaves_other_authors_pull_requests_open
    mine = pull_request(210, "nurb 1.18.1", "bump-nurb-1.18.1")
    theirs = pull_request(400, "nurb 1.20.0", "bump-nurb-1.20.0", author: "someone-else")
    replacement = pull_request(213, "nurb 1.24.1", "bump-nurb-1.24.1")
    github = FakeGitHub.new([mine, theirs], [mine, theirs, replacement])

    bump(github, "nurb", "1.24.1")

    assert_equal [[210, 213]], github.closed
  end

  def test_leaves_other_casks_pull_requests_open
    other_cask = pull_request(300, "nurb-cli 2.0.0", "bump-nurb-cli-2.0.0")
    older = pull_request(210, "nurb 1.18.1", "bump-nurb-1.18.1")
    replacement = pull_request(213, "nurb 1.24.1", "bump-nurb-1.24.1")
    github = FakeGitHub.new([other_cask, older], [other_cask, older, replacement])

    bump(github, "nurb", "1.24.1")

    assert_equal [[210, 213]], github.closed
  end

  def test_failed_bump_leaves_older_pull_requests_open
    github = FakeGitHub.new([pull_request(210, "nurb 1.18.1", "bump-nurb-1.18.1")])

    assert_raises(RuntimeError) { bump(github, "nurb", "1.24.1") { raise "Download failed" } }
    assert_empty github.closed
  end

  def test_dry_run_leaves_older_pull_requests_open
    github = FakeGitHub.new([pull_request(210, "nurb 1.18.1", "bump-nurb-1.18.1")])
    bumped = false

    assert_output(%r{Dry run, so leaving older pull requests open: .*pull/210}) do
      bump(github, "nurb", "1.24.1", dry_run: true) { bumped = true }
    end
    assert bumped
    assert_empty github.closed
    assert_equal 0, github.listings_left
  end

  def test_leaves_older_pull_requests_open_when_new_one_is_not_found
    older = [pull_request(210, "nurb 1.18.1", "bump-nurb-1.18.1")]
    github = FakeGitHub.new(older, older)

    assert_output(nil, %r{Could not find the new pull request on bump-nurb-1\.24\.1.*pull/210}) do
      bump(github, "nurb", "1.24.1")
    end
    assert_empty github.closed
  end
end
