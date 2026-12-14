###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ClientsController, '#edit merge page', type: :request do
  let(:destination_ds) { create(:destination_data_source) }
  let(:active_ds) { create(:visible_data_source) }
  let(:deleted_ds) { create(:visible_data_source) }
  let(:user) { create(:user) }

  let(:destination_client) { create(:hud_client, data_source_id: destination_ds.id) }
  let(:active_source) { create(:hud_client, FirstName: 'Amy', LastName: 'Adams', data_source_id: active_ds.id) }
  let(:deleted_source) { create(:hud_client, FirstName: 'Deleted', LastName: 'Client', data_source_id: deleted_ds.id) }

  before do
    user.legacy_roles << create(:can_edit_clients)
    user.legacy_roles << create(:role, can_view_clients: true, can_view_client_name: true)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: active_source.id, id_in_source: active_source.PersonalID)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: deleted_source.id, id_in_source: deleted_source.PersonalID)
    deleted_ds.destroy
    sign_in user
  end

  it 'does not render the split form when only one non-deleted-data-source client remains' do
    get edit_client_path(destination_client)

    expect(response.body).not_to include('splitButton')
    expect(response.body).not_to include('Deleted Client')
  end

  it 'renders the split form with the active client and per-category counts, once a second active source client is joined' do
    second_active_source = create(:hud_client, FirstName: 'Ben', LastName: 'Baker', data_source_id: active_ds.id)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: second_active_source.id, id_in_source: second_active_source.PersonalID)
    create(:grda_warehouse_client_notes_window_note, client_id: destination_client.id)

    get edit_client_path(destination_client)

    expect(response.body).to include('splitButton')
    expect(response.body).to include('Amy Adams')
    expect(response.body).to include('Ben Baker')
    expect(response.body).not_to include('Deleted Client')

    doc = Nokogiri::HTML(response.body)
    notes_row = doc.css('tr').find { |tr| tr.css('td').any? { |td| td.text.strip == 'Notes' } }
    expect(notes_row).to be_present
    expect(notes_row.at_css('td.text-right').text.strip).to eq('1')
  end
end

RSpec.describe ClientsController, '#unmerge', type: :request do
  let(:destination_ds) { create(:destination_data_source) }
  let(:source_ds) { create(:visible_data_source) }
  let(:user) { create(:user) }

  let(:destination_client) { create(:hud_client, data_source_id: destination_ds.id) }
  let(:source_a) { create(:hud_client, data_source_id: source_ds.id) }
  let(:source_b) { create(:hud_client, data_source_id: source_ds.id) }
  let!(:note) { create(:grda_warehouse_client_notes_window_note, client_id: destination_client.id) }
  let!(:client_file) { create(:client_file, client: destination_client) }

  before do
    user.legacy_roles << create(:can_edit_clients)
    user.legacy_roles << create(:role, can_view_clients: true, can_view_client_name: true)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: source_a.id, id_in_source: source_a.PersonalID)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: source_b.id, id_in_source: source_b.PersonalID)
    sign_in user
  end

  it 'splits off the selected source client, moving only the checked categories to the chosen receiver, via real form params' do
    patch(
      unmerge_client_path(destination_client),
      params: {
        grda_warehouse_hud_client: {
          unmerge: [source_a.id.to_s],
          receiver: source_a.id.to_s,
          item_categories: ['notes'],
        },
      },
    )

    expect(response).to redirect_to(edit_client_path(destination_client))
    new_destination = source_a.reload.destination_client
    expect(new_destination).to be_present
    expect(new_destination).not_to eq(destination_client)
    expect(note.reload.client_id).to eq(new_destination.id)
    expect(client_file.reload.client_id).to eq(destination_client.id)
    split = GrdaWarehouse::ClientSplitHistory.find_by!(split_into: new_destination.id)
    expect(split.split_by_user_id).to eq(user.id)
  end
end

