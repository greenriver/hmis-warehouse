###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Dynamic filter form definition items based on item.rule.
class Hmis::Form::DefinitionItemFilter
  def self.perform(...)
    new(...).perform
  end

  attr_accessor :definition, :project, :project_funders, :active_date
  # @param project_group_slugs [Array<String>, #call, nil] slugs of the project's groups, or a callable returning them
  #   (called at most once, only if a rule uses projectGroups); loaded from the project when nil
  # @param data_source_id [Integer, nil] data source the form belongs to; defaults to the project's
  # @param definition_id [Integer, nil] included in the missing-slug report
  def initialize(definition:, project:, project_funders:, active_date:, project_group_slugs: nil, data_source_id: nil, definition_id: nil)
    self.definition = definition
    self.project = project
    self.project_funders = project_funders
    self.active_date = active_date
    @project_group_slugs = project_group_slugs
    @data_source_id = data_source_id
    @definition_id = definition_id
  end

  def perform
    # Collected before filtering mutates the definition's items
    @project_group_references = Hmis::Form::ProjectGroupRuleReferences.call(definition)
    eval_items([definition])[0]
  end

  protected

  # @param items [Array<Hash>]
  # @return items [Array<Hash>]
  def eval_items(items)
    # Comment in to disable rule filtering, to help with
    # testing all available form items
    # return items if Rails.env.development?

    items.filter do |item|
      has_hud_rule = item['rule'].present?
      has_custom_rule = item['custom_rule'].present?

      passed_eval = if has_hud_rule && has_custom_rule
        # Show if HUD rule passes or if Custom rule passes
        eval_rule(item['rule']) || eval_rule(item['custom_rule'])
      elsif has_hud_rule
        # Show if HUD rule passes
        eval_rule(item['rule'])
      elsif has_custom_rule
        # Show if custom rule passes
        eval_rule(item['custom_rule'])
      else
        # No rule specified, always show
        true
      end

      if passed_eval
        if item['item']
          # filter children
          item['item'] = eval_items(item['item'])
          # if all children are filtered out, exclude the parent
          item['item'].any?
        else
          true
        end
      else
        false
      end
    end
  end

  # @param rule [Hash]
  # @return [Boolean]
  def eval_rule(rule)
    # If there's no project, default to true.
    # This let's us have rules on the Client form, for example V1 Veteran Info,
    # that can be hidden when creating a Client in the context of a non-Veteran program,
    # but should always be shown when creating/editing a Client outside of a project context.
    return true if project.nil?

    operator = rule.fetch('operator')
    case operator
    when 'EQUAL'
      # { variable: 'projectType', operator: 'EQUAL', value: 1 }
      eval_var(rule.fetch('variable')) == eval_value(rule)
    when 'NOT_EQUAL'
      # { variable: 'projectType', operator: 'NOT_EQUAL', value: 1 }
      eval_var(rule.fetch('variable')) != eval_value(rule)
    when 'INCLUDE'
      # { variable: 'projectFunders', operator: 'INCLUDE', value: 1 }
      eval_var_multi(rule.fetch('variable')).include?(eval_value(rule))
    when 'NOT_INCLUDE'
      # { variable: 'projectFunders', operator: 'NOT_INCLUDE', value: 1 }
      eval_var_multi(rule.fetch('variable')).exclude?(eval_value(rule))
    when 'ANY'
      # { operator: 'ANY', parts: [ ... ] },
      rule.fetch('parts').any? { |r| eval_rule(r) }
    when 'ALL'
      # { operator: 'ALL', parts: [ ... ] },
      rule.fetch('parts').all? { |r| eval_rule(r) }
    else
      raise "operator not supported: #{operator}"
    end
  end

  # @param key [String]
  # @return [String, Integer, nil]
  def eval_var(key)
    case key
    when 'projectType'
      project&.project_type
    when 'projectId'
      project&.project_id
    else
      raise "unknown variable for eval_var #{key}"
    end
  end

  # @param key [String]
  # @return [Array<String, Integer>]
  def eval_var_multi(key)
    case key
    when 'projectFunders'
      project_funders.map { |f| f.funder&.to_i }.compact_blank
    when 'projectFunderComponents'
      project_funders.map { |f| HudHelper.util.funder_component(f.funder&.to_i) }.compact_blank
    when 'projectOtherFunders'
      # ignore case for Funder.OtherFunder value which is a free text field
      project_funders.map(&:other_funder).compact.map(&:strip).map(&:downcase).compact_blank
    when 'projectGroups'
      slugs = project_group_slugs
      report_missing_project_group_slugs(slugs)
      slugs
    else
      raise "unknown variable for eval_var_multi #{key}"
    end
  end

  def eval_value(rule)
    variable = rule.fetch('variable')
    value = rule.fetch('value')

    case variable
    when 'projectOtherFunders'
      # ignore case for Funder.OtherFunder value which is a free text field
      value.strip.downcase
    else
      value
    end
  end

  def data_source_id
    @data_source_id ||= project&.data_source_id
  end

  def project_group_slugs
    @project_group_slugs = @project_group_slugs.call if @project_group_slugs.respond_to?(:call)
    @project_group_slugs ||= project.project_groups.where(data_source_id: data_source_id).where.not(slug: nil).pluck(:slug)
  end

  # A rule that names a slug with no group is evaluated as non-member; report it once per slug.
  # The project's own group slugs exist, so only the other slugs need a lookup.
  def report_missing_project_group_slugs(member_slugs)
    return if @reported_missing_slugs

    @reported_missing_slugs = true
    unresolved = @project_group_references.except(*member_slugs)
    Hmis::Form::ProjectGroupRuleReferences.unknown(unresolved, data_source_id: data_source_id).each_key do |slug|
      Sentry.capture_message(
        "Form definition #{@definition_id} references unknown project group '#{slug}'",
        fingerprint: ['hmis-form-unknown-project-group', @definition_id.to_s, slug],
      )
    end
  end
end
