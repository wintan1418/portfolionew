# A pull request Juwon opened on someone else's public project (Rails,
# Solid Queue, Turbo...). ContributionsSyncJob keeps the list in step with
# GitHub; the admin can hide any entry.
class Contribution < ApplicationRecord
  STATES = %w[merged open].freeze

  validates :repo, :number, :title, :url, presence: true
  validates :state, inclusion: { in: STATES }
  validates :number, uniqueness: { scope: :repo }

  scope :visible, -> { where(hidden: false) }
  scope :merged, -> { where(state: "merged") }
  scope :in_review, -> { where(state: "open") }
  scope :recent_first, -> { order(Arel.sql("COALESCE(merged_at, opened_at) DESC NULLS LAST")) }

  def merged? = state == "merged"

  # "rails/solid_queue" -> "solid_queue"
  def project_name = repo.split("/").last

  def date = merged_at || opened_at

  # Visible contributions grouped by repo: the best-known project (most
  # GitHub stars) first, then the one with most merges.
  def self.by_project
    visible.recent_first.group_by(&:repo).sort_by { |repo, prs| [ -prs.first.repo_stars, -prs.count(&:merged?), repo ] }
  end
end
