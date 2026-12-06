###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module  HudHic::Generators::Hic::Fy2022
  class Generator < ::HudReports::GeneratorBase
    def self.fiscal_year
      'FY 2022'
    end

    def self.generic_title
      'Housing Inventory Count'
    end

    def self.short_name
      'HIC'
    end

    # Project Types (HIC):
    #   ES, TH, SH, PH (PSH, RRH, Other PH (OPH) – consists of PH – Housing with Services (no disability required for entry) and PH – Housing Only)
    #   OR numerically
    def self.relevant_project_types
      [1, 2, 3, 8, 9, 10, 13]
    end

    def self.file_prefix
      "#{short_name} #{fiscal_year}"
    end

    def self.default_project_type_codes
      HudHelper.util('2024').residential_project_type_numbers_by_code.keys
    end

    def url
      hud_reports_hic_url(report, { host: ENV['FQDN'], protocol: 'https' })
    end

    def filter
      @filter = self.class.filter_class.new(
        user_id: @report.user_id,
        enforce_one_year_range: false,
      ).update(@report.options)

      # Make sure we take advantage of the additive nature of HUD report filters
      @filter.project_ids = @report.project_ids
      @filter
    end

    def self.filter_class
      ::Filters::HudFilterBase
    end

    def self.questions
      [
        HudHic::Generators::Hic::Fy2022::Organization,
        HudHic::Generators::Hic::Fy2022::Project,
        HudHic::Generators::Hic::Fy2022::ProjectCoc,
        HudHic::Generators::Hic::Fy2022::Inventory,
        HudHic::Generators::Hic::Fy2022::Funder,
      ].map do |q|
        [q.question_number, q]
      end.to_h.freeze
    end

    def self.valid_question_number(question_number)
      questions.keys.detect { |q| q == question_number } || 'Project'
    end

    def self.table_classes
      [
        HudHic::Fy2022::Organization,
        HudHic::Fy2022::Project,
        HudHic::Fy2022::ProjectCoc,
        HudHic::Fy2022::Inventory,
        HudHic::Fy2022::Funder,
      ].freeze
    end

    # HudReportArchival.register_archival_generator(self.title, self) runs when this
    # concern is included. Include at the end of the class to ensure all required fields
    # are loaded for registration
    include HudHic::Archival
  end
end
