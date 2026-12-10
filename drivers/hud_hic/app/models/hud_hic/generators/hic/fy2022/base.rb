###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HudHic::Generators::Hic::Fy2022
  class Base < ::HudReports::QuestionBase
    def run_question!
      raise NotImplementedError, 'HUD HIC generation is retired; use LSA HIC'
    end

    def self.allowed_options(_)
      [
        :on,
        :coc_codes,
        :project_ids,
        :data_source_ids,
        :project_type_codes,
        :project_group_ids,
      ]
    end
  end
end
