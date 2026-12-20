# Keeps Contribution in step with the pull requests Juwon has opened on
# other people's public projects. Merged and open PRs are kept (the admin's
# "hidden" choice survives each sync); PRs closed without merging, and PRs
# on client organisations' repos, are removed.
class ContributionsSyncJob < ApplicationJob
  queue_as :default

  # Client organisations: their repos are client work, not open source.
  EXCLUDED_OWNERS = %w[unigrip-inc].freeze
  # Repos with fewer stars than this start hidden; the admin can show them.
  NOTABLE_STARS = 50

  def perform
    username = Profile.instance&.github_username
    return Rails.logger.warn("[ContributionsSyncJob] No GitHub URL in the profile") if username.blank?

    github = GithubContributionsService.new(username)
    pulls = github.fetch
    return if pulls.nil?

    keep = pulls.select { |pr| pr[:state].in?(Contribution::STATES) && !pr[:repo].split("/").first.in?(EXCLUDED_OWNERS) }
    stars = keep.map { |pr| pr[:repo] }.uniq.index_with { |repo| github.stars(repo) }
    keep.each do |pr|
      contribution = Contribution.find_or_initialize_by(repo: pr[:repo], number: pr[:number])
      repo_stars = stars[pr[:repo]] || contribution.repo_stars
      contribution.hidden = repo_stars < NOTABLE_STARS if contribution.new_record?
      contribution.update!(pr.slice(:title, :url, :state, :opened_at, :merged_at).merge(repo_stars: repo_stars))
    end

    kept = keep.map { |pr| [ pr[:repo], pr[:number] ] }.to_set
    Contribution.find_each { |c| c.destroy unless kept.include?([ c.repo, c.number ]) }
  end
end
