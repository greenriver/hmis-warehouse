###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::WarehouseReports::ExpiringConsent, type: :model do
  let(:tag) { create(:coc_roi_tag) }
  let(:today) { Date.current }
  let(:report) { described_class.new }
  let(:roi_model) { 'explicit' }

  # A non-leap date keeps `+ 1.year` math exact.
  around { |example| travel_to(Date.new(2026, 6, 15)) { example.run } }
  after { GrdaWarehouse::Config.invalidate_cache }
  before do
    GrdaWarehouse::Config.first_or_create.update!(release_duration: release_duration, roi_model: roi_model)
    GrdaWarehouse::Config.invalidate_cache
  end

  # Callbacks would sync the client and rebuild its ROI; these examples set the ROI rows directly.
  def consent_file(signed_on: nil, uploaded_on: today, confirmed: false, expires_on: nil, revoked_at: nil, confidential: false, client: create(:grda_warehouse_hud_client))
    create(
      :client_file,
      client: client,
      tags: [tag],
      callbacks_skipped: true,
      consent_form_signed_on: signed_on,
      consent_form_confirmed: confirmed,
      expiration_date: expires_on,
      consent_revoked_at: revoked_at,
      confidential: confidential,
      data_source_id: client.data_source_id,
      created_at: uploaded_on,
    )
  end

  def roi(client, status: 'full', starts_at: today - 3.months, expires_at: today + 9.months)
    create(:client_roi_authorization, destination_client: client, status: status, starts_at: starts_at, expires_at: expires_at)
  end

  def ids(rows) = rows.map(&:client_id)

  # A client whose active full release has no start date, granted by an unsigned form uploaded at `uploaded_at`.
  def client_with_undated_release(linked: true, expires_at: nil, uploaded_at: today - 1.month)
    granting = consent_file(uploaded_on: uploaded_at, confirmed: true, expires_on: expires_at)
    granting.client.update_column(:consent_form_id, granting.id) if linked
    roi(granting.client, starts_at: nil, expires_at: expires_at)
    granting.client
  end

  shared_examples 'dates an undated release by its granting form upload' do
    let(:form_expiry) { today + 1.year }
    let(:granting_upload) { (today - 1.month).in_time_zone.change(hour: 21) }

    it 'hides a form signed on the day the granting form was uploaded' do
      client = client_with_undated_release(expires_at: form_expiry, uploaded_at: granting_upload)
      consent_file(client: client, signed_on: granting_upload.to_date, expires_on: form_expiry)

      expect(report.unconfirmed).to eq([])
    end

    it 'lists a form signed the day after the granting form was uploaded' do
      client = client_with_undated_release(expires_at: form_expiry, uploaded_at: granting_upload)
      consent_file(client: client, signed_on: granting_upload.to_date + 1.day, expires_on: form_expiry)

      expect(report.unconfirmed.map { |row| [row.client_id, row.signed_on] }).to eq([[client.id, granting_upload.to_date + 1.day]])
    end

    it 'hides every form when no granting form is linked' do
      client = client_with_undated_release(linked: false, expires_at: form_expiry)
      consent_file(client: client, signed_on: today - 1.week, expires_on: form_expiry)

      expect(report.unconfirmed).to eq([])
    end
  end

  context "with release_duration 'One Year'" do
    let(:release_duration) { 'One Year' }

    # Time is frozen, so the update order is set explicitly.
    def touch_file(file, updated_at)
      file.update_column(:updated_at, updated_at)
      file
    end

    it 'counts unconfirmed forms signed on or after the start of the window' do
      boundary = consent_file(signed_on: today - 1.year, confidential: true)
      consent_file(signed_on: today - 1.year - 1.day)
      consent_file(signed_on: today - 1.month, confirmed: true)
      consent_file(signed_on: today - 1.month, revoked_at: today - 1.day)
      consent_file(signed_on: today - 1.month, client: create(:grda_warehouse_hud_client, data_source: create(:source_data_source)))

      expect(ids(report.unconfirmed)).to contain_exactly(boundary.client_id)
    end

    it 'dates unsigned forms by their upload date' do
      boundary = consent_file(uploaded_on: today - 1.year)
      recent = consent_file(uploaded_on: today - 1.month)
      consent_file(uploaded_on: today - 1.year - 1.day)

      expect(report.unconfirmed).to eq(
        [
          described_class::Row.new(client_id: boundary.client_id, signed_on: nil, uploaded_on: today - 1.year, expires_on: today),
          described_class::Row.new(client_id: recent.client_id, signed_on: nil, uploaded_on: today - 1.month, expires_on: today - 1.month + 1.year),
        ],
      )
    end

    it 'lists a renewal only when it is newer than the active release' do
      newer = consent_file(signed_on: today - 1.month)
      roi(newer.client)
      same_day = consent_file(signed_on: today - 3.months)
      roi(same_day.client)
      unsigned = consent_file(uploaded_on: today - 1.month)
      roi(unsigned.client)

      expect(ids(report.unconfirmed)).to contain_exactly(newer.client_id, unsigned.client_id)
    end

    it 'uses the newest unconfirmed form for a client' do
      client = create(:grda_warehouse_hud_client)
      touch_file(consent_file(client: client, signed_on: today - 1.month), 5.days.ago)
      touch_file(consent_file(client: client, signed_on: today - 2.months), 2.days.ago)

      expect(report.unconfirmed.map(&:signed_on)).to eq([today - 1.month])
    end

    it 'omits a client whose newest consent form is revoked' do
      revoked = touch_file(consent_file(signed_on: today - 1.month, confirmed: true, revoked_at: today - 2.days), 2.days.ago).client
      touch_file(consent_file(client: revoked, signed_on: today - 2.months), 5.days.ago)
      live = consent_file(signed_on: today - 1.month).client

      expect(ids(report.unconfirmed)).to eq([live.id])
    end

    it 'lists a client again when a form is uploaded after the revocation' do
      client = touch_file(consent_file(signed_on: today - 2.months), 5.days.ago).client
      touch_file(consent_file(client: client, signed_on: today - 1.month, confirmed: true, revoked_at: today - 3.days), 3.days.ago)
      touch_file(consent_file(client: client, signed_on: today - 1.week), 1.day.ago)

      expect(report.unconfirmed.map { |row| [row.client_id, row.signed_on] }).to eq([[client.id, today - 1.week]])
    end

    it 'lists active releases expiring in the next 30 days' do
      today_roi = roi(create(:grda_warehouse_hud_client), expires_at: today)
      last_day_roi = roi(create(:grda_warehouse_hud_client), expires_at: today + 29.days)
      roi(create(:grda_warehouse_hud_client), expires_at: today + 30.days)
      roi(create(:grda_warehouse_hud_client), expires_at: today - 1.day)
      roi(create(:grda_warehouse_hud_client), status: 'revoked', expires_at: today + 5.days)

      expect(report.expiring.map { |row| [row.client_id, row.expires_on] }).to eq(
        [
          [today_roi.destination_client_id, today],
          [last_day_roi.destination_client_id, today + 29.days],
        ],
      )
    end

    it 'skips rows for deleted clients' do
      deleted = consent_file(signed_on: today - 1.month).client
      roi(deleted, starts_at: today - 1.year, expires_at: today + 5.days)
      live = consent_file(signed_on: today - 1.month).client
      roi(live, starts_at: today - 1.year, expires_at: today + 5.days)
      # `destroy` deletes the ROI rows; a bulk soft delete such as a merge leaves them until the next rebuild.
      deleted.update_column(GrdaWarehouse::Hud::Client.paranoia_column, Time.current)

      expect(ids(report.expiring)).to eq([live.id])
      expect(ids(report.unconfirmed)).to eq([live.id])
    end

    it 'lists consent that expired within the last 180 days' do
      yesterday = consent_file(signed_on: today - 1.year - 1.day, confirmed: true)
      boundary = consent_file(signed_on: today - 1.year - 180.days, confirmed: true)
      consent_file(signed_on: today - 1.year - 181.days, confirmed: true)
      renewed = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client
      consent_file(client: renewed, signed_on: today - 1.month, confirmed: true)
      released = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client
      roi(released)
      consent_file(signed_on: today - 1.year, confirmed: true)

      expect(report.expired.map { |row| [row.client_id, row.expires_on] }).to contain_exactly(
        [yesterday.client_id, today - 1.day],
        [boundary.client_id, today - 180.days],
      )
    end

    it 'reads only confirmed forms and skips clients whose newest form is revoked' do
      with_unconfirmed = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client
      consent_file(client: with_unconfirmed, signed_on: today - 1.month)
      newest_revoked = touch_file(consent_file(signed_on: today - 1.year - 1.day, confirmed: true), 3.days.ago).client
      touch_file(consent_file(client: newest_revoked, signed_on: today - 1.month, confirmed: false, revoked_at: today - 1.day), 1.day.ago)

      expect(ids(report.expired)).to contain_exactly(with_unconfirmed.id)
    end

    it 'lists a client whose revoked form was superseded by a newer expired form' do
      superseded = consent_file(signed_on: today - 2.years, confirmed: true, revoked_at: today - 1.year)
      touch_file(superseded, 5.days.ago)
      touch_file(consent_file(client: superseded.client, signed_on: today - 1.year - 1.day, confirmed: true), 1.day.ago)

      expect(report.expired.map { |row| [row.client_id, row.expires_on] }).to contain_exactly([superseded.client_id, today - 1.day])
    end

    it 'lists consent that expired the day before a leap day' do
      report = described_class.new(date: Date.new(2028, 2, 29))
      edge = consent_file(signed_on: Date.new(2027, 2, 28), confirmed: true)

      expect(report.expired.map { |row| [row.client_id, row.expires_on] }).to contain_exactly([edge.client_id, Date.new(2028, 2, 28)])
    end

    it 'leaves out revoked clients and clients with another active release' do
      revoked = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client
      roi(revoked, status: 'revoked', starts_at: nil, expires_at: nil)
      partial = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client
      roi(partial, status: 'partial')
      lapsed = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client
      roi(lapsed, starts_at: today - 1.year - 1.day, expires_at: today - 1.day)

      expect(ids(report.expired)).to contain_exactly(lapsed.id)
    end

    context 'with implied consent' do
      let(:roi_model) { 'implicit' }

      it 'lists a lapsed client whose only active release is implied consent' do
        implied = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client
        roi(implied, status: 'partial', starts_at: nil, expires_at: nil)
        lapsed_full = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client
        roi(lapsed_full, starts_at: today - 1.year - 1.day, expires_at: today - 1.day)

        expect(ids(report.expired)).to contain_exactly(implied.id, lapsed_full.id)
      end
    end

    it 'combines client ids across sections' do
      both = consent_file(signed_on: today - 1.month).client
      roi(both, starts_at: today - 1.year, expires_at: today + 5.days)
      lapsed = consent_file(signed_on: today - 1.year - 1.day, confirmed: true).client

      expect(report.client_ids).to contain_exactly(both.id, lapsed.id)
    end
  end

  context "with release_duration 'Use Expiration Date'" do
    let(:release_duration) { 'Use Expiration Date' }

    include_examples 'dates an undated release by its granting form upload'

    it 'counts unconfirmed forms by their expiration date' do
      expires_today = consent_file(signed_on: today - 1.month, expires_on: today)
      undated = consent_file(signed_on: today - 1.month)
      unsigned = consent_file(uploaded_on: today - 1.month, expires_on: today + 10.days)
      consent_file(signed_on: today - 1.month, expires_on: today - 1.day)
      consent_file(uploaded_on: today - 1.month)

      expect(ids(report.unconfirmed)).to contain_exactly(expires_today.client_id, undated.client_id, unsigned.client_id)
    end

    it 'lists consent that expired within the last 180 days by expiration date' do
      yesterday = consent_file(signed_on: today - 1.year, expires_on: today - 1.day, confirmed: true)
      consent_file(signed_on: today - 1.year, expires_on: today - 181.days, confirmed: true)
      undated = build(
        :client_file,
        client: create(:grda_warehouse_hud_client),
        tags: [tag],
        callbacks_skipped: true,
        consent_form_signed_on: today - 1.year,
        consent_form_confirmed: true,
      )
      undated.tag_list = [tag.name]
      undated.save!(validate: false)

      expect(report.expired.map { |row| [row.client_id, row.expires_on] }).to eq([[yesterday.client_id, today - 1.day]])
    end
  end

  context "with release_duration 'Two Years'" do
    let(:release_duration) { 'Two Years' }

    it 'lists forms by a two-year period in both sections' do
      unconfirmed = consent_file(signed_on: today - 13.months)
      expired = consent_file(signed_on: today - 25.months, confirmed: true)

      expect(report.unconfirmed.map { |row| [row.client_id, row.expires_on] }).to eq([[unconfirmed.client_id, today - 13.months + 2.years]])
      expect(report.expired.map { |row| [row.client_id, row.expires_on] }).to eq([[expired.client_id, today - 25.months + 2.years]])
    end
  end

  context 'with an unrecognized release_duration' do
    let(:release_duration) { 'One Year' }

    it 'refuses to build the report' do
      GrdaWarehouse::Config.first.update_column(:release_duration, 'Bogus')
      GrdaWarehouse::Config.invalidate_cache

      expect { described_class.new }.to raise_error(/Unknown Release Duration/)
    end
  end

  context "with release_duration 'Indefinite'" do
    let(:release_duration) { 'Indefinite' }

    include_examples 'dates an undated release by its granting form upload' do
      let(:form_expiry) { nil }
    end

    it 'counts every unconfirmed form and never expires consent' do
      old = consent_file(uploaded_on: today - 10.years)
      consent_file(signed_on: today - 10.years, confirmed: true)

      expect(report.unconfirmed.map { |row| [row.client_id, row.expires_on] }).to eq([[old.client_id, nil]])
      expect(report.expired).to eq([])
    end
  end
end
