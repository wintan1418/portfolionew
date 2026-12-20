require "test_helper"
require "minitest/mock"

class ContributionsTest < ActionDispatch::IntegrationTest
  HEADERS = { "Sec-CH-UA" => '"Chromium";v="131"' }.freeze

  # Stands in for GitHub: the pulls the search API would return, and stars per repo.
  class FakeGithub
    def initialize(pulls, stars) = (@pulls, @stars = pulls, stars)
    def fetch = @pulls
    def stars(repo) = @stars.fetch(repo, 0)
  end

  def pull(repo, number, state, merged_at: nil)
    { repo: repo, number: number, title: "Fix #{number} [ci skip]", url: "https://github.com/#{repo}/pull/#{number}",
      state: state, opened_at: 3.days.ago, merged_at: merged_at }
  end

  def sync_with(pulls, stars = {})
    Profile.instance.update!(github_url: "https://github.com/wintan1418")
    fake = FakeGithub.new(pulls, stars)
    GithubContributionsService.stub(:new, fake) { ContributionsSyncJob.perform_now }
  end

  test "sync keeps merged and open PRs, drops closed and client ones, hides small repos" do
    sync_with([
      pull("rails/rails", 1, "merged", merged_at: 1.day.ago),
      pull("rails/rails", 2, "open"),
      pull("rails/rails", 3, "closed"),
      pull("unigrip-inc/Unigrip-website", 4, "merged", merged_at: 1.day.ago),
      pull("someone/coursework", 5, "merged", merged_at: 1.day.ago)
    ], { "rails/rails" => 50_000, "someone/coursework" => 2 })

    assert_equal [ [ "rails/rails", 1 ], [ "rails/rails", 2 ], [ "someone/coursework", 5 ] ],
                 Contribution.order(:repo, :number).pluck(:repo, :number)
    assert Contribution.find_by(number: 5).hidden?
    assert_not Contribution.find_by(number: 1).hidden?
  end

  test "a later sync updates state, keeps the admin's choice and removes PRs closed since" do
    sync_with([ pull("rails/rails", 1, "open"), pull("rails/rails", 2, "open") ], { "rails/rails" => 50_000 })
    Contribution.find_by(number: 1).update!(hidden: true)

    sync_with([ pull("rails/rails", 1, "merged", merged_at: 1.hour.ago), pull("rails/rails", 2, "closed") ])

    assert_equal [ 1 ], Contribution.pluck(:number)
    assert Contribution.first.merged?
    assert Contribution.first.hidden?, "the admin hid it; a sync must not show it again"
  end

  test "a failed GitHub call leaves the list alone" do
    Contribution.create!(repo: "rails/rails", number: 9, title: "Kept", url: "https://github.com/rails/rails/pull/9", state: "merged")
    sync_with(nil)
    assert_equal 1, Contribution.count
  end

  test "the Work page lists visible contributions by project, without hidden ones" do
    Contribution.create!(repo: "rails/rails", number: 1, title: "Fix the docs [ci skip]", url: "https://github.com/rails/rails/pull/1", state: "merged", merged_at: 1.day.ago)
    Contribution.create!(repo: "rails/solid_queue", number: 2, title: "Retry jobs", url: "https://github.com/rails/solid_queue/pull/2", state: "open", opened_at: 1.day.ago)
    Contribution.create!(repo: "someone/coursework", number: 3, title: "Homework", url: "https://github.com/someone/coursework/pull/3", state: "merged", hidden: true)

    get projects_url, headers: HEADERS

    assert_response :success
    assert_select "#open-source h2", "Contributions upstream"
    assert_select "#open-source h3", count: 2
    assert_select "#open-source a[href='https://github.com/rails/rails/pull/1']", text: /Fix the docs/
    assert_select "#open-source", text: /ci skip/, count: 0
    assert_select "#open-source .oss-pill-merged", count: 1
    assert_select "#open-source .oss-pill-open", count: 1
    assert_no_match "Homework", response.body
  end

  test "the best-known project comes first, whatever its merge count" do
    sync_with([
      pull("small/lib", 1, "merged", merged_at: 1.day.ago), pull("small/lib", 2, "merged", merged_at: 1.day.ago),
      pull("rails/rails", 3, "open")
    ], { "small/lib" => 900, "rails/rails" => 56_000 })

    assert_equal [ "rails/rails", "small/lib" ], Contribution.by_project.map(&:first)
  end

  test "the Open source filter shows the PRs and marks its chip; other filters don't" do
    Contribution.create!(repo: "rails/rails", number: 1, title: "Fix", url: "https://github.com/rails/rails/pull/1", state: "merged")
    Project.update_all(project_type: "open_source")

    get projects_url(type: "open_source"), headers: HEADERS
    assert_select "#projects #open-source"
    assert_select "#projects a.chip-active", "Open source"

    get projects_url(type: "client"), headers: HEADERS
    assert_select "#open-source", count: 0
    assert_select "#projects a.chip-active", count: 0
  end

  test "the Work page has no empty section before anything is synced" do
    get projects_url, headers: HEADERS
    assert_select "#open-source", count: 0
  end

  test "the admin can hide a contribution and start a sync" do
    contribution = Contribution.create!(repo: "rails/rails", number: 1, title: "Fix", url: "https://github.com/rails/rails/pull/1", state: "merged")
    post session_url, params: { email_address: "admin@test.com", password: "password" }

    get admin_contributions_url
    assert_response :success
    patch admin_contribution_url(contribution), params: { contribution: { hidden: "1" } }
    assert contribution.reload.hidden?

    assert_enqueued_with(job: ContributionsSyncJob) { post sync_admin_contributions_url }
  end
end
