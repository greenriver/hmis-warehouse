###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module UserPermissions
  extend ActiveSupport::Concern
  include ArelHelper

  included do
    # Some permissions are not simple booleans on the role
    # this provides a means of exposing those at the view level
    # for everything listed here there should also be a method below
    def self.additional_permissions
      [
        :can_see_admin_menu,
        :can_see_raw_hmis_data,
        :can_receive_secure_files,
        :can_assign_or_view_users_to_clients,
        :can_view_or_search_clients,
        :can_view_or_search_clients_or_window, # TODO: START_ACL remove after ACL migration is complete
        :can_access_some_client_search,
        :window_file_access,
        :can_access_vspdat_list,
        :can_create_or_modify_vspdat,
        :can_access_ce_assessment_list,
        :can_create_or_modify_ce_assessment,
        :can_access_youth_intake_list,
        :can_edit_some_youth_intakes,
        :can_edit_window_client_notes_or_own_window_client_notes,
        :can_view_any_reports,
        :can_view_user_audit_report,
        :can_view_imports_projects_or_organizations,
        :can_view_some_secure_files,
        :can_access_some_version_of_clients,
        :can_view_some_client_dashboard,
        :has_some_edit_access_to_youth_intakes,
        :can_manage_an_agency,
        :can_view_hud_reports,
        :can_access_some_cohorts,
        :can_access_cohort_index,
        :can_edit_some_cohorts,
        :can_update_some_cohort_data,
        :can_access_window_search, # TODO: START_ACL remove after ACL migration is complete
        :can_manage_some_ad_hoc_ds,
        :can_edit_some_project_groups,
      ].freeze
    end

    scope :can_receive_secure_files, -> {
      can_view_assigned_secure_uploads.or(can_view_all_secure_uploads)
    }

    def can_see_admin_menu
      can_edit_users? || can_edit_translations? || can_manage_config?
    end

    # You must have permission to upload, and access to at least one Data Source
    def can_see_raw_hmis_data
      @can_see_raw_hmis_data ||= can_upload_hud_zips? && GrdaWarehouse::DataSource.editable_by(self).exists?
    end

    def can_receive_secure_files
      can_view_assigned_secure_uploads? || can_view_all_secure_uploads?
    end

    def can_assign_or_view_users_to_clients
      can_assign_users_to_clients? || can_view_client_user_assignments?
    end

    def can_view_or_search_clients
      can_access_some_version_of_clients? || can_access_some_client_search?
    end

    # TODO: START_ACL remove after ACL migration is complete
    def can_view_or_search_clients_or_window
      can_view_clients? || can_search_window?
    end
    # END_ACL

    # TODO: START_ACL remove after ACL migration is complete
    def can_access_window_search
      can_search_window? && ! (can_use_strict_search? || can_search_own_clients?)
    end
    # END_ACL

    def can_access_some_client_search
      if using_acls?
        can_search_own_clients? || can_search_clients_with_roi?
      else
        can_search_window? || can_use_strict_search? || can_search_own_clients?
      end
    end

    # True when client search needs no filtering for this user.
    # Users on access controls are always limited by them, whatever their roles grant.
    # This is a performance optimization for role-based users with access to all clients.
    def legacy_can_search_across_all_clients?
      # TODO: START_ACL cleanup after ACL migration is complete
      !using_acls? && (can_search_all_clients? || system_user?)
      # END_ACL
    end

    def window_file_access
      can_see_own_file_uploads? || can_manage_window_client_files? || can_generate_homeless_verification_pdfs?
    end

    def can_access_vspdat_list
      GrdaWarehouse::Vispdat::Base.any_visible_by?(self)
    end

    def can_create_or_modify_vspdat
      GrdaWarehouse::Vispdat::Base.any_modifiable_by(self)
    end

    def can_access_ce_assessment_list
      GrdaWarehouse::CoordinatedEntryAssessment::Base.any_visible_by?(self)
    end

    def can_create_or_modify_ce_assessment
      GrdaWarehouse::CoordinatedEntryAssessment::Base.any_modifiable_by(self)
    end

    def can_access_youth_intake_list
      GrdaWarehouse::YouthIntake::Base.any_visible_by?(self)
    end

    def can_edit_some_youth_intakes
      GrdaWarehouse::YouthIntake::Base.any_modifiable_by?(self)
    end

    def can_edit_window_client_notes_or_own_window_client_notes
      can_edit_window_client_notes? || can_see_own_window_client_notes? || can_edit_client_notes? || can_view_all_window_notes?
    end

    def can_view_any_reports
      can_view_all_reports? || can_view_assigned_reports? || can_view_hud_reports?
    end

    def can_view_user_audit_report
      can_manage_agency? || can_manage_all_agencies?
    end

    def can_manage_an_agency
      can_manage_agency? || can_manage_all_agencies?
    end

    def can_view_imports_projects_or_organizations
      can_view_imports? || can_view_projects? || can_view_organizations?
    end

    def can_view_some_secure_files
      can_view_all_secure_uploads? || can_view_assigned_secure_uploads?
    end

    def can_view_hud_reports
      # Once every install has run GrdaWarehouse::Tasks::GrantAllHudReports, collapse
      # this to `can_view_all_hud_reports?`. Callers (can_view_any_reports and the
      # legacy branch of ReportDefinition.viewable_by) need no other change.
      TodoOrDie('Drop can_view_own_hud_reports from can_view_hud_reports', by: Date.new(2027, 1, 15))
      can_view_own_hud_reports? || can_view_all_hud_reports?
    end

    # High level access to clients in any situation
    def can_access_some_version_of_clients
      if using_acls?
        can_view_clients? || can_edit_clients? || can_view_client_enrollments_with_roi?
      else
        can_view_clients? || can_edit_clients?
      end
    end

    # Scoped access to client dashboards
    def can_view_some_client_dashboard
      can_view_full_client_dashboard? || can_view_limited_client_dashboard?
    end

    def has_some_edit_access_to_youth_intakes # rubocop:disable Naming/PredicatePrefix
      can_edit_youth_intake? || can_edit_own_agency_youth_intake?
    end

    def can_access_some_cohorts
      can_edit_some_cohorts || can_view_cohorts?
    end

    # can_create_cohorts stays out of can_access_some_cohorts: the legacy branch of
    # Cohort.viewable_by would treat it as view access to the user's access-group cohorts
    def can_access_cohort_index
      can_access_some_cohorts || can_create_cohorts?
    end

    def can_edit_some_cohorts
      can_configure_cohorts? || can_add_cohort_clients? || can_manage_cohort_data? ||
        can_participate_in_cohorts? || can_manage_inactive_cohort_clients?
    end

    def can_update_some_cohort_data
      can_manage_cohort_data? || can_participate_in_cohorts? || can_manage_inactive_cohort_clients?
    end

    def can_manage_some_ad_hoc_ds
      can_manage_ad_hoc_data_sources? || can_manage_own_ad_hoc_data_sources?
    end

    def can_edit_some_project_groups
      can_edit_assigned_project_groups? || can_edit_project_groups?
    end

    # Allow all methods above to respond with or without a ?
    additional_permissions.each do |permission|
      alias_method "#{permission}?", permission
    end
  end
end
