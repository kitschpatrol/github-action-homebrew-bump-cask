# frozen_string_literal: true

require 'cask'
require 'system_command'
require 'utils/github'
require_relative 'lib/bump_pull_requests'

class Object
  def false?
    nil?
  end
end

class String
  def false?
    empty? || strip == 'false'
  end
end

module Homebrew
  extend Utils::Output::Mixin
  module_function

  def print_command(*cmd)
    puts "[command]#{cmd.join(' ').gsub("\n", ' ')}"
  end

  def brew(*args)
    print_command ENV["HOMEBREW_BREW_FILE"], *args
    SystemCommand.safe_system ENV["HOMEBREW_BREW_FILE"], *args
  end

  def git(*args)
    print_command ENV["HOMEBREW_GIT"], *args
    SystemCommand.safe_system ENV["HOMEBREW_GIT"], *args
  end

  def read_brew(*args)
    print_command ENV["HOMEBREW_BREW_FILE"], *args
    output = `#{ENV["HOMEBREW_BREW_FILE"]} #{args.join(' ')}`.chomp
    puts "[status]#{$CHILD_STATUS.exitstatus}"
    puts "[output]#{output}"
    # TODO
    # brew livecheck returning 1 in CI despite returning 0 locally?
    # odie output if $CHILD_STATUS.exitstatus != 0
    output
  end

  # Lists a repository's open pull requests, for BumpPullRequests.
  #
  # @param repo [String] e.g. `kitschpatrol/homebrew-tap`
  # @return [Array<Hash>] GitHub REST pull request objects
  def open_pull_requests(repo)
    pull_requests = []
    GitHub::API.paginate_rest("#{GitHub::API_URL}/repos/#{repo}/pulls", additional_query_params: 'state=open') do |page|
      pull_requests.concat(page)
    end
    pull_requests
  end

  # Closes a bump pull request that a newer one supersedes, then deletes its
  # branch, for BumpPullRequests. Failures only warn, since the newer pull
  # request is already open.
  #
  # @param repo [String] repository the pull request is in
  # @param pull_request [Hash] GitHub REST pull request object to close
  # @param replacement [Hash] GitHub REST pull request object that supersedes it
  # @return [void]
  def close_superseded(repo, pull_request, replacement)
    GitHub.create_issue_comment(repo, pull_request['number'], "Superseded by ##{replacement['number']}.")
    GitHub::API.open_rest("#{GitHub::API_URL}/repos/#{repo}/pulls/#{pull_request['number']}",
                          data: { state: 'closed' }, request_method: :PATCH)
    puts "Closed superseded pull request #{pull_request['html_url']}"
    delete_branch(pull_request)
  rescue GitHub::API::Error => e
    opoo "Could not close superseded pull request #{pull_request['html_url']}: #{e.message}"
  end

  # Deletes a pull request's head branch. Failures only warn.
  #
  # @param pull_request [Hash] GitHub REST pull request object
  # @return [void]
  def delete_branch(pull_request)
    head_repo = pull_request.dig('head', 'repo', 'full_name')
    branch = pull_request.dig('head', 'ref')
    return if head_repo.nil? # The fork it came from was deleted

    # `open_rest` only sends `request_method` along with a request body, so send an empty one
    GitHub::API.open_rest("#{GitHub::API_URL}/repos/#{head_repo}/git/refs/heads/#{branch}",
                          data: {}, request_method: :DELETE)
    puts "Deleted branch #{head_repo}:#{branch}"
  rescue GitHub::API::Error => e
    opoo "Could not delete branch #{head_repo}:#{branch}: #{e.message}"
  end

  # Get inputs
  message   	= ENV['HOMEBREW_BUMP_MESSAGE']  	#
  user_name 	= ENV['HOMEBREW_GIT_NAME']      	#
  user_email	= ENV['HOMEBREW_GIT_EMAIL']     	#
  org       	= ENV['HOMEBREW_BUMP_ORG']      	# 'orgName'
  no_fork   	= ENV['HOMEBREW_BUMP_NO_FORK']  	#
  tap_path  	= ENV['HOMEBREW_BUMP_TAP']      	# 'userName/tapName'
  cask_name 	= ENV['HOMEBREW_BUMP_CASK']     	# 'caskName'
  tag_path  	= ENV['HOMEBREW_BUMP_TAG']      	# 'refs/tags/v1.2.3'
  livecheck 	= ENV['HOMEBREW_BUMP_LIVECHECK']	#
  dryrun    	= ENV['HOMEBREW_BUMP_DRYRUN']   	#

  # Check inputs
  if livecheck.false?
    odie "Need 'cask' input specified" if cask_name.blank?
    odie "Need 'tag' input specified"  if tag_path .blank?
  end

  # Avoid using the GitHub API whenever possible.
  # This helps users who use application tokens instead of personal access tokens.
  # Application tokens don't work with GitHub API's `/user` endpoit.
  if user_name.blank? && user_email.blank?
    # Get user details
    user      	= GitHub::API.open_rest "#{GitHub::API_URL}/user"
    user_id   	= user['id']
    user_login	= user['login']
    user_name 	= user['name'] || user['login'] if user_name.blank?
    user_email	= user['email'] || (
      # https://help.github.com/en/github/setting-up-and-managing-your-github-user-account/setting-your-commit-email-address
      user_created_at	= Date.parse user['created_at']
      plus_after_date	= Date.parse '2017-07-18'
      need_plus_email	= (user_created_at - plus_after_date).positive?
      user_email     	= "#{user_login}@users.noreply.github.com"
      user_email     	= "#{user_id}+#{user_email}" if need_plus_email
      user_email
    ) if user_email.blank?
  end

  # Tell git who you are
  git 'config', '--global', 'user.name' , user_name
  git 'config', '--global', 'user.email', user_email

  if tap_path.blank?
    brew 'tap', 'homebrew/core', '--force'
  else # Tap the requested tap if applicable
    brew 'tap', tap_path
  end

  # Append additional PR message
  message = if message.blank?
              ''
            else
              message + "\n\n"
            end
  message += '[`action-homebrew-bump-cask`](https://github.com/eugenesvk/action-homebrew-bump-cask)'

  # Work out which casks to bump, and to which version
  bumps = []
  if livecheck.false?
    # Change cask name to full name: 'caskName' → 'userName/tapName/caskName'
    cask_full_name = tap_path.blank? ? cask_name : "#{tap_path}/#{cask_name}"
    cask           = Cask::CaskLoader.load(cask_full_name)
    tag            = tag_path.delete_prefix 'refs/tags/' # 'refs/tags/v1.2.3' → 'v1.2.3'
    version        = Version.parse tag

    bumps << [cask, version.to_s] unless version == cask.version
  else
    # Support multiple casks in input and change to full names if tap
    cask_full_name = cask_name
    unless cask_name.blank?
      cask_full_name	= cask_full_name.split(/[ ,\n]/).reject(&:blank?)
      cask_full_name	= cask_full_name.map { |f| tap_path + '/' + f } unless tap_path.blank?
    end

    # Get livecheck info
    json = read_brew \
      'livecheck',
      '--cask',
      # '--quiet', # don't suppress error output in logs
      '--newer-only',
      '--full-name',
      '--json',
      *("--tap=#{tap_path}" if !tap_path.blank? && cask_full_name.blank?),
      *(cask_full_name      unless                 cask_full_name.blank?)

    JSON.parse(json).each do |info|
      next unless info['version'] # livecheck couldn't check this cask

      bumps << [Cask::CaskLoader.load(info['cask']), info['version']['latest']]
    end
  end

  # Bump each cask, carrying on past failures so one broken cask doesn't block the rest
  failed = []
  bumps.each do |cask, version|
    puts "Processing cask: #{cask.full_name}, version: #{version}"

    BumpPullRequests.bump(github: self, repo: cask.tap.remote_repository, token: cask.token, version:,
                          dry_run: !dryrun.false?) do
      brew 'bump-cask-pr',
        '--no-audit',                             # Don't run brew audit before opening the PR
        '--no-browse',                            # Print the pull request URL instead of opening in a browser
        '--no-style',                             # Don't run brew style --fix (avoids RuboCop infinite loops)
        "--message=#{message}",
        "--version=#{version}",                   # Specify the new version for the cask
        *("--fork-org=#{org}" unless org.blank?), # Use the specified GitHub organization for forking
        *('--no-fork' unless no_fork.false?),
        *('--dry-run' unless dryrun.false?),      # Print what would be done rather than doing it
        cask.full_name
    end
  rescue ErrorDuringExecution, GitHub::API::Error => e
    puts "Error bumping #{cask.full_name}: #{e.message}"
    failed << cask.full_name
  end

  odie "Could not bump #{failed.join(', ')}, see the errors above" unless failed.empty?
end