RSpec.describe ClientsController, '#edit suggested matches', type: :request do
  let(:destination_ds) { create(:destination_data_source) }
  let(:active_ds) { create(:visible_data_source, short_name: 'ACTIVE') }
  let(:deleted_ds) { create(:visible_data_source, short_name: 'DELETED') }
  let(:user) { create(:user) }

  let(:destination_client) { create(:hud_client, data_source_id: destination_ds.id) }
  let(:own_source) { create(:hud_client, FirstName: 'Roberta', LastName: 'Smithers', data_source_id: active_ds.id) }

  before do
    user.legacy_roles << create(:can_edit_clients)
    user.legacy_roles << create(:role, can_view_clients: true, can_view_client_name: true)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: own_source.id, id_in_source: own_source.PersonalID)
    sign_in user
  end

  it 'omits a suggested match entirely once every one of its source clients has a deleted data source' do
    fully_deleted_match_source = create(:hud_client, FirstName: 'Roberta', LastName: 'Smithers', data_source_id: deleted_ds.id)
    fully_deleted_match_destination = create(:hud_client, data_source_id: destination_ds.id)
    GrdaWarehouse::WarehouseClient.create!(destination_id: fully_deleted_match_destination.id, source_id: fully_deleted_match_source.id, id_in_source: fully_deleted_match_source.PersonalID)
    deleted_ds.destroy

    get edit_client_path(destination_client)

    expect(response.body).not_to include(fully_deleted_match_destination.pii_provider(user: user).full_name)
  end

  it "filters a suggested match's deleted-data-source source client out of the displayed source list" do
    match_source_active = create(:hud_client, FirstName: 'Roberta', LastName: 'Smithers', data_source_id: active_ds.id)
    match_source_deleted = create(:hud_client, FirstName: 'Roberta', LastName: 'Smithers', data_source_id: deleted_ds.id)
    match_destination = create(:hud_client, data_source_id: destination_ds.id)
    GrdaWarehouse::WarehouseClient.create!(destination_id: match_destination.id, source_id: match_source_active.id, id_in_source: match_source_active.PersonalID)
    GrdaWarehouse::WarehouseClient.create!(destination_id: match_destination.id, source_id: match_source_deleted.id, id_in_source: match_source_deleted.PersonalID)
    deleted_ds.destroy

    get edit_client_path(destination_client)

    expect(response.body).to include("in #{active_ds.short_name}")
    doc = Nokogiri::HTML(response.body)
    expect(doc.at_css("input##{match_source_deleted.id}")).to be_nil
  end

  context 'with more unrestricted clients than the preload miss threshold' do
    let(:own_source) { create(:hud_client, FirstName: 'Roberta', LastName: 'Smithers', DOB: Date.new(1980, 1, 1), data_source_id: active_ds.id) }

    def build_linked_destination(attrs)
      source = create(:hud_client, attrs.merge(data_source_id: active_ds.id))
      destination = create(:hud_client, attrs.merge(data_source_id: destination_ds.id))
      GrdaWarehouse::WarehouseClient.create!(destination_id: destination.id, source_id: source.id, id_in_source: source.PersonalID)
      destination
    end

    it 'lists every suggested match' do
      matches = Array.new(preload_miss_client_count) do |i|
        build_linked_destination(FirstName: 'Roberta', LastName: "Smithers#{('a'.ord + i).chr}", DOB: Date.new(1980, 1, 1))
      end

      get edit_client_path(destination_client)

      expect(response).to have_http_status(:ok)
      matches.each { |match| expect(response.body).to include(match.LastName) }
    end

    it 'lists every client found by the match search' do
      found = Array.new(preload_miss_client_count) do |i|
        build_linked_destination(FirstName: "Searchable#{i}", LastName: 'Zzcoverage', DOB: Date.new(1990, 1, 1))
      end

      get edit_client_path(destination_client, q: 'Zzcoverage')

      expect(response).to have_http_status(:ok)
      found.each { |client| expect(response.body).to include(client.FirstName) }
    end

    it 'lists every client this client was split into' do
      split_into = Array.new(preload_miss_client_count) do |i|
        build_linked_destination(FirstName: "Splitinto#{i}", LastName: 'Zzsplit', DOB: Date.new(1990, 1, 1)).tap do |other|
          GrdaWarehouse::ClientSplitHistory.create!(split_from: destination_client.id, split_into: other.id)
        end
      end

      get edit_client_path(destination_client)

      expect(response).to have_http_status(:ok)
      split_into.each { |client| expect(response.body).to include(client.FirstName) }
    end
  end

  def split_into_row_for(client)
    split_row_for('Client Split Into', client)
  end

  def split_from_row_for(client)
    split_row_for('Client Split From', client)
  end

  def split_row_for(heading, client)
    doc = Nokogiri::HTML(response.body)
    rows = doc.xpath("//h4[normalize-space()='#{heading}']/following-sibling::div[1]//tbody/tr")
    client_link = "a[href='#{edit_client_path(client)}']"
    rows.find { |tr| tr.at_css(client_link) }
  end

  it 'renders the split date and a blank Split By cell for a split with no recorded user' do
    unlinked_split_into = create(:hud_client, FirstName: 'Unlinked', LastName: 'Zzsplit', data_source_id: destination_ds.id)
    split = travel_to(Time.zone.local(2026, 2, 3, 9)) do
      GrdaWarehouse::ClientSplitHistory.create!(split_from: destination_client.id, split_into: unlinked_split_into.id)
    end

    get edit_client_path(destination_client)

    expect(response).to have_http_status(:ok)
    row = split_into_row_for(unlinked_split_into)
    expect(row).to be_present
    split_cell, split_by_cell = row.css('td').to_a.last(2)
    expect(split_cell.text.strip).to eq(split.created_at.to_s)
    expect(split_by_cell.text.strip).to be_empty
  end

  it "shows the split's recorded user in the Split By cell, not the split-into client's reviewer" do
    splitter = create(:user, first_name: 'Splitter')
    split_into_reviewer = create(:user, first_name: 'Splitreviewer')

    split_into_source = create(:hud_client, FirstName: 'Reviewed', LastName: 'Zzsplit', data_source_id: active_ds.id)
    split_into_destination = create(:hud_client, FirstName: 'Reviewed', LastName: 'Zzsplit', data_source_id: destination_ds.id)
    GrdaWarehouse::WarehouseClient.create!(
      destination_id: split_into_destination.id,
      source_id: split_into_source.id,
      id_in_source: split_into_source.PersonalID,
      reviewed_at: 1.day.ago,
      reviewd_by: split_into_reviewer.id.to_s,
    )
    GrdaWarehouse::ClientSplitHistory.create!(
      split_from: destination_client.id,
      split_into: split_into_destination.id,
      split_by_user_id: splitter.id,
    )

    get edit_client_path(destination_client)

    expect(response).to have_http_status(:ok)
    row = split_into_row_for(split_into_destination)
    expect(row).to be_present
    cells = row.css('td')
    expect(cells.size).to eq(5)
    expect(cells.last.text.strip).to eq(splitter.name)
  end

  it 'renders a blank Split By cell when the splitting user has been deleted' do
    deleted_splitter = create(:user, first_name: 'Deletedsplitter')
    split_into_destination = create(:hud_client, FirstName: 'Orphaned', LastName: 'Zzsplit', data_source_id: destination_ds.id)
    GrdaWarehouse::ClientSplitHistory.create!(
      split_from: destination_client.id,
      split_into: split_into_destination.id,
      split_by_user_id: deleted_splitter.id,
    )
    deleted_splitter.destroy

    get edit_client_path(destination_client)

    expect(response).to have_http_status(:ok)
    row = split_into_row_for(split_into_destination)
    expect(row).to be_present
    expect(row.css('td').last.text.strip).to be_empty
  end

  it 'shows the split, not a later merge or auto-link, on both clients\' pages' do
    splitter = create(:user, first_name: 'Splitter')
    merger = create(:user, first_name: 'Merger')
    split_off_source = create(:hud_client, FirstName: 'Splitoff', LastName: 'Zzsplit', data_source_id: active_ds.id)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: split_off_source.id, id_in_source: split_off_source.PersonalID)

    # Linked before the split, so its WarehouseClient row has a lower id than the split's row
    older_source = create(:hud_client, data_source_id: active_ds.id)
    older_destination = create(:hud_client, data_source_id: destination_ds.id)
    GrdaWarehouse::WarehouseClient.create!(destination_id: older_destination.id, source_id: older_source.id, id_in_source: older_source.PersonalID)

    split_at = Time.zone.local(2026, 1, 5, 10)
    merged_at = split_at + 3.days
    travel_to(split_at) { destination_client.split([split_off_source.id], nil, [], splitter) }
    split_off_client = split_off_source.reload.destination_client
    travel_to(merged_at) do
      split_off_client.merge_from(older_destination, reviewed_by: merger, reviewed_at: Time.current)
    end
    # The nightly linker attaches new sources without a reviewed_at or reviewd_by
    auto_linked_source = create(:hud_client, data_source_id: active_ds.id)
    GrdaWarehouse::WarehouseClient.create!(destination_id: split_off_client.id, source_id: auto_linked_source.id, id_in_source: auto_linked_source.PersonalID)

    get edit_client_path(destination_client)
    expect(response).to have_http_status(:ok)
    split_into_cells = split_into_row_for(split_off_client).css('td')

    get edit_client_path(split_off_client)
    expect(response).to have_http_status(:ok)
    split_from_cells = split_from_row_for(destination_client).css('td')

    [split_into_cells, split_from_cells].each do |cells|
      split_cell, split_by_cell = cells.to_a.last(2)
      expect(split_cell.text.strip).to eq(split_at.to_s)
      expect(split_by_cell.text.strip).to eq(splitter.name)
    end
  end

  context "when the split's own source link later leaves the split-off client" do
    let(:splitter) { create(:user, first_name: 'Splitter') }
    let(:merger) { create(:user, first_name: 'Merger') }
    let(:split_at) { Time.zone.local(2026, 1, 5, 10) }
    let(:moved_at) { split_at + 3.days }
    let(:split_off_source) { create(:hud_client, FirstName: 'Splitoff', LastName: 'Zzsplit', data_source_id: active_ds.id) }
    let!(:split_off_client) do
      GrdaWarehouse::WarehouseClient.create!(
        destination_id: destination_client.id,
        source_id: split_off_source.id,
        id_in_source: split_off_source.PersonalID,
      )
      travel_to(split_at) { destination_client.split([split_off_source.id], nil, [], splitter) }
      split_off_source.reload.destination_client
    end

    before do
      # A second source merged in later keeps the split-off client alive after its original source leaves
      second_source = create(:hud_client, data_source_id: active_ds.id)
      second_destination = create(:hud_client, data_source_id: destination_ds.id)
      GrdaWarehouse::WarehouseClient.create!(
        destination_id: second_destination.id,
        source_id: second_source.id,
        id_in_source: second_source.PersonalID,
      )
      travel_to(split_at + 1.day) do
        split_off_client.merge_from(second_destination, reviewed_by: merger, reviewed_at: Time.current)
      end
    end

    def expect_split_shown_on_both_pages
      get edit_client_path(destination_client)
      expect(response).to have_http_status(:ok)
      split_into_cells = split_into_row_for(split_off_client).css('td')

      get edit_client_path(split_off_client)
      expect(response).to have_http_status(:ok)
      split_from_cells = split_from_row_for(destination_client).css('td')

      [split_into_cells, split_from_cells].each do |cells|
        split_cell, split_by_cell = cells.to_a.last(2)
        expect(split_cell.text.strip).to eq(split_at.to_s)
        expect(split_by_cell.text.strip).to eq(splitter.name)
      end
    end

    it 'still shows the split after the source is merged into another client' do
      other_source = create(:hud_client, data_source_id: active_ds.id)
      other_destination = create(:hud_client, data_source_id: destination_ds.id)
      GrdaWarehouse::WarehouseClient.create!(
        destination_id: other_destination.id,
        source_id: other_source.id,
        id_in_source: other_source.PersonalID,
      )
      travel_to(moved_at) do
        other_destination.merge_from(split_off_source, reviewed_by: merger, reviewed_at: Time.current)
      end
      expect(split_off_source.reload.destination_client).to eq(other_destination)

      expect_split_shown_on_both_pages
    end

    it 'still shows the split after the source is split off again' do
      travel_to(moved_at) do
        split_off_client.split([split_off_source.id], nil, [], merger)
      end
      expect(split_off_source.reload.destination_client).not_to eq(split_off_client)

      expect_split_shown_on_both_pages
    end
  end
