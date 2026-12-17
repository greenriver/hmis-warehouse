###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module WarehouseReports
  class ExpiringConsentController < ApplicationController
    include WarehouseReportAuthorization

    def index
      @report = GrdaWarehouse::WarehouseReports::ExpiringConsent.new
      @clients = client_source.where(id: @report.client_ids).index_by(&:id)
      current_user.policy_context.preload_client_dependencies(@clients.keys)
      @users = related_users(@clients.keys)
    end

    # These exist in a different database, so we'll need to fetch them separately
    # @return [Hash{Integer => Array<User>}] active, non-confidential related users by client id
    private def related_users(client_ids)
      links = GrdaWarehouse::UserClient.non_confidential.active.where(client_id: client_ids).pluck(:client_id, :user_id)
      users = User.where(id: links.map(&:last).uniq).index_by(&:id)
      links.group_by(&:first).transform_values { |pairs| pairs.filter_map { |_, user_id| users[user_id] } }
    end

    private def client_source
      GrdaWarehouse::Hud::Client.destination
    end
  end
end
