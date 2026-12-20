# Pull requests a GitHub user opened on public repos they don't own, from
# the search API (no token needed: one call per 100 results).
class GithubContributionsService
  GITHUB_API_URL = "https://api.github.com".freeze
  MAX_PAGES = 5

  def initialize(username)
    @username = username
  end

  # [{ repo:, number:, title:, url:, state: "merged" | "open" | "closed", opened_at:, merged_at: }]
  # nil when GitHub can't be reached, so a failed sync never empties the list.
  def fetch
    items = []
    (1..MAX_PAGES).each do |page|
      response = connection.get("search/issues", q: "is:pr is:public author:#{@username} -user:#{@username}", per_page: 100, page: page)
      unless response.success?
        Rails.logger.error("[GithubContributionsService] Search failed for #{@username}: #{response.status}")
        return nil
      end

      batch = response.body[:items].to_a
      items.concat(batch.map { |item| parse(item) })
      break if batch.size < 100
    end
    items
  rescue Faraday::Error => e
    Rails.logger.error("[GithubContributionsService] Request error for #{@username}: #{e.message}")
    nil
  end

  # Stars on a repo ("rails/rails"), or nil if GitHub can't say.
  def stars(repo)
    response = connection.get("repos/#{repo}")
    response.success? ? response.body[:stargazers_count].to_i : nil
  rescue Faraday::Error
    nil
  end

  private

  def parse(item)
    merged_at = item.dig(:pull_request, :merged_at)
    {
      repo: item[:repository_url].to_s.delete_prefix("#{GITHUB_API_URL}/repos/"),
      number: item[:number],
      title: item[:title],
      url: item[:html_url],
      state: merged_at ? "merged" : item[:state],
      opened_at: item[:created_at],
      merged_at: merged_at
    }
  end

  def connection
    @connection ||= Faraday.new(url: GITHUB_API_URL) do |f|
      f.response :json, parser_options: { symbolize_names: true }
      f.headers["Accept"] = "application/vnd.github+json"
      f.headers["User-Agent"] = "RailsPortfolioApp"
      f.adapter Faraday.default_adapter
    end
  end
end
