###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'memery'

class GrdaWarehouse::DataSource < GrdaWarehouseBase
  # Extensions from drivers — see docs/architecture/08-concepts/08-3-driver-module-pattern.md
  include Hmis::GrdaWarehouse::DataSourceExtension
  include EntityAccess
  include ArelHelper
  include Memery

  self.primary_key = :id

  acts_as_paranoid
  has_paper_trail ignore: [:last_imported_at, :updated_at]

  validates :name, presence: true
  validates :short_name, presence: true
  # Same rule as GrdaWarehouse::Config#client_retention_years; nil defers to the global window.
  validates :client_retention_years, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true

  normalizes :hmis, with: lambda(&:presence) # normalize empty string/blank into nil
  validates :hmis, uniqueness: { allow_nil: true, conditions: -> { where(deleted_at: nil) } }
  validates :hmis,
            inclusion: { in: ->(_) { HmisEnforcement.configured_hmis_hostnames } },
            allow_nil: true,
            unless: -> { Rails.env.test? } # Skip validation in test environment, too cumbersome to enforce
  validate :hmis_hostname_immutable, if: :persisted?

  before_validation :enforce_op_hmis_defaults, if: :hmis?

  after_create :maintain_system_group
  after_create :clear_ds_id_cache

  CACHE_EXPIRY = if Rails.env.production? then 20.hours else 20.seconds end

  has_many :import_logs, class_name: 'GrdaWarehouse::ImportLog'
  has_many :services, class_name: 'GrdaWarehouse::Hud::Service', inverse_of: :data_source
  has_many :enrollments, class_name: 'GrdaWarehouse::Hud::Enrollment', inverse_of: :data_source
  has_many :exits, class_name: 'GrdaWarehouse::Hud::Exit', inverse_of: :data_source
  has_many :clients, class_name: 'GrdaWarehouse::Hud::Client', inverse_of: :data_source
  has_many :organizations, class_name: 'GrdaWarehouse::Hud::Organization', inverse_of: :data_source
  has_many :projects, class_name: 'GrdaWarehouse::Hud::Project', inverse_of: :data_source
  accepts_nested_attributes_for :projects
  has_many :exports, class_name: 'GrdaWarehouse::Hud::Export', inverse_of: :data_source
  has_many :group_viewable_entities, -> { where(entity_type: 'GrdaWarehouse::DataSource') }, class_name: 'GrdaWarehouse::GroupViewableEntity', foreign_key: :entity_id
  has_many :uploads
  has_many :non_hmis_uploads

  has_one :hmis_import_config
  has_one :import_threshold
  has_many :import_csv_monitors, class_name: 'GrdaWarehouse::ImportCsvMonitor'
  has_one :external_hmis_configuration

  accepts_nested_attributes_for :organizations
  accepts_nested_attributes_for :projects

  scope :importable, -> do
    source.
      where(disable_imports: false).
      where(arel_table[:authoritative].eq(false).or(arel_table[:hmis].not_eq(nil)))
  end

  scope :source, -> do
    where(arel_table[:source_type].not_eq(nil).or(arel_table[:authoritative].eq(true)))
  end

  scope :destination, -> do
    where(source_type: nil, authoritative: false)
  end

  scope :importable_via_samba, -> do
    importable.where(source_type: 'samba')
  end

  scope :importable_via_sftp, -> do
    importable.where(source_type: 'sftp')
  end

  scope :importable_via_s3, -> do
    importable.where(source_type: 's3')
  end

  scope :obeys_consent, -> do
    where(obey_consent: true)
  end

  ##
  # Returns DataSources that the user has permission to view.
  #
  # This scope performs an inclusive (OR) check across several entity types. A DataSource is
  # considered viewable if the user has the specified permission on:
  # - The DataSource itself
  # - Any Organization within the DataSource
  # - Any Project within the DataSource
  # - (ACL users only) Any ProjectAccessGroup or CocCode associated with the DataSource
  #
  # @param user [User] The user whose permissions are being checked.
  # @param permission [Symbol] The permission to check (e.g., :can_view_projects, :can_view_supplemental_client_data).
  #   Note: This argument is ignored for legacy role-based users.
  # @return [ActiveRecord::Relation]
  #
  scope :viewable_by, ->(user, permission: :can_view_projects) do
    # TODO: START_ACL cleanup after migration to ACLs
    if user.using_acls?
      return none unless user&.send("#{permission}?")

      ids = data_source_ids_viewable_by(user, permission: permission)
      # If have a set (not a nil) and it's empty, this user can't access any projects
      return none if ids.is_a?(Set) && ids.empty?

      # A string predicate, unlike a hash or Arel predicate, is ANDed by a later
      # `merge` on the same column instead of being replaced by it
      where(%(#{quoted_table_name}."id" IN (?)), ids.to_a)
    else
      qc = ->(s) { connection.quote_column_name s }
      q  = ->(s) { connection.quote s }

      where(
        [
          has_access_to_data_source_through_viewable_entities(user, q, qc),
          has_access_to_data_source_through_organizations(user, q, qc),
          has_access_to_data_source_through_projects(user, q, qc),
        ].join(' OR '),
      )
    end
    # END_ACL
  end

  scope :editable_by, ->(user) do
    # TODO: START_ACL cleanup after migration to ACLs
    return none if user.using_acls? && ! user&.can_edit_data_sources?

    if user.using_acls?
      ids = data_source_ids_from_viewable_entities(user, :can_edit_data_sources)
      # If have a set (not a nil) and it's empty, this user can't access any projects
      return none if ids.is_a?(Set) && ids.empty?

      where(id: ids)
    else
      directly_viewable_by(user)
    end
    # END_ACL
  end

  # Unlike editable_by, checks the permission for legacy users too: the data source index calls
  # this to decide which delete buttons to show, with no controller permission check in front.
  scope :deletable_by, ->(user) do
    return none unless user&.can_delete_data_sources?

    # TODO: START_ACL cleanup after migration to ACLs
    if user.using_acls?
      where(id: data_source_ids_from_viewable_entities(user, :can_delete_data_sources))
    else
      directly_viewable_by(user)
    end
    # END_ACL
  end

  ##
  # Returns DataSources where the user has direct permissions on the record itself.
  #
  # This is a narrower check than `viewable_by`, as it does NOT grant access via
  # child projects or organizations.
  #
  # @param user [User] The user whose permissions are being checked.
  # @param permission [Symbol] The permission to check.
  # @return [ActiveRecord::Relation]
  #
  scope :directly_viewable_by, ->(user, permission: :can_view_projects) do
    # TODO: START_ACL cleanup after migration to ACLs
    return none if user.using_acls? && ! user&.send("#{permission}?")

    if user.using_acls?
      ids = data_source_ids_from_viewable_entities(user, permission)
      # If we have a set (not a nil) and it's empty, this user can't access any projects
      return none if ids.is_a?(Set) && ids.empty?

      where(id: ids)
    else
      qc = ->(s) { connection.quote_column_name s }
      q  = ->(s) { connection.quote s }

      where has_access_to_data_source_through_viewable_entities(user, q, qc)
    end
    # END_ACL
  end

  # Data sources the user may list, download and upload Dashboard Extras files for. Unlike
  # directly_viewable_by, legacy users need the upload permission too. ACL users need it on a
  # grant covering the data source itself, not only one of its projects.
  scope :non_hmis_uploadable_by, ->(user) do
    return none unless user&.can_upload_dashboard_extras?

    directly_viewable_by(user, permission: :can_upload_dashboard_extras)
  end

  scope :authoritative, -> do
    where(authoritative: true)
  end

  # Data sources that are OP HMIS installations ('hmis' attribute = domain).
  # If 'user' provided, limits to the HMIS user's current HMIS data source.
  # @see docs/features/hmis/multi-hmis-support.md
  scope :hmis, ->(user = nil) do
    scope = where.not(hmis: nil)
    scope = scope.where(id: user.hmis_data_source_id) if user.present?
    scope
  end

  scope :not_hmis, -> { where(hmis: nil) }

  # Every HMIS installation on this deployment, empty when HMIS is turned off here.
  # Callers use the emptiness to decide whether to show HMIS at all.
  def self.enabled_hmis_data_sources
    return [] unless HmisEnforcement.hmis_enabled?

    hmis.to_a
  end

  scope :scannable, -> do
    where(service_scannable: true)
  end

  scope :visible_in_window, -> do
    where(visible_in_window: true)
  end

  scope :available_for_new_clients, -> do
    authoritative.not_hmis
  end

  # TODO: START_ACL remove after migration to ACLs
  scope :visible_in_window_for_cohorts_to, ->(user) do
    return none unless user&.can_view_clients?

    ds_ids = user.data_sources.pluck(:id)
    scope = where('0=1')
    scope = scope.or(where(visible_in_window: true))
    scope = scope.or(where(id: ds_ids)) if ds_ids.any?
    scope
  end
  # END_ACL

  scope :youth, -> do
    where(authoritative_type: 'youth')
  end

  scope :health, -> do
    where(authoritative_type: 'health')
  end

  scope :vispdat, -> do
    where(authoritative_type: 'vispdat')
  end

  scope :coordinated_assessment, -> do
    where(authoritative_type: 'coordinated_assessment')
  end

  def self.data_source_ids_viewable_by(user, permission: :can_view_projects)
    return Set.new unless user&.send("#{permission}?")

    ids = Set.new
    ids += data_source_ids_from_viewable_entities(user, permission)
    ids += data_source_ids_from_organizations(user, permission)
    ids += data_source_ids_from_projects(user, permission)
    ids += data_source_ids_from_project_access_groups(user, permission)
    ids += data_source_ids_from_cocs(user, permission)
    ids
  end

  def self.data_source_ids_from_viewable_entities(user, permission)
    return [] unless user.present?
    return [] unless user.send("#{permission}?")

    collection_ids = user.collections_for_permission(permission)
    return [] if collection_ids.empty?

    GrdaWarehouse::GroupViewableEntity.where(
      collection_id: collection_ids,
      entity_type: 'GrdaWarehouse::DataSource',
    ).pluck(:entity_id)
  end

  def self.data_source_ids_from_entity_type(user, permission, entity_class, join_name: :data_source)
    return [] unless user.present?
    return [] unless user.send("#{permission}?")

    collection_ids = user.collections_for_permission(permission)
    return [] if collection_ids.empty?

    entity_class.where(
      id: GrdaWarehouse::GroupViewableEntity.where(
        collection_id: collection_ids,
        entity_type: entity_class.sti_name,
      ).select(:entity_id),
    ).joins(join_name).pluck(ds_t[:id])
  end

  def self.data_source_ids_from_projects(user, permission)
    data_source_ids_from_entity_type(user, permission, GrdaWarehouse::Hud::Project)
  end

  def self.data_source_ids_from_organizations(user, permission)
    data_source_ids_from_entity_type(user, permission, GrdaWarehouse::Hud::Organization)
  end

  def self.data_source_ids_from_cocs(user, permission)
    data_source_ids_from_entity_type(user, permission, GrdaWarehouse::Lookups::CocCode, join_name: :data_sources)
  end

  # NOTE: project access groups need to pull the data sources from their projects
  # so this differs from projects and organizations
  def self.data_source_ids_from_project_access_groups(user, permission)
    return [] unless user.present?
    return [] unless user.send("#{permission}?")

    collection_ids = user.collections_for_permission(permission)
    return [] if collection_ids.empty?

    entity_class = GrdaWarehouse::ProjectAccessGroup
    entity_class.where(
      id: GrdaWarehouse::GroupViewableEntity.where(
        collection_id: collection_ids,
        entity_type: entity_class.sti_name,
      ).select(:entity_id),
    ).joins(:projects).
      distinct.
      pluck(p_t[:data_source_id])
  end

  def self.source_data_source_ids
    Rails.cache.fetch(__method__, expires_in: 1.hours) do
      GrdaWarehouse::DataSource.source.pluck(:id)
    end
  end

  def self.destination_data_source_ids
    Rails.cache.fetch(__method__, expires_in: 1.hours) do
      GrdaWarehouse::DataSource.destination.pluck(:id)
    end
  end

  def self.authoritative_data_source_ids
    Rails.cache.fetch(__method__, expires_in: 1.hours) do
      GrdaWarehouse::DataSource.authoritative.pluck(:id)
    end
  end

  def self.window_data_source_ids
    Rails.cache.fetch(__method__, expires_in: 1.hours) do
      GrdaWarehouse::DataSource.visible_in_window.pluck(:id)
    end
  end

  def self.can_see_all_data_sources?(user)
    visible_source_ds = viewable_by(user).source.distinct
    # If we can't see any, it may be because there are none
    # Ensure we can see at least one
    return false unless visible_source_ds.count.positive?

    visible_source_ds.count == source.count
  end

  def self.view_column_names
    [
      'id',
      'name',
      'short_name',
    ]
  end

  def self.authoritative_types
    {
      'Youth' => :youth,
      'VI-SPDAT' => :vispdat,
      'Health' => :health,
      'Coordinated Entry' => :coordinated_assessment,
      'Other' => :other,
      'Synthetic' => :synthetic,
    }
  end

  # TODO: START_ACL remove after migration to ACLs
  def self.has_access_to_data_source_through_viewable_entities(user, q, qc) # rubocop:disable Naming/PredicatePrefix,Naming/MethodParameterName
    data_source_table = quoted_table_name
    viewability_table = GrdaWarehouse::GroupViewableEntity.quoted_table_name
    viewability_deleted_column_name = GrdaWarehouse::GroupViewableEntity.paranoia_column
    group_ids = user.all_access_group_ids
    group_id_query = if group_ids.empty?
      '0=1'
    else
      "#{viewability_table}.#{qc.call('access_group_id')} IN (#{group_ids.join(', ')})"
    end

    <<-SQL.squish

      EXISTS (
        SELECT 1 FROM
          #{viewability_table}
          WHERE
            #{viewability_table}.#{qc.call('entity_id')}   = #{data_source_table}.#{qc.call('id')}
            AND
            #{viewability_table}.#{qc.call('entity_type')} = #{q.call(sti_name)}
            AND
            #{group_id_query}
            AND
            #{viewability_table}.#{qc.call(viewability_deleted_column_name)} IS NULL
            AND
            #{data_source_table}.#{qc.call(GrdaWarehouse::DataSource.paranoia_column)} IS NULL
      )

    SQL
  end

  def self.has_access_to_data_source_through_organizations(user, q, qc) # rubocop:disable Naming/PredicatePrefix,Naming/MethodParameterName
    data_source_table  = quoted_table_name
    viewability_table  = GrdaWarehouse::GroupViewableEntity.quoted_table_name
    organization_table = GrdaWarehouse::Hud::Organization.quoted_table_name
    viewability_deleted_column_name = GrdaWarehouse::GroupViewableEntity.paranoia_column
    group_ids = user.all_access_group_ids
    group_id_query = if group_ids.empty?
      '0=1'
    else
      "#{viewability_table}.#{qc.call('access_group_id')} IN (#{group_ids.join(', ')})"
    end

    <<-SQL.squish

      EXISTS (
        SELECT 1 FROM
          #{viewability_table}
          INNER JOIN
          #{organization_table}
          ON
            #{viewability_table}.#{qc.call('entity_id')}   = #{organization_table}.#{qc.call('id')}
            AND
            #{viewability_table}.#{qc.call('entity_type')} = #{q.call(GrdaWarehouse::Hud::Organization.sti_name)}
            AND
            #{group_id_query}
            AND
            #{viewability_table}.#{qc.call(viewability_deleted_column_name)} IS NULL
          WHERE
            #{organization_table}.#{qc.call('data_source_id')} = #{data_source_table}.#{qc.call('id')}
            AND
            #{organization_table}.#{qc.call(GrdaWarehouse::Hud::Organization.paranoia_column)} IS NULL
      )

    SQL
  end

  def self.has_access_to_data_source_through_projects(user, q, qc) # rubocop:disable Naming/PredicatePrefix,Naming/MethodParameterName
    data_source_table = quoted_table_name
    viewability_table = GrdaWarehouse::GroupViewableEntity.quoted_table_name
    project_table     = GrdaWarehouse::Hud::Project.quoted_table_name
    viewability_deleted_column_name = GrdaWarehouse::GroupViewableEntity.paranoia_column
    group_ids = user.all_access_group_ids
    group_id_query = if group_ids.empty?
      '0=1'
    else
      "#{viewability_table}.#{qc.call('access_group_id')} IN (#{group_ids.join(', ')})"
    end

    <<-SQL.squish

      EXISTS (
        SELECT 1 FROM
          #{viewability_table}
          INNER JOIN
          #{project_table}
          ON
            #{viewability_table}.#{qc.call('entity_id')}   = #{project_table}.#{qc.call('id')}
            AND
            #{viewability_table}.#{qc.call('entity_type')} = #{q.call(GrdaWarehouse::Hud::Project.sti_name)}
            AND
            #{group_id_query}
            AND
            #{viewability_table}.#{qc.call(viewability_deleted_column_name)} IS NULL
          WHERE
            #{project_table}.#{qc.call('data_source_id')} = #{data_source_table}.#{qc.call('id')}
            AND
            #{project_table}.#{qc.call(GrdaWarehouse::Hud::Project.paranoia_column)} IS NULL
      )

    SQL
  end
  # END_ACL

  def self.names
    importable.select(:id, :short_name).distinct.pluck(:short_name, :id)
  end

  def self.short_name(id)
    @short_names ||= importable.select(:id, :short_name).distinct.pluck(:id, :short_name).to_h
    @short_names[id]
  end

  def self.text_search(text)
    return none unless text.present?

    query = "%#{text}%"
    where(arel_table[:name].matches(query))
  end

  def self.data_spans_by_id
    Rails.cache.fetch('data_source_date_spans_by_id', expires_in: CACHE_EXPIRY) do
      spans_by_id = GrdaWarehouse::DataSource.pluck(:id).map { |id| [id, {}] }.to_h

      GrdaWarehouse::Hud::Enrollment.joins(:data_source).group(:data_source_id).
        pluck(:data_source_id, nf('MIN', [e_t[:EntryDate]])).each do |ds, date|
          next unless spans_by_id[ds]

          spans_by_id[ds][:start_date] = date
        end

      GrdaWarehouse::Hud::Service.joins(:data_source).group(:data_source_id).
        pluck(:data_source_id, nf('MAX', [s_t[:DateProvided]])).each do |ds, date|
          next unless spans_by_id[ds]

          spans_by_id[ds][:end_date] = date
        end

      GrdaWarehouse::Hud::Exit.joins(:data_source).group(:data_source_id).
        pluck(:data_source_id, nf('MAX', [ex_t[:ExitDate]])).each do |ds, date|
          next unless spans_by_id[ds]

          spans_by_id[ds][:end_date] = date if spans_by_id[ds].try(:[], :end_date).blank? || date > spans_by_id[ds][:end_date]
        end
      spans_by_id.each do |ds, dates|
        next unless spans_by_id[ds]

        spans_by_id[ds][:end_date] = Date.current if dates[:start_date].present? && dates[:end_date].blank?
      end
      spans_by_id
    end
  end

  def policy_class
    GrdaWarehouse::AuthPolicies::DataSourcePolicy
  end

  def directly_viewable_by?(user, permission: :can_view_projects)
    # TODO: START_ACL cleanup after migration to ACLs
    if user.using_acls?
      self.class.directly_viewable_by(user, permission: permission).where(id: id).exists?
    else
      self.class.directly_viewable_by(user).where(id: id).exists?
    end
    # END_ACL
  end

  def users
    User.where(id: AccessGroup.contains(self).map(&:users).flatten.map(&:id))
  end

  def data_span
    return unless enrollments.any?
    return unless id.present?

    self.class.data_spans_by_id[id]
  end

  def unprocessed_enrollments(user:)
    self.class.limit_enrollments_to_viewable_projects(enrollments.unprocessed_with_resolvable_project_and_client, user)
  end

  # Batched form of the stalled-date business rules for a page of data sources, to avoid one
  # query per row. Every requested id is present in the result; nil means not stalled.
  def self.stalled_dates_by_id(data_source_ids)
    return {} if data_source_ids.blank?

    ds_t = arel_table
    ic_t = GrdaWarehouse::HmisImportConfig.arel_table
    file_counts = GrdaWarehouse::DataSource.
      where(id: data_source_ids, import_paused: false).
      joins(:hmis_import_config).
      merge(GrdaWarehouse::HmisImportConfig.active).
      pluck(ds_t[:id], ic_t[:file_count]).to_h

    return data_source_ids.index_with { nil } if file_counts.empty?

    max_file_count = file_counts.values.max

    # file_count is the expected number of uploads per day; capping at rn <= max_file_count
    # keeps this query from pulling the full 6-month lookback's uploads into Ruby.
    ranked = GrdaWarehouse::Upload.
      completed.
      where(
        user_id: User.system_user.id,
        data_source_id: file_counts.keys,
        # limit look back to 6 months to improve performance, but to potentially highlight missing data
        completed_at: 6.months.ago..Time.current,
      ).
      define_window(:per_data_source).
      partition_by(:data_source_id, order_by: { completed_at: :desc, created_at: :desc }).
      select_window(:row_number, over: :per_data_source, as: :rn).
      select(:data_source_id, :completed_at)

    # Use GrdaWarehouse::Upload.unscoped as ranked already ignores deleted uploads.
    top_uploads = GrdaWarehouse::Upload.unscoped.from(ranked, :ranked_uploads).
      where('ranked_uploads.rn <= ?', max_file_count).
      order('ranked_uploads.data_source_id, ranked_uploads.rn').
      pluck('ranked_uploads.data_source_id', 'ranked_uploads.completed_at')
    completion_times_by_data_source_id = top_uploads.group_by(&:first).transform_values { |rows| rows.map(&:second) }

    data_source_ids.index_with do |id|
      file_count = file_counts[id]
      next nil unless file_count

      # Trim back down to this id's own file_count - the query above capped every id at
      # max_file_count across the whole batch, which can be larger than this one's own.
      completion_times = completion_times_by_data_source_id[id]&.first(file_count)
      # We didn't find any uploads in the last 6 months, assume this isn't connected yet
      next nil if completion_times.blank?

      min_completion_time = completion_times.min
      received_files_count = completion_times.size

      if file_count == 1
        next nil if min_completion_time > 24.hours.ago

        next min_completion_time.to_date
      end

      next nil if min_completion_time > 24.hours.ago && received_files_count >= file_count

      min_completion_time.to_date
    end
  end

  def self.import_advisory_lock_name(data_source_id)
    "enforce_sequential_data_source_imports_for_#{data_source_id}"
  end

  # Batched form of the per-row import_logs.maximum(:completed_at) lookup.
  # Ids with no import logs are absent from the result.
  def self.last_import_completed_ats_by_id(data_source_ids)
    return {} if data_source_ids.blank?

    GrdaWarehouse::ImportLog.where(data_source_id: data_source_ids).group(:data_source_id).maximum(:completed_at)
  end

  # Cached globally for an hour - user-independent;
  # stalled_imports?'s viewability filter limits to user-relevant data sources.
  def self.stalled_data_source_ids
    Rails.cache.fetch('data_source_stalled_ids', expires_in: 1.hours) do
      ids = GrdaWarehouse::DataSource.pluck(:id)
      last_completed_by_id = last_import_completed_ats_by_id(ids)
      stall_date_by_id = stalled_dates_by_id(ids)

      ids.select { |id| last_completed_by_id[id].present? && stall_date_by_id[id].present? }
    end
  end

  def self.stalled_imports?(user)
    viewable_ids = viewable_by(user).pluck(:id)
    (stalled_data_source_ids & viewable_ids).any?
  end

  def self.options_for_select(user:, ids: nil, permission: :can_view_projects)
    # don't cache this, it's a class method
    scope = viewable_by(user, permission: permission)
    scope = scope.where(id: ids) if ids.present?
    scope.distinct.
      order(name: :asc).
      pluck(:name, :short_name, :id).
      map do |name, short_name, id|
        [
          "#{name} (#{short_name})",
          id,
        ]
      end
  end

  delegate :error_count_threshold_reached?, to: :import_threshold, allow_nil: true
  ##
  # Determines whether imports should be paused based on error thresholds.
  #
  # This method checks if an import threshold is set and whether the number of errors
  # exceeds the allowed limit. If so, it returns `true`, indicating that imports should
  # be paused.
  #
  # @param total [Integer] The total number of rows in the import file. Required.
  # @param errors [Integer] The number of errors encountered. Required.
  # @return [Boolean] `true` if imports should be paused due to errors, otherwise `false`.
  #
  memoize def pause_imports_with_errors?(total:, errors:)
    return false unless import_threshold.present?
    return false unless import_threshold.pause_on_error_threshold

    error_count_threshold_reached?(total, errors)
  end

  ##
  # Determines if imports should ever be paused due to errors.
  #
  # This method checks whether an error threshold is configured and if a minimum error count
  # or percentage threshold is set. If both conditions are met, it indicates that the import
  # process has a mechanism to pause based on errors.
  #
  # @return [Boolean] `true` if error-based pausing is possible, otherwise `false`.
  #
  memoize def ever_pause_imports_with_errors?
    return false unless import_threshold.present?
    return false unless import_threshold.pause_on_error_threshold

    import_threshold.error_count_min_threshold.present? && import_threshold.error_percent_threshold.present?
  end

  delegate :record_count_threshold_reached?, to: :import_threshold, allow_nil: true
  ##
  # Determines whether imports should be paused based on record count change thresholds.
  #
  # This method checks if an import threshold is set and whether the number of changes to records
  # (overall additions and removals)
  # exceeds the allowed limit. If so, it returns `true`, indicating that imports should
  # be paused.
  #
  # @param total [Integer] The total number of records in the data source for the given class. Required.
  # @param errors [Integer] The absolute number of additions - removals encountered for the import file. Required.
  # @return [Boolean] `true` if imports should be paused due to errors, otherwise `false`.
  #
  memoize def pause_imports_with_record_count_changes?(total:, changes:)
    return false unless import_threshold.present?
    return false unless import_threshold.pause_on_record_count_threshold

    record_count_threshold_reached?(total, changes)
  end

  ##
  # Determines if imports should ever be paused due to changes in record counts.
  #
  # This method checks whether a threshold for record count changes is configured and if
  # minimum change or percentage thresholds are defined. If both conditions exist, the system
  # can pause imports based on significant changes in the number of records.
  #
  # @return [Boolean] `true` if imports may be paused due to record count changes, otherwise `false`.
  #
  memoize def ever_pause_imports_with_record_changes?
    return false unless import_threshold.present?
    return false unless import_threshold.pause_on_record_count_threshold

    import_threshold.record_count_change_min_threshold.present? && import_threshold.record_count_change_percent_threshold.present?
  end

  def notify_of_import_status(import_log_id:, error_threshold_met:, record_count_threshold_met:, paused:)
    return unless import_threshold.present?

    import_threshold.send_status_notifications(
      import_log_id: import_log_id,
      error_threshold_met: error_threshold_met,
      record_count_threshold_met: record_count_threshold_met,
      paused: paused,
    )
  end

  def ever_notify_for_imports?
    return false unless import_threshold.present?

    # Do we have any thresholds set?
    import_threshold.record_count_change_percent_threshold || import_threshold.error_percent_threshold
  end

  def manual_import_path
    "/tmp/uploaded#{file_path}"
  end

  def has_data? # rubocop:disable Naming/PredicatePrefix
    exports.any? || (hmis? && organizations.any?)
  end

  def organization_names
    organizations.order(OrganizationName: :asc).pluck(:OrganizationName)
  end

  def project_names
    projects.joins(:organization).order(ProjectName: :asc).pluck(:ProjectName)
  end

  def destroy_dependents!
    organizations.map(&:destroy_dependents!)
    organizations.update_all(DateDeleted: Time.current, source_hash: nil)
    remove_system_collections!
  end

  def client_count
    clients.count
  end

  def project_count
    projects.joins(:organization).count
  end

  # Batched form of #client_count for a page of data sources, to avoid one query per row.
  def self.client_counts_by_id(data_source_ids)
    Hash.new(0).merge(GrdaWarehouse::Hud::Client.where(data_source_id: data_source_ids).group(:data_source_id).count)
  end

  # Batched form of #project_count for a page of data sources, to avoid one query per row.
  def self.project_counts_by_id(data_source_ids)
    Hash.new(0).merge(GrdaWarehouse::Hud::Project.joins(:organization).where(data_source_id: data_source_ids).group(:data_source_id).count)
  end

  # Batched count of #unprocessed_enrollments for a page of data sources, to avoid one query per row.
  def self.unprocessed_enrollment_counts_by_id(data_source_ids, user:)
    enrollments = GrdaWarehouse::Hud::Enrollment.unprocessed_with_resolvable_project_and_client.
      where(data_source_id: data_source_ids)
    Hash.new(0).merge(limit_enrollments_to_viewable_projects(enrollments, user).group(:data_source_id).count)
  end

  # Expects enrollment_scope to already join :project.
  def self.limit_enrollments_to_viewable_projects(enrollment_scope, user)
    project_ids = GrdaWarehouse::Hud::Project.viewable_by(user, confidential_scope_limiter: :all, permission: :can_view_projects).select(:id)
    enrollment_scope.where(GrdaWarehouse::Hud::Project.arel_table[:id].in(project_ids.arel))
  end

  # A data source's show page renders every project at once unless the list is
  # large and picking a CoC would meaningfully shrink it. A CoC choice is only required when
  # there are at least two CoCs, the project count reaches MIN_PROJECT_COUNT_FOR_COC_CHOICE,
  # the projects outside the largest CoC together reach MIN_FRAGMENT_COUNT_FOR_COC_CHOICE, and
  # the largest CoC holds less than DOMINANT_COC_SHARE of the total.
  #
  # Counts are distinct projects per CoC, the same figures coc_summaries puts on the picker
  # cards: a project with several ProjectCoc rows in one CoC counts once there, and a project
  # in several CoCs counts once in each.
  MIN_PROJECT_COUNT_FOR_COC_CHOICE = Rails.env.development? ? 100 : 1000
  MIN_FRAGMENT_COUNT_FOR_COC_CHOICE = Rails.env.development? ? 5 : 50
  DOMINANT_COC_SHARE = Rails.env.development? ? 0.90 : 0.75

  # project_scope must be a viewable-projects scope (e.g. GrdaWarehouse::Hud::Project.viewable_by(...)),
  # not yet narrowed to this data source or any particular CoC code — the point here is deciding
  # whether a CoC choice is needed at all, based on what this user could otherwise see all at once.
  def require_coc_choice?(project_scope)
    counts = coc_code_bucket_scope(project_scope.where(data_source_id: id)).count(DISTINCT_PROJECT_ID).values
    return false if counts.size < 2

    total = counts.sum
    dominant = counts.max
    return false if total < MIN_PROJECT_COUNT_FOR_COC_CHOICE
    return false if total - dominant < MIN_FRAGMENT_COUNT_FOR_COC_CHOICE

    dominant.to_f / total < DOMINANT_COC_SHARE
  end

  # One summary row per distinct CoC code (plus an "unknown" bucket for projects with
  # a blank/whitespace CoC code), each with counts of the distinct projects and
  # organizations in that CoC, for use as the picker cards on the data source show page.
  #
  # project_scope has the same contract as require_coc_choice?: a viewable-projects
  # scope not yet narrowed to this data source or any particular CoC code.
  def coc_summaries(project_scope)
    scope = coc_code_bucket_scope(project_scope)
    project_counts = scope.count(DISTINCT_PROJECT_ID)
    org_counts = scope.count('DISTINCT "Project"."OrganizationID"')

    project_counts.map do |code, project_count|
      known = code.present?
      {
        code: known ? code : 'unknown',
        name: known ? HudHelper.util.coc_name(code) : Translation.translate('Unknown CoC'),
        project_count: project_count,
        org_count: org_counts[code] || 0,
      }
    end.sort_by { |summary| [summary[:code] == 'unknown' ? 1 : 0, summary[:code]] }
  end

  # Users who can see this data source's clients regardless of window visibility;
  # shown on the show page's Access card and its "who can view this" modal.
  #
  # A can_view_clients grant only counts if it actually reaches this data source -
  # via the legacy AccessGroup system, or via an ACL Collection that covers this data
  # source directly or through its organizations/projects/project access groups/CoCs.
  # DataSource#users (legacy AccessGroup only) can't express the ACL half of that, and
  # hand-rolling the ACL collection-inclusion rules here risks diverging from the real
  # ones, so this reuses .viewable_by.
  def users_with_view_access
    User.can_view_clients.active.select do |user|
      GrdaWarehouse::DataSource.viewable_by(user, permission: :can_view_clients).exists?(id: id)
    end
  end

  DISTINCT_PROJECT_ID = 'DISTINCT "Project"."id"'
  private_constant :DISTINCT_PROJECT_ID

  # Group nil, empty, and whitespace-only CoC codes into a single bucket, matching
  # ProjectCoc.unknown_coc.
  private def coc_code_bucket_scope(project_scope)
    coc = GrdaWarehouse::Hud::ProjectCoc.arel_table[:CoCCode]
    bucket = nf('NULLIF', [nf('TRIM', [coc]), ''])

    GrdaWarehouse::Hud::ProjectCoc.
      where(data_source_id: id).
      joins(:project).
      merge(project_scope).
      group(bucket)
  end

  # A per-source window only means something while global retention is on, and the
  # warehouse (destination) data source has no source clients for a window to apply to.
  def client_retention_override_available?
    return false if source_type.nil? && !authoritative

    GrdaWarehouse::Config.get(:client_retention_years).present?
  end

  # nil when retention is off.
  def effective_client_retention_years
    global = GrdaWarehouse::Config.get(:client_retention_years)
    return nil if global.nil?

    client_retention_years || global
  end

  # True when this data source is an Open Path HMIS installation
  # @see docs/features/hmis/multi-hmis-support.md
  def hmis?
    hmis.present?
  end

  # Pre-launch gate for an Open Path HMIS.
  # * Blank or a timestamp in the past means live
  # * A future timestamp keeps everyone except users who can administer HMIS out.
  def hmis_live?
    hmis_go_live_at.nil? || hmis_go_live_at <= Time.current
  end

  def importable?
    self.class.importable.where(id: id).exists?
  end

  # whether the user can upload HUD CSV files to this data source
  def importable_by?(user)
    return false unless importable?
    return false unless user.can_upload_hud_zips?
    return false unless directly_viewable_by?(user, permission: :can_upload_hud_zips)

    true
  end

  def self.available_hmis_hostnames(exclude_data_source_id: nil)
    assigned = where.not(hmis: nil)
    assigned = assigned.where.not(id: exclude_data_source_id) if exclude_data_source_id
    HmisEnforcement.configured_hmis_hostnames - assigned.pluck(:hmis).map(&:downcase)
  end

  def hmis_name
    name if hmis?
  end

  def hmis_link_available?
    hmis? || external_hmis_configuration&.active?
  end

  # subpath: optional page under the entity's path (e.g. 'external-form-submissions' for
  # /projects/:id/external-form-submissions). Only applies to the Open Path HMIS.
  def hmis_url_for(entity, user: nil, subpath: nil)
    # Ignore any entity that isn't in this data source
    return unless entity&.data_source_id == id

    # Handle the Open Path HMIS natively
    return open_path_hmis_url(entity, user: user, subpath: subpath) if hmis? && HmisEnforcement.hmis_enabled?

    external_hmis_configuration&.url(entity)
  end

  # Bare link to this data source's Open Path HMIS instance -- there's no specific entity to
  # deep-link to (used by nav menus and the data sources admin table). Routed through the user's
  # last IdP connector the same way #open_path_hmis_url routes its deep links; see
  # #hmis_signed_in_url.
  def hmis_login_url(user: nil)
    return unless hmis?

    hmis_signed_in_url(base: "https://#{hmis}", path: '/', user: user)
  end

  # Validate that the HMIS hostname was not changed
  private def hmis_hostname_immutable
    errors.add(:hmis, 'cannot be changed once set') if hmis_changed? && hmis_was.present?
  end

  private def enforce_op_hmis_defaults
    self.authoritative = true        # OP HMIS is the system of record
    self.authoritative_type = nil    # not needed for OP HMIS
    self.source_type = nil           # not needed for OP HMIS
    self.munged_personal_id = false  # do not inject dashes into Personal ID UUIDs
    self.after_create_path = nil     # not applicable, clients are not created in the warehouse for OP HMIS
    self.service_scannable = false   # not applicable, clients are not created in the warehouse for OP HMIS
  end

  private def open_path_hmis_url(entity, user: nil, subpath: nil)
    base = "https://#{hmis}"
    base += ':5173' if Rails.env.development? # port used by hmis vite dev server

    path = case entity
    when GrdaWarehouse::Hud::Project, Hmis::Hud::Project
      "/projects/#{entity.id}"
    when GrdaWarehouse::Hud::Organization, Hmis::Hud::Organization
      "/organizations/#{entity.id}"
    when GrdaWarehouse::Hud::Client, Hmis::Hud::Client
      "/client/#{entity.id}"
    when GrdaWarehouse::Hud::Enrollment, Hmis::Hud::Enrollment
      "/client/#{entity.client&.id}/enrollments/#{entity.id}"
    when Hmis::Hud::CustomAssessment
      "/client/#{entity.enrollment&.client&.id}/enrollments/#{entity.enrollment&.id}/assessments/#{entity.id}"
    when Hmis::Hud::CustomService
      "/client/#{entity.enrollment&.client&.id}/enrollments/#{entity.enrollment&.id}/services"
    end

    # For any other Enrollment-related record, link to the enrollment page
    path ||= "/client/#{entity.client&.id}/enrollments/#{entity.enrollment&.id}" if entity.respond_to?(:enrollment) && entity.respond_to?(:client)
    return unless path.present?

    path += "/#{subpath}" if subpath.present?

    # If we don't have the HMIS driver we probably aren't here, but we need to check for the next section
    # If we don't have a user, just return the URl (backwards compatibility)
    return hmis_signed_in_url(base: base, path: path, user: user) if user.blank?

    # If we have a user, check for access (on the HMIS side)
    hmis_entity = if entity.respond_to?(:as_hmis)
      entity.as_hmis
    else
      entity
    end
    hmis_user = user.related_hmis_user(self)
    return hmis_signed_in_url(base: base, path: path, user: user) unless hmis_user.present?

    # If we can't determine access for this entity type, show the link and let HMIS handle it.
    # If we can determine the user lacks access, don't bother linking.
    authorized = case hmis_entity
    when Hmis::Hud::Project
      hmis_user.policy_for(hmis_entity, policy_type: :hmis_project).can_view?
    when Hmis::Hud::Client
      hmis_user.policy_for(hmis_entity, policy_type: :hmis_client).can_view?
    when Hmis::Hud::Enrollment
      hmis_user.policy_for(hmis_entity, policy_type: :hmis_enrollment).can_view_details?
    when Hmis::Hud::CustomAssessment, Hmis::Hud::CustomService
      enrollment = hmis_entity.enrollment
      enrollment.present? && hmis_user.policy_for(enrollment, policy_type: :hmis_enrollment).can_view_details?
    else
      true
    end

    authorized ? hmis_signed_in_url(base: base, path: path, user: user) : nil
  end

  # Routes the URL through HMIS's own oauth2-proxy /oauth2/sign_in endpoint with the user's
  # connector_id, so Dex sends the user straight to their IdP instead of showing its connector
  # picker: oauth2-proxy forwards connector_id to Dex for requests to that endpoint, per its
  # loginURLParameters config. See Superset.warehouse_login_url for the same routing on Superset.
  private def hmis_signed_in_url(base:, path:, user:)
    return "#{base}#{path}" unless AuthMethod.jwt?

    connector_id = user&.last_connector_id
    return "#{base}#{path}" if connector_id.blank?

    base + Idp::Oauth2ProxySignInPath.call(connector_id: connector_id, redirect_to: path)
  end

  private def maintain_system_group
    if Rails.env.test?
      AccessGroup.maintain_system_groups(group: :data_sources)
      Collection.maintain_system_groups(group: :data_sources)
    else
      AccessGroup.delayed_system_group_maintenance(group: :data_sources)
      Collection.delayed_system_group_maintenance(group: :data_sources)
    end
  end

  private def clear_ds_id_cache
    [
      :source_data_source_ids,
      :destination_data_source_ids,
      :authoritative_data_source_ids,
      :window_data_source_ids,
    ].each { |key| Rails.cache.delete(key) }
  end

  private def editable_role_name
    'System Role - Can Edit Data Sources'
  end

  private def editable_permission
    :can_edit_data_sources
  end

  private def editable_permissions
    [
      editable_permission,
    ]
  end

  def entity_relation_type
    :data_sources
  end

  def collection_type
    'Projects'
  end

  class << self
    include Memery
    def health_authoritative_id
      authoritative.where(short_name: 'Health')&.first&.id
    end
    memoize :health_authoritative_id

    def warehouse_id
      destination.first.id
    end
    memoize :warehouse_id
  end
end
