###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::Hud::Project, 'project CSV driver extensions' do
  let(:data_source) { create(:source_data_source) }
  let(:organization) { create(:hud_organization, data_source: data_source) }
  let(:project) { create(:hud_project, data_source: data_source, organization: organization) }
  let(:importer_log) { create(:hmis_csv_importer_log, data_source: data_source) }

  describe 'hmis_csv_twenty_twenty extension' do
    it 'exposes FY2020 import and loader associations' do
      aggregate_failures do
        expect(project).to respond_to(:imported_items_2020)
        expect(project).to respond_to(:loaded_items_2020)
        expect(project.association(:imported_items_2020).klass).to eq(HmisCsvTwentyTwenty::Importer::Project)
        expect(project.association(:loaded_items_2020).klass).to eq(HmisCsvTwentyTwenty::Loader::Project)
      end
    end

    it 'resolves most_recent_import_year to 2020 when FY2020 staging rows exist' do
      HmisCsvTwentyTwenty::Importer::Project.create!(
        staging_attributes(project, importer_log),
      )

      expect(project.most_recent_import_year).to eq('2020')
      expect(project.imported_items_2020.where(importer_log_id: importer_log.id)).to exist
    end
  end

  describe 'convert_to_aggregated!' do
    let(:client) { create(:grda_warehouse_hud_client, data_source: data_source) }
    let!(:enrollment) do
      create(
        :hud_enrollment,
        data_source: data_source,
        ProjectID: project.ProjectID,
        PersonalID: client.PersonalID,
      )
    end
    let!(:exit_record) do
      create(
        :hud_exit,
        data_source: data_source,
        EnrollmentID: enrollment.EnrollmentID,
        PersonalID: enrollment.PersonalID,
      )
    end

    it 'is defined by the hmis_csv_importer extension, not the FY2020 extension' do
      file, = project.method(:convert_to_aggregated!).source_location

      aggregate_failures do
        expect(file).to end_with('hmis_csv_importer/extensions/grda_warehouse/hud/project_extension.rb')
        expect(
          HmisCsvTwentyTwenty::GrdaWarehouse::Hud::ProjectExtension.instance_methods(false),
        ).not_to include(:convert_to_aggregated!)
      end
    end

    it 'configures unversioned aggregated enrollment import on the data source' do
      project.convert_to_aggregated!

      aggregate_failures do
        expect(project.reload.combine_enrollments).to be true
        expect(data_source.reload.import_aggregators).to eq(
          'Enrollment' => ['HmisCsvImporter::Aggregated::CombineEnrollments'],
        )
      end
    end

    it 'copies warehouse enrollments and exits into unversioned aggregate tables' do
      expect do
        project.convert_to_aggregated!
      end.to change(HmisCsvImporter::Aggregated::Enrollment, :count).by(1).
        and change(HmisCsvImporter::Aggregated::Exit, :count).by(1).
        and not_change(HmisCsvTwentyTwenty::Aggregated::Enrollment, :count).
        and not_change(HmisCsvTwentyTwenty::Aggregated::Exit, :count)

      aggregate = HmisCsvImporter::Aggregated::Enrollment.last
      expect(aggregate.source_type).to eq(enrollment.class.name)
      expect(aggregate.source_id).to eq(enrollment.id)
    end

    it 'uses HudHelper.current_version when slicing HUD attributes for aggregates' do
      version = '2099' # sentinel — not tied to a real FY
      allow(HudHelper).to receive(:current_version).and_return(version)
      allow(GrdaWarehouse::Hud::Enrollment).to receive(:hmis_structure).
        with(version: version).
        and_return(GrdaWarehouse::Hud::Enrollment.hmis_structure)
      allow(GrdaWarehouse::Hud::Exit).to receive(:hmis_structure).
        with(version: version).
        and_return(GrdaWarehouse::Hud::Exit.hmis_structure)

      project.convert_to_aggregated!

      aggregate_failures do
        expect(GrdaWarehouse::Hud::Enrollment).to have_received(:hmis_structure).with(version: version)
        expect(GrdaWarehouse::Hud::Exit).to have_received(:hmis_structure).with(version: version)
        expect(GrdaWarehouse::Hud::Enrollment).not_to have_received(:hmis_structure).with(version: '2020')
        expect(GrdaWarehouse::Hud::Exit).not_to have_received(:hmis_structure).with(version: '2020')
      end
    end

    it 'keeps other aggregators already configured on the data source' do
      data_source.update!(
        import_aggregators: {
          'Enrollment' => ['Other::Aggregator'],
          'Exit' => ['Other::ExitAggregator'],
        },
      )

      project.convert_to_aggregated!

      expect(data_source.reload.import_aggregators).to eq(
        'Enrollment' => ['Other::Aggregator', 'HmisCsvImporter::Aggregated::CombineEnrollments'],
        'Exit' => ['Other::ExitAggregator'],
      )
    end

    it 'copies only this project\'s enrollment and exit' do
      other_project = create(:hud_project, data_source: data_source, organization: organization)
      other_data_source = create(:source_data_source)
      other_organization = create(:hud_organization, data_source: other_data_source)
      same_id_project = create(
        :hud_project,
        data_source: other_data_source,
        organization: other_organization,
        ProjectID: project.ProjectID,
      )
      [other_project, same_id_project].each do |other|
        other_client = create(:grda_warehouse_hud_client, data_source: other.data_source)
        other_enrollment = create(
          :hud_enrollment,
          data_source: other.data_source,
          ProjectID: other.ProjectID,
          PersonalID: other_client.PersonalID,
        )
        create(
          :hud_exit,
          data_source: other.data_source,
          EnrollmentID: other_enrollment.EnrollmentID,
          PersonalID: other_enrollment.PersonalID,
        )
      end

      project.convert_to_aggregated!

      aggregate_failures do
        expect(HmisCsvImporter::Aggregated::Enrollment.pluck(:EnrollmentID)).to contain_exactly(enrollment.EnrollmentID)
        expect(HmisCsvImporter::Aggregated::Exit.pluck(:ExitID)).to contain_exactly(exit_record.ExitID)
      end
    end

    it 'does not duplicate aggregate rows when called twice' do
      project.convert_to_aggregated!
      project.convert_to_aggregated!

      aggregate_failures do
        expect(HmisCsvImporter::Aggregated::Enrollment.count).to eq(1)
        expect(HmisCsvImporter::Aggregated::Exit.count).to eq(1)
        expect(data_source.reload.import_aggregators).to eq(
          'Enrollment' => ['HmisCsvImporter::Aggregated::CombineEnrollments'],
        )
      end
    end

    it 'keeps aggregate rows when combine_enrollments is turned off' do
      project.convert_to_aggregated!
      project.update!(combine_enrollments: false)

      expect(HmisCsvImporter::Aggregated::Enrollment.pluck(:EnrollmentID)).to eq([enrollment.EnrollmentID])
    end
  end

  describe 'enable_enrollment_aggregation!' do
    let(:client) { create(:grda_warehouse_hud_client, data_source: data_source) }

    before do
      create(:hud_enrollment, data_source: data_source, ProjectID: project.ProjectID, PersonalID: client.PersonalID)
    end

    it 'keeps other aggregators already configured on the data source' do
      data_source.update!(
        import_aggregators: {
          'Enrollment' => ['Other::Aggregator'],
          'Exit' => ['Other::ExitAggregator'],
        },
      )

      project.enable_enrollment_aggregation!

      aggregate_failures do
        expect(project.reload.combine_enrollments).to be true
        expect(data_source.reload.import_aggregators).to eq(
          'Enrollment' => ['Other::Aggregator', 'HmisCsvImporter::Aggregated::CombineEnrollments'],
          'Exit' => ['Other::ExitAggregator'],
        )
      end
    end

    it 'leaves the aggregate tables unseeded' do
      expect { project.enable_enrollment_aggregation! }.
        to not_change(HmisCsvImporter::Aggregated::Enrollment, :count).
        and not_change(HmisCsvImporter::Aggregated::Exit, :count)

      expect(project.aggregated_enrollments_seeded?).to be false
    end

    it 'replaces aggregate rows kept from an earlier run with the warehouse\'s current enrollments' do
      kept = project.enrollments.first
      vendor_deleted = create(:hud_enrollment, data_source: data_source, ProjectID: project.ProjectID, PersonalID: client.PersonalID)
      other_project = create(:hud_project, data_source: data_source, organization: organization)
      other_enrollment = create(:hud_enrollment, data_source: data_source, ProjectID: other_project.ProjectID, PersonalID: client.PersonalID)
      other_project.convert_to_aggregated!

      project.convert_to_aggregated!
      project.update!(combine_enrollments: false)
      vendor_deleted.destroy
      added_during_gap = create(:hud_enrollment, data_source: data_source, ProjectID: project.ProjectID, PersonalID: client.PersonalID)

      project.enable_enrollment_aggregation!
      project.seed_aggregated_enrollments!

      aggregate = HmisCsvImporter::Aggregated::Enrollment
      aggregate_failures do
        expect(aggregate.where(ProjectID: project.ProjectID).pluck(:EnrollmentID)).
          to contain_exactly(kept.EnrollmentID, added_during_gap.EnrollmentID)
        expect(aggregate.where(ProjectID: other_project.ProjectID).pluck(:EnrollmentID)).
          to contain_exactly(other_enrollment.EnrollmentID)
      end
    end
  end

  describe 'aggregated_enrollments_seeded?' do
    it 'is false until aggregate rows exist for the project, then true' do
      client = create(:grda_warehouse_hud_client, data_source: data_source)
      create(:hud_enrollment, data_source: data_source, ProjectID: project.ProjectID, PersonalID: client.PersonalID)

      expect { project.seed_aggregated_enrollments! }.to change(project, :aggregated_enrollments_seeded?).from(false).to(true)
    end
  end

  def staging_attributes(project, importer_log)
    {
      ProjectID: project.ProjectID,
      OrganizationID: project.OrganizationID,
      ProjectName: project.ProjectName,
      data_source_id: project.data_source_id,
      importer_log_id: importer_log.id,
      pre_processed_at: Time.current,
      source_id: project.id,
      source_type: project.class.name,
    }
  end
end