end

RSpec.describe ClientsController, '#edit match search with a restricted client', type: :request do
  let(:destination_ds) { create(:destination_data_source) }
  let(:hmis_ds) { create(:hmis_primary_data_source) }
  let(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
  let(:user) { create(:user) }
  let!(:enrolled_project) { create(:hud_project, data_source: hmis_ds) }
  let!(:other_project) { create(:hud_project, data_source: hmis_ds) }
  let(:viewer_role) { create(:role, can_view_clients: true, can_view_restricted_clients: true) }

  let(:active_ds) { create(:visible_data_source) }
  let(:destination_client) { create(:hud_client, data_source_id: destination_ds.id) }
  let(:own_source) { create(:hud_client, FirstName: 'Roberta', LastName: 'Smithers', data_source_id: active_ds.id) }
  let!(:restricted_destination) { linked_destination(first_name: 'Restrictedfirst') }
  let!(:open_destination) { linked_destination(first_name: 'Openfirst') }

  # Both share the last name searched for; only the first is restricted in HMIS.
  def linked_destination(first_name:)
    source = create(:hmis_hud_client, data_source: hmis_ds, first_name: first_name, last_name: 'Zzmergesearch')
    destination = create(:hud_client, FirstName: first_name, LastName: 'Zzmergesearch', data_source_id: destination_ds.id)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination.id, source_id: source.id, data_source_id: hmis_ds.id, id_in_source: source.id.to_s)
    create(:hud_enrollment, data_source_id: hmis_ds.id, PersonalID: source.PersonalID, ProjectID: enrolled_project.ProjectID)
    source.mark_as_restricted!(user: hmis_user) if first_name == 'Restrictedfirst'
    destination
  end

  def merge_candidate_ids
    get edit_client_path(destination_client, q: 'Zzmergesearch')
    Nokogiri::HTML(response.body).css("input[name='grda_warehouse_hud_client[merge][]']").map { |input| input['value'].to_i }
  end

  before do
    user.legacy_roles << create(:can_edit_clients)
    user.legacy_roles << create(:role, can_view_clients: true, can_view_client_name: true)
    GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: own_source.id, id_in_source: own_source.PersonalID)
    # Search reads the cached source data source ids, which predate hmis_ds.
    Rails.cache.delete(:source_data_source_ids)
    Rails.cache.delete(:destination_data_source_ids)
    sign_in user
  end

  it 'offers the restricted client for merging when the user can view restricted clients at its project' do
    grant_project_access(user, viewer_role, [enrolled_project], mode: :legacy)

    expect(merge_candidate_ids).to contain_exactly(restricted_destination.id, open_destination.id)
  end

  it 'leaves the restricted client out when the user can view restricted clients only at another project' do
    grant_project_access(user, viewer_role, [other_project], mode: :legacy)

    expect(merge_candidate_ids).to contain_exactly(open_destination.id)
  end
end
