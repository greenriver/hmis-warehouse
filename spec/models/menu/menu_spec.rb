###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Menu::Menu, type: :model do
  let(:context) { double('context') }
  let!(:analytics_report) { create(:op_analytics_report) }
  let(:menu) { described_class.new(user: user, context: context) }

  before do
    allow(Superset).to receive(:available?).and_return(true)
  end

  subject { menu.op_analytics_menu }

  describe '#op_analytics_menu' do
    let(:visibility_check) { subject.visible }

    context 'with an ACL user' do
      let(:user) { create(:acl_user) }

      context 'when user has can_view_all_reports permission' do
        let(:role) { create(:role, can_view_all_reports: true, can_view_assigned_reports: true) }
        let!(:collection) { create(:collection) }

        context 'and is not assigned the superset report' do
          before do
            setup_access_control(user, role, collection)
          end

          it 'cannot see the menu item' do
            expect(visibility_check.call(user)).to be_falsey
          end
        end

        context 'and is assigned the superset report' do
          before do
            collection.set_viewables({ reports: [analytics_report.id] })
            setup_access_control(user, role, collection)
          end

          it 'can see the menu item' do
            expect(visibility_check.call(user)).to be_truthy
          end
        end
      end

      context 'when user has can_view_assigned_reports permission' do
        let(:role) { create(:role, can_view_assigned_reports: true) }
        let!(:collection) { create(:collection) }

        context 'and is not assigned the superset report' do
          before do
            setup_access_control(user, role, collection)
          end

          it 'cannot see the menu item' do
            expect(visibility_check.call(user)).to be_falsey
          end
        end

        context 'and is assigned the superset report' do
          before do
            collection.set_viewables({ reports: [analytics_report.id] })
            setup_access_control(user, role, collection)
          end

          it 'can see the menu item' do
            expect(visibility_check.call(user)).to be_truthy
          end
        end
      end
    end

    context 'with a legacy user' do
      let(:user) { create(:user) }
      let!(:access_group) { create(:access_group) }

      context 'when user has can_view_all_reports permission' do
        let(:role) { create(:role, can_view_all_reports: true, can_view_assigned_reports: true) }

        context 'and is not assigned the superset report' do
          before do
            user.legacy_roles = [role]
          end

          it 'cannot see the menu item' do
            expect(visibility_check.call(user)).to be_falsey
          end
        end

        context 'and is assigned the superset report' do
          before do
            user.legacy_roles = [role]
            access_group.reports << analytics_report
            user.access_groups << access_group
          end

          it 'can see the menu item' do
            expect(visibility_check.call(user)).to be_truthy
          end
        end
      end

      context 'when user has can_view_assigned_reports permission' do
        let(:role) { create(:role, can_view_assigned_reports: true) }

        context 'and is not assigned the superset report' do
          before do
            user.legacy_roles = [role]
          end

          it 'cannot see the menu item' do
            expect(visibility_check.call(user)).to be_falsey
          end
        end

        context 'and is assigned the superset report' do
          before do
            user.legacy_roles = [role]
            access_group.reports << analytics_report
            user.access_groups << access_group
          end

          it 'can see the menu item' do
            expect(visibility_check.call(user)).to be_truthy
          end
        end
      end
    end
  end

  describe '#hmis_menu' do
    let(:user) { create(:acl_user) }
    let!(:hmis_ds) { create(:source_data_source, hmis: 'hmis.example.test', authoritative: true) }

    it 'points at the HMIS host', :devise_only do
      expect(menu.hmis_menu.first.path).to eq('https://hmis.example.test/')
    end

    it "routes through HMIS's own oauth2-proxy sign-in endpoint with the user's connector_id, so Dex skips its connector picker", :jwt_only do
      user.update_column(:last_connector_id, 'keycloak')

      expect(menu.hmis_menu.first.path).to eq('https://hmis.example.test/oauth2/sign_in?connector_id=keycloak&rd=%2F')
    end
  end

  describe '#warehouse_configuration_menu' do
    let(:user) { create(:user) }
    let(:titles) { Array(menu.warehouse_configuration_menu.children).map(&:title) }

    before { user.legacy_roles << role }

    context 'with only can_edit_translations' do
      let(:role) { create(:role, can_edit_translations: true) }

      it 'shows Translations' do
        expect(titles).to include('Translations')
      end
    end

    context 'with only can_manage_config' do
      let(:role) { create(:role, can_manage_config: true) }

      it 'shows Site Config but not Translations' do
        expect(titles).to include('Site Config')
        expect(titles).not_to include('Translations')
      end
    end
  end

  describe '#support_menu' do
    let(:user) { create(:user) }
    let(:help) { nil }
    let(:topics) { [] }
    let(:controller_path) { 'clients' }
    let(:context) do
      double(
        'context',
        help_for_path: help,
        kb_page_topics: topics,
        controller_path: controller_path,
        action_name: 'index',
      )
    end
    let(:items) { menu.support_menu.children.to_a }

    before { user.legacy_roles << create(:role, can_edit_help: true) }

    def enable_kb_help_link(value)
      create(:app_config_property, key: 'kb/help_link_enabled', value: value)
    end

    shared_examples 'the menu built from help records' do
      it 'offers to add help when the page has none' do
        expect(items.map(&:title)).to eq(['Help Documents', 'Add Help Here'])
      end

      context 'when the page has a help record' do
        let(:help) { GrdaWarehouse::Help.new(id: 1, location: :external, external_url: 'https://example.test/help') }

        it 'links to it and offers to edit it' do
          expect(items.map(&:title)).to eq(['Help Documents', 'Edit Help', 'Help'])
          expect(items.last).to have_attributes(path: 'https://example.test/help', target: :_blank)
        end
      end
    end

    context 'with no flag' do
      it_behaves_like 'the menu built from help records'
    end

    context 'with the flag set to the string "false"' do
      before { enable_kb_help_link('false') }

      it_behaves_like 'the menu built from help records'
    end

    context 'with the flag on' do
      before { enable_kb_help_link(true) }

      # Even for someone who can edit help, on a page with a help record
      let(:help) { GrdaWarehouse::Help.new(id: 1, location: :external, external_url: 'https://example.test/help') }

      it 'has only a Knowledge Base link, without reading entries, when the page has no topics' do
        expect(Kb::Library).not_to receive(:new)

        expect(items.map(&:title)).to eq(['Knowledge Base'])
        expect(items.first).to have_attributes(path: '/kb', target: :_blank)
      end

      it 'leaves the menu collapsed outside the knowledge base' do
        expect(menu.support_menu.collapsed_class('/clients')).to eq(:collapsed)
      end

      context 'on a knowledge base page' do
        let(:controller_path) { 'kb/entries' }

        it 'keeps the menu open' do
          expect(menu.support_menu.collapsed_class('/kb/data/uploading')).to eq(:show)
        end
      end

      context 'when the page has topics' do
        let(:topics) { ['specific', 'general'] }
        let(:library) { instance_double(Kb::Library) }

        before { allow(Kb::Library).to receive(:new).with(portal: 'warehouse').and_return(library) }

        it 'suggests the matching entries in order' do
          entries = [
            instance_double(Kb::Entry, title: 'Uploading', slug: 'data/uploading'),
            instance_double(Kb::Entry, title: 'About data', slug: 'data/about'),
          ]
          allow(library).to receive(:for_topics).with(topics).and_return(entries)

          expect(items.map(&:title)).to eq(['Knowledge Base', 'Suggested'])
          suggestions = items.last.children
          expect(suggestions.map(&:title)).to eq(['Uploading', 'About data'])
          expect(suggestions.map(&:path)).to eq(['/kb/data/uploading', '/kb/data/about'])
          expect(suggestions.map(&:target)).to all(eq(:_blank))
        end

        it 'has no Suggested group when no available entry covers them' do
          allow(library).to receive(:for_topics).with(topics).and_return([])

          expect(items.map(&:title)).to eq(['Knowledge Base'])
        end
      end
    end
  end

  describe '#site_menu' do
    let(:user) { create(:acl_user) }
    let(:context) do
      double(
        'context',
        access_captured_for_setup?: false,
        hmis_admin_visible?: false,
        help_for_path: nil,
        kb_page_topics: [],
        controller_path: 'clients',
        action_name: 'index',
      )
    end

    # Building the tree alone already invokes `visible` for every child item
    # (Item#add_child checks Item#show?, which calls visible.call(user) before
    # adding), but a root-level item pushed straight into the array returned by
    # site_menu -- rather than passed through add_child -- never has its own
    # `visible` invoked just by building the tree. That gap is exactly what let
    # a broken lazy `visible` proc referencing removed health methods slip
    # through, so recurse and call every item's `visible` explicitly.
    def call_every_visible(items, user)
      items.each do |item|
        item.visible&.call(user)
        call_every_visible(item.children.to_a, user) if item.children?
      end
    end

    def collect_titles(items)
      items.flat_map { |item| [item.title] + collect_titles(item.children.to_a) }
    end

    it 'builds the menu tree for a normal ACL user and invokes every visible lambda without raising' do
      tree = menu.site_menu

      expect { call_every_visible(tree, user) }.not_to raise_error
    end

    it 'does not include a Care Hub menu item anywhere in the tree' do
      tree = menu.site_menu

      expect(collect_titles(tree)).not_to include('Care Hub')
    end

    describe 'HUD Reports item' do
      let(:hud_item) { menu.reports_menu.children.to_a.find { |item| item.id == 'hud-reports' } }

      it 'points at the HUD Reports section of the warehouse reports page for a user granted a HUD report' do
        grant_hud_report(user, 'hud_reports/aprs')

        expect(hud_item.path).to eq('/warehouse_reports#hud-reports')
        expect(collect_titles([menu.reports_menu])).to include('HUD Reports', 'Warehouse Reports')
      end

      it 'is absent for a user whose reports include no HUD report' do
        collection = create(:collection, collection_type: 'Reports')
        collection.set_viewables(reports: [analytics_report.id])
        setup_access_control(user, create(:role, can_view_assigned_reports: true), collection)

        expect(hud_item).to be_nil
        expect(collect_titles([menu.reports_menu])).to include('Warehouse Reports')
      end
    end
  end
end
