###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class HmisSchema::KbEntry < Types::BaseObject
    description 'Knowledge base entry: user help, readable by any signed-in user'
    skip_activity_log

    # object is a Kb::Entry

    field :id, ID, null: false, method: :slug, description: 'The slug, which is also the path of the entry under /kb'
    field :title, String, null: false
    field :summary, String, null: false
    field :available, Boolean, null: false, method: :available?, description: 'False when this installation does not have a feature that the entry requires'
    field :body_html, String, null: false, description: 'The entry as sanitized HTML. Links to other entries go to /kb/<slug>'

    def body_html
      library = HmisSchema::HasKbEntries.library_for(context)
      ::Kb::EntryMarkdown.render(
        object,
        slugs: library.slugs,
        image_paths: library.image_paths,
        portal: ::Kb::Entry::HMIS_PORTAL,
      )
    end
  end
end
