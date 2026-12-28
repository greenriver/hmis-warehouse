###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Finds the project group slugs a form definition document references in item
# `rule` / `custom_rule` expressions.
class Hmis::Form::ProjectGroupRuleReferences
  VARIABLE = 'projectGroups'

  # @param document [Hash] form definition document
  # @return [Hash{String => Array<String>}] slug => link ids of the items that reference it
  def self.call(document)
    refs = Hash.new { |h, k| h[k] = [] }
    walk_items(document['item'], refs)
    refs.to_h
  end

  # @param references [Hash{String => Array<String>}] output of `call`
  # @param data_source_id [Integer]
  # @return [Hash{String => Array<String>}] the references whose slug has no group in the data source
  def self.unknown(references, data_source_id:)
    return {} if references.empty?

    existing = Hmis::ProjectGroup.where(data_source_id: data_source_id, slug: references.keys).pluck(:slug)
    references.except(*existing)
  end

  def self.walk_items(items, refs)
    Array(items).each do |item|
      ['rule', 'custom_rule'].each do |key|
        collect_slugs(item[key]).each { |slug| refs[slug] << item['link_id'] unless refs[slug].include?(item['link_id']) }
      end
      walk_items(item['item'], refs)
    end
  end

  def self.collect_slugs(rule)
    return [] unless rule.is_a?(Hash)

    own = rule['variable'] == VARIABLE && rule['value'].is_a?(String) ? [rule['value']] : []
    own + Array(rule['parts']).flat_map { |part| collect_slugs(part) }
  end

  private_class_method :walk_items, :collect_slugs
end
