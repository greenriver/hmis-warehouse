###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class Admin::AccessControlsController < ApplicationController
  include Admin::Concerns::AdminPasswordConfirmation
  include Admin::Concerns::AdminRoleGrantLock
  include ViewableEntities
  include ArelHelper
  include AccessControlAuditData
  include AccessControlEntityFilterOptions
  extend BackgroundRenderAction

  AUDIT_ACTIONS = [:audits, :render_audits].freeze

  before_action -> { add_kb_page_topics('warehouse-access-controls') }

  before_action :require_can_edit_users!, except: AUDIT_ACTIONS
  before_action :require_can_audit_users!, only: AUDIT_ACTIONS
  around_action :with_admin_role_grant_lock, only: [:create, :update]
  before_action :set_access_control, only: [:edit, :update, :destroy]

  background_render_action(:render_audits, ::BackgroundRender::AccessControlsAuditsJob) do
    {
      user_id: current_user.id,
    }
  end

  def index
    @access_controls = access_control_scope.
      order(r_t[:name].asc, collection_t[:name].asc).
      filtered(filter_params[:filter])
    @pagy, @access_controls = pagy(@access_controls)
    @active_filter = filter_params[:filter]&.values&.any?(&:present?)
  end

  def new
    @access_control = access_control_scope.new
  end

  def create
    @access_control = access_control_scope.new
    save_access_control(:new)
  end

  def edit
  end

  def update
    save_access_control(:edit)
  end

  def destroy
    @access_control.destroy
    respond_with(@access_control, location: admin_access_controls_path)
  end

  def assign
    # TODO: this isn't built
    flash[:notice] = "TODO #{user.name} was added to selected Access Controls"
    redirect_to action: :index
  end

  def audits
    @excel_export = GrdaWarehouse::DocumentExports::AccessControlsAuditExport.new
    # Processing is backgrounded unless render_inline is set to 1
    data if params[:render_inline] == '1'
  end

  private def save_access_control(failure_view)
    @access_control.assign_attributes(access_control_params)

    if unoffered_attributes.any?
      @access_control.valid?
      unoffered_attributes.each { |attribute| @access_control.errors.add(attribute, 'is not available') }
      render failure_view, status: :unprocessable_content
    elsif grants_admin_role? && !admin_password_confirmed?(params.dig(:access_control, :confirmation_password))
      @admin_role_name = @access_control.role.role_name
      flash.now[:error] = if params.dig(:access_control, :confirmation_password).blank?
        "Confirm your password to grant the #{@admin_role_name} role"
      else
        'Access control not saved. Incorrect password'
      end
      render failure_view, status: :unprocessable_content
    else
      @access_control.save
      respond_with(@access_control, location: admin_access_controls_path)
    end
  end

  # An access control that gives users an administrative role needs a password when the group already has members.
  # Members of groups the group page cannot edit are added elsewhere, so those groups always need it.
  private def grants_admin_role?
    return false unless @access_control.role_id_changed? || @access_control.user_group_id_changed?
    return false unless @access_control.role&.administrative?

    user_group = @access_control.user_group
    user_group.present? && (!user_group.manually_managed? || user_group.users.exists?)
  end

  private def offered_values
    {
      role_id: Role.editable,
      collection_id: Collection.general,
      user_group_id: UserGroup.manually_managed,
    }
  end

  # The saved value stays selectable, so the edit form can be submitted without changing it
  helper_method def picker_options(attribute)
    offered = offered_values[attribute]
    offered.or(offered.klass.where(id: @access_control.attribute_in_database(attribute)))
  end
  private :picker_options

  # Only changed values are checked, so an access control that already uses a value the form no longer offers can be saved
  private def unoffered_attributes
    offered_values.filter_map do |attribute, scope|
      next unless @access_control.public_send("#{attribute}_changed?")

      value = @access_control.public_send(attribute)
      attribute if value.present? && !scope.exists?(id: value)
    end
  end

  private def access_control_scope
    AccessControl.user_managed
  end

  private def filter_params
    params.permit(
      filter: [
        :user_group_id,
        :user_id,
        :role_id,
        :collection_id,
        :data_source_id,
        :organization_id,
        :project_id,
        :coc_code,
      ],
    )
  end

  private def filter_data_source_scope
    GrdaWarehouse::DataSource.source
  end

  # Warehouse collections can list CoC codes that no project uses
  private def coc_code_filter_options
    collection_coc_codes = GrdaWarehouse::Lookups::CocCode.where(
      id: GrdaWarehouse::GroupViewableEntity.using_acls.where(entity_type: GrdaWarehouse::Lookups::CocCode.sti_name).select(:entity_id),
    ).pluck(:coc_code)
    (super + collection_coc_codes).uniq.sort
  end

  private def access_control_params
    params.require(:access_control).permit(
      :role_id,
      :collection_id,
      :user_group_id,
    )
  end

  private def set_access_control
    @access_control = access_control_scope.find(params[:id].to_i)
    @saved_name = @access_control.name
  end

  private def data
    @data ||= begin
      histories = build_histories(current_user)
      build_data(histories)
    end
  end
end
