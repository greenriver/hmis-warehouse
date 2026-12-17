###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Reads consent files and ROI authorizations rather than the client's consent columns, which the
# ROI rebuild clears whenever a client has no release.
module GrdaWarehouse::WarehouseReports
  class ExpiringConsent
    Row = Data.define(:client_id, :signed_on, :uploaded_on, :expires_on)

    EXPIRING_WINDOW = 30.days
    EXPIRED_WINDOW = 180.days
    RELEASE_DURATIONS = ['One Year', 'Two Years', 'Use Expiration Date', 'Indefinite'].freeze
    FILE_COLUMNS = [:id, :client_id, :consent_form_signed_on, :expiration_date, :created_at].freeze

    def initialize(date: Date.current)
      @date = date
      @release_duration = GrdaWarehouse::Hud::Client.release_duration
      raise "Unknown Release Duration: #{@release_duration.inspect}" unless @release_duration.in?(RELEASE_DURATIONS)
    end

    # Unconfirmed consent forms that would grant consent today if confirmed, one per client.
    # An unsigned form is dated by its upload.
    def unconfirmed
      @unconfirmed ||= begin
        files = consent_files.unconfirmed.where(consent_revoked_at: nil).where(unconfirmed_window_condition).select(*FILE_COLUMNS).to_a
        revoked = newest_form_revoked_client_ids(files.map(&:client_id).uniq)
        files.reject! { |file| revoked.include?(file.client_id) }
        renewal_starts = renewal_starts_for(files.map(&:client_id).uniq)
        candidates = files.filter_map do |file|
          effective_on = file.consent_form_signed_on || file.created_at.to_date
          expires_on = file.expiration_date_from(effective_on)
          next unless grantable?(file, expires_on)

          # A client with an active full release but no findable start date has nothing a form can renew.
          if renewal_starts.key?(file.client_id)
            starts_at = renewal_starts[file.client_id]
            next if starts_at.nil? || starts_at >= effective_on
          end

          row = Row.new(client_id: file.client_id, signed_on: file.consent_form_signed_on, uploaded_on: file.created_at.to_date, expires_on: expires_on)
          [effective_on, row]
        end
        sorted(candidates.group_by { |_, row| row.client_id }.values.map { |pairs| pairs.max_by(&:first).last })
      end
    end

    def expiring
      @expiring ||= sorted(
        destination_rois.active(@date).
          where(expires_at: @date...(@date + EXPIRING_WINDOW)).
          pluck(:destination_client_id, :expires_at).
          map { |client_id, expires_at| Row.new(client_id: client_id, signed_on: nil, uploaded_on: nil, expires_on: expires_at) },
      )
    end

    # Clients whose latest confirmed consent expired within the window and who have no other release.
    def expired
      @expired ||= begin
        return [] if @release_duration == 'Indefinite'

        window_start = @date - EXPIRED_WINDOW
        confirmed = consent_files.confirmed
        latest = confirmed.where(client_id: confirmed.where(expired_window_condition(window_start)).select(:client_id)).
          select(*FILE_COLUMNS).
          group_by(&:client_id).
          transform_values { |files| files.filter_map(&:calculated_expiration_date).max }
        excluded = released_client_ids(latest.keys) | newest_form_revoked_client_ids(latest.keys)
        rows = latest.filter_map do |client_id, expires_on|
          next if expires_on.nil? || excluded.include?(client_id)
          next unless expires_on >= window_start && expires_on < @date

          Row.new(client_id: client_id, signed_on: nil, uploaded_on: nil, expires_on: expires_on)
        end
        sorted(rows)
      end
    end

    def client_ids
      (unconfirmed + expiring + expired).map(&:client_id).uniq
    end

    # Start date of each client's active full release. An undated release is dated by the upload of the
    # client's active consent form, as unsigned forms are.
    private def renewal_starts_for(client_ids)
      starts = active_full_rois.where(destination_client_id: client_ids).pluck(:destination_client_id, :starts_at).to_h
      undated_ids = starts.select { |_, starts_at| starts_at.nil? }.keys
      return starts if undated_ids.empty?

      uploads = GrdaWarehouse::Hud::Client.where(id: undated_ids).
        joins(:active_consent_form).
        pluck(:id, GrdaWarehouse::ClientFile.arel_table[:created_at])
      starts.merge(uploads.to_h { |client_id, created_at| [client_id, created_at.to_date] })
    end

    private def grantable?(file, expires_on)
      # Use Expiration Date with no date: a signed form is listed because it can be confirmed once a date is added. An unsigned one has nothing to date it.
      return file.consent_form_signed_on.present? if @release_duration == 'Use Expiration Date' && expires_on.nil?

      expires_on.nil? || expires_on >= @date
    end

    # Limits the file scan to clients with a file that could have expired inside the window.
    private def expired_window_condition(window_start)
      table = GrdaWarehouse::ClientFile.arel_table
      if @release_duration == 'Use Expiration Date'
        table[:expiration_date].between(window_start...@date)
      else
        period = GrdaWarehouse::Hud::Client.consent_validity_period
        # Inclusive: Date - 1.year maps Feb 29 to Feb 28, and expires_on < @date is enforced separately.
        table[:consent_form_signed_on].between((window_start - period)..(@date - period))
      end
    end

    # Loose prefilter: the upload cutoff is a day early so a time-zone difference on the boundary day
    # still reaches grantable?, which decides.
    private def unconfirmed_window_condition
      table = GrdaWarehouse::ClientFile.arel_table
      case @release_duration
      when 'Indefinite'
        return Arel.sql('TRUE')
      when 'Use Expiration Date'
        return table[:expiration_date].gteq(@date).
            or(table[:expiration_date].eq(nil).and(table[:consent_form_signed_on].not_eq(nil)))
      end

      cutoff = @date - GrdaWarehouse::Hud::Client.consent_validity_period
      table[:consent_form_signed_on].gteq(cutoff).
        or(table[:consent_form_signed_on].eq(nil).and(table[:created_at].gteq(cutoff - 1.day)))
    end

    # Under implied consent every client without a signed release holds an active partial ROI, so only
    # full releases count.
    private def released_client_ids(client_ids)
      rois = GrdaWarehouse::ClientRoiAuthorization
      active = GrdaWarehouse::Config.implied_consent? ? active_full_rois : rois.active(@date)
      revoked = rois.where(status: rois::REVOKED_STATUS)
      (
        active.where(destination_client_id: client_ids).pluck(:destination_client_id) +
        revoked.where(destination_client_id: client_ids).pluck(:destination_client_id)
      ).to_set
    end

    # A revoked newest form revokes consent under explicit ROI, where no revoked ROI row is written.
    private def newest_form_revoked_client_ids(client_ids)
      newest = consent_files.where(client_id: client_ids).
        select('DISTINCT ON (files.client_id) files.client_id, files.consent_revoked_at').
        reorder('files.client_id', updated_at: :desc, id: :desc)
      GrdaWarehouse::File.unscoped.from(newest, :files).where.not(consent_revoked_at: nil).pluck(:client_id).to_set
    end

    private def active_full_rois
      destination_rois.active(@date).where(status: GrdaWarehouse::ClientRoiAuthorization::FULL_STATUS)
    end

    private def destination_rois
      GrdaWarehouse::ClientRoiAuthorization.joins(:destination_client).merge(GrdaWarehouse::Hud::Client.destination)
    end

    private def consent_files
      GrdaWarehouse::ClientFile.consent_forms.where(client_id: GrdaWarehouse::Hud::Client.destination.select(:id))
    end

    private def sorted(rows)
      rows.sort_by { |row| [row.expires_on ? 0 : 1, row.expires_on || Date.new(0), row.client_id] }
    end
  end
end
