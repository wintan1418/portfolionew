module Admin
  # Open source pull requests synced from GitHub: hide or show each one on
  # the Work page, or sync now instead of waiting for the daily run.
  class ContributionsController < BaseController
    def index
      @contributions = Contribution.recent_first
    end

    def update
      contribution = Contribution.find(params[:id])
      contribution.update!(hidden: params.dig(:contribution, :hidden) == "1")
      redirect_to admin_contributions_path, notice: "#{contribution.repo} ##{contribution.number} is now #{contribution.hidden? ? 'hidden' : 'shown'}."
    end

    def sync
      ContributionsSyncJob.perform_later
      redirect_to admin_contributions_path, notice: "Syncing with GitHub. Refresh in a few seconds."
    end
  end
end
