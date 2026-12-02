###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::Aggregated
  class CombineEnrollments < Base
    INSERT_BATCH_SIZE = 2_000
    EXIT_STAGE = 3

    # Seeds the aggregate tables for any combined project that hasn't been seeded yet, so
    # enrolling a project after earlier nights were imported still merges across imports.
    def prepare!
      project_source.enrollments_combined.
        where(data_source_id: importer_log.data_source_id, ProjectID: combined_project_ids).
        find_each(&:seed_aggregated_enrollments!)
    end

    def aggregate!
      project_ids = combined_project_ids
      return unless project_ids.any?

      mark_incoming_data_as_do_not_import
      @group_members = {}

      # Combine enrollments from the import data source
      #
      # NOTE: this operates on a single client at a single project, so there should be no overlapping enrollments
      # This will loop through all enrollments for a client and send back to the import tables any that overlap the import range
      # in an aggregated form.
      #
      project_ids.each do |project_id|
        enrollment_batch = []
        exit_batch = []
        # Process the clients in the project
        personal_ids = enrollment_scope(project_id: project_id).distinct.pluck(:PersonalID)
        personal_ids.each do |personal_id|
          last_enrollment = nil # The enrollment from the previous iteration (or nil for the first)
          active_enrollment = nil # The first enrollment in the current set pf contiguous enrollments
          group_members = [] # Every enrollment in the current set of contiguous enrollments
          enrollment_scope(project_id: project_id).
            where(PersonalID: personal_id).
            preload(:exit).
            order(EntryDate: :asc, id: :asc).
            each do |enrollment|
              if enrollment.exit.blank?
                # Pass through any open enrollments
                enrollment_batch << new_enrollment_from_enrollment(enrollment) if enrollment_during_date_range?(enrollment.EntryDate)
                record_group(personal_id, [enrollment])
                next
              elsif last_enrollment.blank?
                # First enrollment enrollment with an exit
                active_enrollment = enrollment
                group_members = [enrollment]
              elsif enrollment.EntryDate != last_enrollment.exit.ExitDate
                # Non-contiguous enrollment, so close the current active enrollment, and start a new one
                if enrollment_during_date_range?(active_enrollment.EntryDate, last_enrollment.exit.ExitDate)
                  enrollment_batch << new_enrollment_from_enrollment(active_enrollment)
                  exit_batch << new_exit_for_enrollment(last_enrollment.exit, active_enrollment)
                end

                record_group(personal_id, group_members)
                active_enrollment = enrollment
                group_members = [enrollment]
              else
                group_members << enrollment
              end
              last_enrollment = enrollment
            end
          record_group(personal_id, group_members)
          # Emit the remaining in-process enrollment
          if active_enrollment && enrollment_during_date_range?(active_enrollment.EntryDate, last_enrollment.exit.ExitDate)
            enrollment_batch << new_enrollment_from_enrollment(active_enrollment)
            exit_batch << new_exit_for_enrollment(last_enrollment.exit, active_enrollment)
          end
        end

        # These are imported into the staging table, there is no uniqueness constraint, and existing data is marked as don't import
        # thus no need to check conflict targets
        enrollment_destination.import(enrollment_batch)
        exit_destination.import(exit_batch)
      end

      reassign_related_records!
    end

    # Staged rows that reference a combined-project enrollment follow the surviving enrollment of its group:
    # - On the surviving enrollment, keep everything except exit-stage (DataCollectionStage 3) rows when the
    #   group's final enrollment differs.
    # - On the final enrollment, keep only exit-stage rows, re-pointed to the surviving enrollment.
    # - On any other member, or an enrollment that isn't a known group member, drop.
    # Dropping applies to every file by design: Events, Assessments, CurrentLivingSituation, and Services on
    # other members are removed, not moved to the surviving enrollment.
    # After ingest, a staged exit-stage row on the surviving enrollment replaces any other live exit-stage
    # row on it in that file (see after_ingest!).
    # Built for HMIS installations that run a shelter as ES Entry/Exit where ES NbN fits, creating a one-day
    # enrollment for each night a client stays instead of a service per night. Service
    # history for Entry/Exit projects comes from entry and exit dates, so dropping Services is safe there.
    # ES NbN service history comes from Services, so a combined NbN stay keeps only its first enrollment's
    # bed nights.
    # @return [Hash{String => Hash{Symbol => Integer}}] counts keyed by staged class basename
    private def reassign_related_records!
      related_classes.each_with_object({}) do |(file_name, klass), results|
        counts = { dropped: 0, repointed: 0 }
        scope = klass.where(importer_log_id: importer_log.id, data_source_id: importer_log.data_source_id).
          should_import.
          where(EnrollmentID: combined_enrollment_ids)
        scope.find_in_batches(batch_size: INSERT_BATCH_SIZE) do |batch|
          drop_ids = []
          repoint = []
          batch.each do |row|
            case related_row_action(klass, row)
            when :drop then drop_ids << row.id
            when :repoint then repoint << row
            end
          end
          klass.where(id: drop_ids).update_all(should_import: false) if drop_ids.any?
          repoint_to_surviving_enrollment(klass, repoint) if repoint.any?
          counts[:dropped] += drop_ids.size
          counts[:repointed] += repoint.size
        end
        next if counts.values.all?(&:zero?)

        Rails.logger.info("Enrollment aggregation, #{klass.name.demodulize}: #{counts}")
        # Nested under the file's entry so importer_log.summary stays keyed by file name only.
        importer_log.summary[file_name]['enrollment_aggregation'] = counts.stringify_keys
        results[klass.name.demodulize] = counts
      end
    end

    def after_ingest!
      remove_superseded_exit_stage_records!
    end

    # When an import lands an exit-stage row on an enrollment, any other live exit-stage
    # row on that enrollment in the same file is replaced by it. Joining through the landed rows means the
    # old row is only removed once its replacement is in the warehouse.
    # Counts are also recorded under the file's `enrollment_aggregation` summary entry as `superseded`.
    # @return [Hash{String => Integer}] soft-deleted row counts keyed by staged class basename
    def remove_superseded_exit_stage_records!
      related_classes.each_with_object({}) do |(file_name, klass), results|
        next unless klass.column_names.include?('DataCollectionStage')

        warehouse = klass.warehouse_class
        staged_keys = klass.where(importer_log_id: importer_log.id, data_source_id: importer_log.data_source_id).
          should_import.
          where(DataCollectionStage: EXIT_STAGE, EnrollmentID: combined_enrollment_ids).
          select(klass.hud_key)
        landed = warehouse.where(data_source_id: importer_log.data_source_id, klass.hud_key => staged_keys)
        removed = warehouse.
          where(data_source_id: importer_log.data_source_id, DataCollectionStage: EXIT_STAGE, EnrollmentID: landed.select(:EnrollmentID)).
          where.not(klass.hud_key => staged_keys).
          update_all(DateDeleted: Time.current, source_hash: nil)
        next if removed.zero?

        Rails.logger.info("Enrollment aggregation, #{klass.name.demodulize}: removed #{removed} superseded exit-stage rows")
        aggregation_summary = importer_log.summary[file_name]['enrollment_aggregation'] ||= {}
        aggregation_summary['superseded'] = removed
        results[klass.name.demodulize] = removed
      end
    end

    # A vendor that sends a rolling window stops sending a surviving enrollment's night, and the records on it,
    # once the window starts after that night. The combined stay still overlaps the window, so ingest would
    # delete those records. A record on a surviving enrollment is kept while the file lacks the vendor enrollment
    # it came from: the group's final enrollment for an exit-stage row, the surviving enrollment for any other row.
    def narrow_deletable_scope(klass, scope)
      return scope unless related_classes.value?(klass)

      own_missing, final_missing = surviving_enrollments_missing_from_file
      return scope if own_missing.empty? && final_missing.empty?

      table = scope.arel_table
      enrollment_id = table[:EnrollmentID]
      keep = if klass.column_names.include?('DataCollectionStage')
        stage = Arel::Nodes::NamedFunction.new('COALESCE', [table[:DataCollectionStage], Arel::Nodes.build_quoted(0)])
        enrollment_id.in(own_missing).and(stage.not_eq(EXIT_STAGE)).
          or(enrollment_id.in(final_missing).and(stage.eq(EXIT_STAGE)))
      else
        enrollment_id.in(own_missing)
      end
      # IS NOT TRUE so a NULL EnrollmentID stays deletable.
      scope.where(Arel::Nodes::InfixOperation.new('IS NOT', Arel::Nodes::Grouping.new(keep), Arel.sql('TRUE')))
    end

    # @return [Array(Array<String>, Array<String>)] staged surviving enrollment IDs whose own vendor enrollment
    #   is not in the file, and those whose group's final vendor enrollment is not in the file
    private def surviving_enrollments_missing_from_file
      @surviving_enrollments_missing_from_file ||= find_surviving_enrollments_missing_from_file
    end

    private def find_surviving_enrollments_missing_from_file
      staged = enrollment_destination.where(importer_log_id: importer_log.id, data_source_id: importer_log.data_source_id)
      surviving = staged.where(source_type: enrollment_source.name)
      surviving_ids = surviving.pluck(:EnrollmentID)
      return [[], []] if surviving_ids.empty?

      staged_exits = exit_destination.
        where(importer_log_id: importer_log.id, data_source_id: importer_log.data_source_id, source_type: exit_source.name)
      final_exits = exit_source.where(id: staged_exits.select(:source_id))
      final_by_exit = final_exits.pluck(:id, :EnrollmentID).to_h
      final_by_surviving = staged_exits.pluck(:EnrollmentID, :source_id).to_h { |surviving_id, exit_id| [surviving_id, final_by_exit[exit_id]] }

      from_file = staged.where.not(source_type: enrollment_source.name)
      in_file = from_file.where(EnrollmentID: surviving.select(:EnrollmentID)).pluck(:EnrollmentID).to_set |
        from_file.where(EnrollmentID: final_exits.select(:EnrollmentID)).pluck(:EnrollmentID)

      [
        surviving_ids.reject { |id| in_file.include?(id) },
        surviving_ids.reject { |id| in_file.include?(final_by_surviving[id] || id) },
      ]
    end

    private def combined_enrollment_ids
      enrollment_source.
        where(data_source_id: importer_log.data_source_id, ProjectID: combined_project_ids).
        select(:EnrollmentID)
    end

    private def record_group(personal_id, members)
      return if members.empty?

      surviving = members.first.EnrollmentID
      final = members.last.EnrollmentID
      members.each do |member|
        @group_members[[personal_id, member.EnrollmentID]] = { surviving: surviving, final: final }
      end
    end

    private def related_classes
      excluded = [enrollment_destination, exit_destination]
      self.class.importable_files(@current_version).select do |_file_name, klass|
        !excluded.include?(klass) && klass.column_names.include?('EnrollmentID')
      end
    end

    private def related_row_action(klass, row)
      group = @group_members[[row.PersonalID, row.EnrollmentID]]
      return :drop if group.nil?

      exit_stage = klass.column_names.include?('DataCollectionStage') && row.DataCollectionStage.to_i == EXIT_STAGE
      if row.EnrollmentID == group[:surviving]
        exit_stage && group[:surviving] != group[:final] ? :drop : :keep
      elsif row.EnrollmentID == group[:final]
        exit_stage ? :repoint : :drop
      else
        :drop
      end
    end

    private def repoint_to_surviving_enrollment(klass, rows)
      rows.each do |row|
        row.EnrollmentID = @group_members.fetch([row.PersonalID, row.EnrollmentID])[:surviving]
        row.set_source_hash
      end
      klass.import(
        rows,
        on_duplicate_key_update: {
          conflict_target: conflict_target(klass),
          columns: [:EnrollmentID, :source_hash],
        },
      )
    end

    # Only send back the aggregated enrollments that overlap with the range specified
    def enrollment_during_date_range?(entry_date, exit_date = nil)
      exit_date ||= Date.current
      date_range.range.overlaps?(entry_date..exit_date)
    end

    def enrollment_scope(project_id:)
      enrollment_source.where(data_source_id: importer_log.data_source_id, ProjectID: project_id)
    end

    def new_enrollment_from_enrollment(source)
      source_data = source.slice(enrollment_destination.hmis_structure.keys)
      new_enrollment = enrollment_destination.new(
        source_data.merge(
          source_type: source.class.name,
          source_id: source.id,
          data_source_id: source.data_source_id,
          importer_log_id: importer_log.id,
          pre_processed_at: Time.current,
        ),
      )
      new_enrollment.set_source_hash

      new_enrollment
    end

    def new_exit_for_enrollment(source, enrollment)
      source_data = source.slice(exit_destination.hmis_structure.keys)
      new_exit = exit_destination.new(
        source_data.merge(
          source_type: source.class.name,
          source_id: source.id,
          data_source_id: source.data_source_id,
          EnrollmentID: enrollment.EnrollmentID,
          importer_log_id: importer_log.id,
          pre_processed_at: Time.current,
        ),
      )
      new_exit.set_source_hash

      new_exit
    end

    def mark_incoming_data_as_do_not_import
      project_ids = combined_project_ids
      enrollment_destination.where(ProjectID: project_ids, importer_log_id: importer_log.id).
        update_all(should_import: false)

      e_t = enrollment_destination.arel_table
      exit_destination.joins(:enrollment).where(
        e_t[:ProjectID].in(project_ids),
        importer_log_id: importer_log.id,
      ).update_all(should_import: false)
    end

    # Remove any existing data that is covered by this import, but not included in the incoming data
    def remove_deleted_overlapping_data!
      project_ids = mirrored_project_ids

      ex_t = exit_source.arel_table

      incoming_enrollment_keys = enrollment_destination.where(
        ProjectID: project_ids,
        data_source_id: importer_log.data_source_id,
        importer_log_id: importer_log.id,
      ).pluck(:EnrollmentID, :PersonalID)
      incoming_exit_ids = exit_destination.where(
        EnrollmentID: incoming_enrollment_keys.map(&:first),
        data_source_id: importer_log.data_source_id,
        importer_log_id: importer_log.id,
      ).pluck(:ExitID)

      enrollments_to_delete = enrollment_source.where(
        ProjectID: project_ids,
        data_source_id: importer_log.data_source_id,
      ).open_during_range(date_range.range).
        where.not(EnrollmentID: incoming_enrollment_keys.map(&:first)).
        pluck(:id)
      # The aggregated unique key includes PersonalID, so a row whose PersonalID
      # changed upstream is a stale duplicate of an incoming enrollment, not a match.
      # Its exit still carries the old PersonalID until copy_incoming_data! runs,
      # so it can look closed; don't limit this to rows open during the range.
      enrollments_to_delete |= enrollment_source.where(
        ProjectID: project_ids,
        data_source_id: importer_log.data_source_id,
        EnrollmentID: incoming_enrollment_keys.map(&:first),
      ).where.not([:EnrollmentID, :PersonalID] => incoming_enrollment_keys).
        pluck(:id)
      exits_to_delete = enrollment_source.where(
        ProjectID: project_ids,
        data_source_id: importer_log.data_source_id,
      ).open_during_range(date_range.range).
        where.not(ex_t[:ExitID].in(incoming_exit_ids)).
        references(:exit).
        pluck(ex_t[:id]).compact

      enrollment_source.where(id: enrollments_to_delete).delete_all if enrollments_to_delete.any?
      exit_source.where(id: exits_to_delete).delete_all if exits_to_delete.any?
    end

    def copy_incoming_data!
      project_ids = mirrored_project_ids
      enrollment_destination.where(ProjectID: project_ids, importer_log_id: importer_log.id).
        find_in_batches do |batch|
          enrollments_batch = []
          batch.each do |enrollment|
            enrollments_batch << enrollment_source.new_from(enrollment)
          end
          enrollment_source.import_aggregated(enrollments_batch) if enrollments_batch.any?
        end

      exit_destination.joins(:enrollment).where(importer_log_id: importer_log.id).
        merge(enrollment_destination.where(ProjectID: project_ids, importer_log_id: importer_log.id)).
        find_in_batches do |batch|
          exits_batch = []
          batch.each do |exit_row|
            exits_batch << exit_source.new_from(exit_row)
          end
          exit_source.import_aggregated(exits_batch) if exits_batch.any?
        end
    end

    def rebuild_warehouse_data
      dest_clients = GrdaWarehouse::Hud::Client.destination.joins(:source_enrollments).
        merge(
          GrdaWarehouse::Hud::Enrollment.where(
            data_source_id: importer_log.data_source_id,
            ProjectID: combined_project_ids,
          ),
        ).distinct.pluck(:id)

      # Mark all of these clients as needing a full rebuild so we don't end up with thousands of service history services
      GrdaWarehouse::Hud::Client.where(id: dest_clients).
        each(&:invalidate_service_history)
      GrdaWarehouse::Tasks::ServiceHistory::Add.new.run!
    end

    def combined_project_ids
      project_source.enrollments_combined.
        where(data_source_id: importer_log.data_source_id).
        where(ProjectID: enrollment_destination.where(importer_log_id: importer_log.id).select(:ProjectID)).
        pluck(:ProjectID)
    end

    # Projects whose aggregate rows track incoming data: combined projects, plus projects turned off
    # after an earlier run, so their rows are current if combining is turned back on.
    private def mirrored_project_ids
      incoming = enrollment_destination.where(importer_log_id: importer_log.id).select(:ProjectID)
      combined_project_ids | enrollment_source.where(data_source_id: importer_log.data_source_id, ProjectID: incoming).distinct.pluck(:ProjectID)
    end

    def project_source
      GrdaWarehouse::Hud::Project
    end

    def enrollment_source
      HmisCsvImporter::Aggregated::Enrollment
    end

    def exit_source
      HmisCsvImporter::Aggregated::Exit
    end

    def enrollment_destination
      importable_file_class('Enrollment')
    end

    def exit_destination
      importable_file_class('Exit')
    end

    def self.description
      'Replace multiple contiguous enrollments (the next entry falls immediately after the previous exit) with a single enrollment. NOTE: enrollments are only combined for projects that have been enabled from the project edit page.'
    end

    def self.enable
      {
        import_aggregators: {
          'Enrollment': ['HmisCsvImporter::Aggregated::CombineEnrollments'],
        },
      }
    end
  end
end
