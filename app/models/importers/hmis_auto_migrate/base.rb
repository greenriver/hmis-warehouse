###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'zip'
module Importers::HmisAutoMigrate
  class Base
    include NotifierConfig

    attr_accessor :active_job

    def import!
      # pre_process should do any cleanup of the zip file contents
      # and present a clean zip file in the @upload variable
      pre_process
      return if @stale

      @upload.update!(delayed_job_id: active_job.provider_job_id) if active_job&.provider_job_id.present?

      expand_upload

      # Determine version after files are extracted but before creating loader
      @current_version = Importers::HmisAutoMigrate.calculate_current_version(@local_path)
      @loader_class = HmisCsvImporter::Loader::Loader

      @upload.update(percent_complete: 1)

      import_log = import(
        @local_path,
        @data_source_id,
        @upload,
        deidentified: @deidentified,
      )
      @upload.update(percent_complete: 100, completed_at: Time.current)

      import_log
    rescue ApplicationJob::JobCancelled
      Rails.logger.info("Import of data source #{@data_source_id} stopped by request (upload #{@upload&.id}, job #{active_job&.provider_job_id})")
      @import_log&.update!(completed_at: Time.current)
      raise
    rescue Exception => e
      Rails.logger.info(e.message)
      @notifier.ping(e.message, { exception: e })
      import_log.import_errors = [{ 'message' => e.to_s }] if import_log.present?
      raise e
    ensure
      FileUtils.rm_rf(@local_path) if File.exist?(@local_path)
      if import_log.present?
        import_log.completed_at = Time.current
        import_log.save!
      end
    end

    def log(message)
      Rails.logger.info(message)
      @notifier.ping(message)
    end

    private def import(file_path, data_source_id, upload, deidentified:)
      log = ::HmisCsvImporter::ImportLog.create(
        created_at: Time.current,
        upload_id: upload.id,
        data_source_id: data_source_id,
      )
      @import_log = log
      loader = @loader_class.new(
        file_path: file_path,
        data_source_id: data_source_id,
        deidentified: deidentified,
        limit_projects: @allowed_projects,
        post_processor: @post_processor,
        project_cleanup: @project_cleanup,
        stop_version: @stop_version,
        dry_run: @dry_run,
        source_id_override: @source_id_override || false,
      )

      loader.active_job = active_job
      loader.import!(log)

      log
    end

    private def expand_upload
      zip_file = reconstitute_upload
      Zip::File.open(zip_file) do |zipped_file|
        zipped_file.each do |entry|
          entry.extract(File.basename(entry.name), destination_directory: @local_path)
        end
      end
    ensure
      FileUtils.rm(zip_file)
    end

    private def reconstitute_upload
      reconstitute_zip_file = File.join(@local_path, @upload.reload.hmis_zip.filename.to_s)
      FileUtils.mkdir_p(@local_path) unless File.directory?(@local_path)
      File.open(reconstitute_zip_file, 'w+b') do |file|
        file.write(@upload.hmis_zip.download)
      end
      reconstitute_zip_file
    end

    def upload(file_path:)
      user = User.setup_system_user
      @upload = GrdaWarehouse::Upload.new(
        percent_complete: 0.0,
        data_source_id: @data_source_id,
        user_id: user.id,
      )
      add_content_to_upload_and_save(file_path: file_path)
    end

    private def add_content_to_upload_and_save(file_path:)
      @upload.hmis_zip = File.open(file_path)
      @upload.file = 'See S3' # Temporary until we remove the column
      @upload.save!
      @upload.id
    end
  end
end
