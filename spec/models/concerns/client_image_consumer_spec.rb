###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ClientImageConsumer, type: :model do
  describe '#image on a destination client' do
    let!(:client) { create :grda_warehouse_hud_client }
    let!(:project) { create :hud_project }

    def create_headshot(**attrs)
      # The factory resets tag_list from its tags transient on create, so tag afterward
      file = create :client_file, client: client, **attrs
      file.tag_list.add('Client Headshot')
      file.save!
      file
    end

    it 'returns an uploaded headshot' do
      headshot = create_headshot

      expect(client.image).to eq(headshot.as_thumb)
    end

    it 'ignores a confidential headshot' do
      create_headshot(confidential: true, data_source: project.data_source)

      expect(client.image).to eq(client.class.no_image_on_file_image)
    end

    it 'falls back to the newest non-confidential headshot' do
      public_headshot = create_headshot
      # A PDF has no thumbnail, so picking this file would yield the no-image placeholder
      pdf = Rack::Test::UploadedFile.new('spec/fixtures/files/test.pdf', 'application/pdf')
      create_headshot(confidential: true, data_source: project.data_source, client_file: pdf)

      expect(client.image).to eq(public_headshot.as_thumb)
    end
  end

  describe '#image with an ETO-sourced headshot' do
    let!(:warehouse_client) { create :warehouse_client }
    let(:source) { warehouse_client.source }
    let(:first_image) { 'first-eto-image' * 10 }
    let(:second_image) { 'second-eto-image' * 10 }
    let(:eto_api) { instance_double(EtoApi::Base, connect: nil) }

    before do
      allow(Rails.env).to receive(:production?).and_return(true)
      allow(GrdaWarehouse::Config).to receive(:get).and_call_original
      allow(GrdaWarehouse::Config).to receive(:get).with(:eto_api_available).and_return(true)
      allow(EtoApi::Base).to receive(:api_configs).and_return('eto' => { 'data_source_id' => source.data_source_id })
      allow(EtoApi::Base).to receive(:new).with(api_connection: 'eto').and_return(eto_api)
      allow(eto_api).to receive(:client_image).and_return(first_image, second_image)
      GrdaWarehouse::EtoQaaws::ClientLookup.create!(
        client_id: source.id,
        data_source_id: source.data_source_id,
        enterprise_guid: 'guid',
        site_id: 1,
        subject_id: 2,
        participant_site_identifier: 3,
      )
    end

    # A fresh lookup per render, as each page request would do
    def render_image
      GrdaWarehouse::Hud::Client.find(warehouse_client.destination_id).image
    end

    def cache_files
      GrdaWarehouse::ClientFile.where(client_id: source.id, name: 'Client Headshot Cache')
    end

    it 'fetches from ETO once and caches the image on the source client' do
      expect(render_image).to eq(first_image)
      expect(eto_api).to have_received(:client_image).once
      expect(cache_files.map { |f| f.client_file.download }).to eq([first_image])
    end

    it 'serves a cache under a day old without calling ETO again' do
      render_image

      expect(render_image).to eq(first_image)
      expect(eto_api).to have_received(:client_image).once
    end

    it 'serves a fresh cache written in the evening (after midnight UTC)' do
      evening = Time.zone.local(2026, 12, 1, 20, 30)

      travel_to(evening) do
        render_image

        expect(render_image).to eq(first_image)
      end
      expect(eto_api).to have_received(:client_image).once
    end

    it 'replaces a cache older than a day with a fresh ETO image' do
      render_image

      travel 25.hours do
        expect(render_image).to eq(second_image)
      end
      expect(eto_api).to have_received(:client_image).twice
      expect(cache_files.map { |f| f.client_file.download }).to eq([second_image])
    end

    it 'keeps a fresh cache that another request wrote while this one was fetching from ETO' do
      render_image
      original_blob_id = cache_files.sole.client_file.blob.id

      # This request found no cache, fetched from ETO, and now tries to write
      source.send(:persist_local_client_image_cache, second_image)

      expect(cache_files.sole.client_file.blob.id).to eq(original_blob_id)
      expect(ActiveStorage::Blob.exists?(original_blob_id)).to be(true)
    end
  end
end
