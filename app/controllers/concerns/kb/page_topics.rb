###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Lets a controller name the knowledge base topics its pages are about, most specific first. The
# Support menu suggests the entries that cover them, in that order.
#
#   before_action -> { add_kb_page_topics('hmis-csv-upload') }
#
# Each call puts its topics ahead of those already added. A parent class's before_actions run first,
# so a subclass's topics land ahead of its parent's.
#
# @see docs/features/warehouse/kb.md
module Kb::PageTopics
  extend ActiveSupport::Concern

  included do
    helper_method :kb_page_topics
  end

  private def add_kb_page_topics(*topics)
    @kb_page_topics = (topics + kb_page_topics).uniq
  end

  # Empty when the page has no topics
  private def kb_page_topics
    @kb_page_topics || []
  end
end
