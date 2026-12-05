###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Reporting
  class Return < ReportingBase
    self.table_name = :warehouse_returns
    include ArelHelper
    include NotifierConfig

    def populate!
      setup_notifier('ReportingSetupJob')
      return unless enrollment_data(client_ids).exists?

      status = Reporting::Return.with_advisory_lock(Reporting::Housed::ADVISORY_LOCK_KEY, timeout_seconds: 0) do
        stays
        true
      end
      @notifier.ping('Skipping reporting database returns, already running') unless status
    end

    def service_data(enrollment_ids)
      GrdaWarehouse::ServiceHistoryService.where(service_history_enrollment_id: enrollment_ids).
        order(client_id: :asc, service_history_enrollment_id: :asc, date: :asc).
        where(date: (Reporting::MonthlyReports::Base.lookback_start..Date.current))
    end

    private def service_data_scope(c_ids)
      GrdaWarehouse::ServiceHistoryService.
        joins(service_history_enrollment: [:project, :organization, :client]).
        homeless.
        where(client_id: c_ids).
        where(date: (Reporting::MonthlyReports::Base.lookback_start..Date.current))
    end

    def enrollment_data(c_ids)
      GrdaWarehouse::ServiceHistoryEnrollment.entry.homeless.
        joins(:project, :organization, :client).
        where(client_id: c_ids).
        open_between(start_date: Reporting::MonthlyReports::Base.lookback_start, end_date: Date.current).
        with_service_between(
          start_date: Reporting::MonthlyReports::Base.lookback_start,
          end_date: Date.current,
          service_scope: service_data_scope(c_ids),
        )
    end

    # Collapse all days into consecutive stays
    def stays
      # The end result isn't huge, but we need to process this
      # in batches because the number of service records is.
      # It is safe to batch by client because this only cares about the client level detail
      self.class.where.not(client_id: client_ids).delete_all
      cache_client = GrdaWarehouse::Hud::Client.new
      client_race_scope_limit = GrdaWarehouse::Hud::Client.where(id: client_ids)
      added = 0
      client_ids.each_slice(1_000).with_index do |ids, i|
        # Only send notifications for every 25,000 or if we are on the last batch
        send_ping = (i % 25).zero? || ids.count < 1_000
        @notifier.ping("Return: Starting batch #{i + 1} in batches of 1,000, of #{client_ids.count} total clients") if send_ping
        batch_of_stays = []
        prior_day = nil
        start_date = nil
        end_date = nil
        length_of_stay = 0
        # get enrollments and non-changing data, index on enrollment_id
        enrollments = {}
        enrollment_data(ids).pluck(*enrollment_columns.values).each do |row|
          enrollments[row.first] = row_to_hash(row, enrollment_columns.keys)
        end

        # if we didn't find any enrollments in this batch, remove the batch's rows
        # left by earlier runs and skip it
        if enrollments.blank?
          self.class.where(client_id: ids).delete_all
          next
        end

        # create an array with a record for each enrollment that includes the first and last date seen
        service_data(enrollments.keys).pluck_in_batches(shs_columns.values, batch_size: 400_000) do |batch|
          batch.each do |row|
            day = row_to_hash(row, shs_columns.keys)
            day.merge!(enrollments[day[:service_history_enrollment_id]])

            # A stay ends when the client changes, the enrollment changes,
            # or there is a break of more than one day
            if prior_day.present? && stay_boundary?(prior_day, day)
              batch_of_stays << finalize_stay(
                prior_day,
                start_date: start_date,
                end_date: end_date,
                length_of_stay: length_of_stay,
                cache_client: cache_client,
                race_scope: client_race_scope_limit,
              )

              start_date = nil
              end_date = nil
              length_of_stay = 0
            end

            start_date ||= day[:date]
            end_date = day[:date]
            length_of_stay += 1
            prior_day = day
          end
        end

        # Ensure we save the final stay
        if prior_day.present?
          batch_of_stays << finalize_stay(
            prior_day,
            start_date: start_date,
            end_date: end_date,
            length_of_stay: length_of_stay,
            cache_client: cache_client,
            race_scope: client_race_scope_limit,
          )
        end

        transaction do
          self.class.where(client_id: ids).delete_all
          if batch_of_stays.any?
            # import is positional; finalize_stay guarantees every stay has the same key order
            headers = batch_of_stays.first.keys
            self.class.import(headers, batch_of_stays.map(&:values))
          end
          added += batch_of_stays.count
          if send_ping
            @notifier.ping("Return: Added #{added} returns")
            added = 0
          end
        end
      end
    end

    private def stay_boundary?(prior_day, day)
      new_client = prior_day[:client_id] != day[:client_id]
      new_enrollment = prior_day[:service_history_enrollment_id] != day[:service_history_enrollment_id]
      gap = prior_day[:date] < (day[:date] - 1.day)

      new_client || new_enrollment || gap
    end

    # Build the row for a finished stay from the stay's own data.
    # `date` is dropped because it doesn't exist in the table structure.
    private def finalize_stay(stay, start_date:, end_date:, length_of_stay:, cache_client:, race_scope:)
      race = cache_client.race_string(
        scope_limit: race_scope,
        destination_id: stay[:client_id],
      )

      stay.except(:date).merge(
        length_of_stay: length_of_stay,
        start_date: start_date,
        end_date: end_date,
        race: race,
      )
    end

    def enrollment_columns
      @enrollment_columns ||= {
        service_history_enrollment_id: she_t[:id],
        first_date_in_program: she_t[:first_date_in_program],
        last_date_in_program: she_t[:last_date_in_program],
        project_id: p_t[:id],
        hmis_project_id: p_t[:ProjectID],
        destination: she_t[:destination],
        project_name: confidentialized_project_name(she_t[:project_name]),
        organization_id: o_t[:id],
        unaccompanied_youth: she_t[:unaccompanied_youth],
        parenting_youth: she_t[:parenting_youth],
        woman: c_t[:Woman],
        man: c_t[:Man],
        culturallyspecific: c_t[:CulturallySpecific],
        differentidentity: c_t[:DifferentIdentity],
        nonbinary: c_t[:NonBinary],
        transgender: c_t[:Transgender],
        questioning: c_t[:Questioning],
        gendernone: c_t[:GenderNone],
      }.freeze
    end

    def shs_columns
      @shs_columns ||= {
        service_history_enrollment_id: shs_t[:service_history_enrollment_id],
        record_type: shs_t[:record_type],
        date: shs_t[:date],
        age: shs_t[:age],
        service_type: shs_t[:service_type],
        client_id: shs_t[:client_id],
        project_type: shs_t[:project_type],
      }.freeze
    end

    private def row_to_hash(row, keys)
      Hash[keys.zip(row)]
    end

    def client_ids
      @client_ids ||= Reporting::Housed.distinct.pluck(:client_id)
    end
  end
end
