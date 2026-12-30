module SportsHub
  module ParallelTestDatabase
    RAILS_TEST_DATABASE_HOOK = "active_record/test_databases.rb"

    def self.install
      ActiveSupport::Testing::Parallelization.after_fork_hooks.delete_if do |hook|
        hook.source_location&.first&.end_with?(RAILS_TEST_DATABASE_HOOK)
      end

      ActiveSupport::Testing::Parallelization.after_fork_hook do |worker|
        prepare(worker)
      end
    end

    def self.prepare(worker)
      old_verbose = ENV["VERBOSE"]
      ENV["VERBOSE"] = "false"
      env_name = ActiveRecord::ConnectionHandling::DEFAULT_ENV.call

      ActiveRecord::Base.configurations.configs_for(env_name: env_name, include_hidden: true).each do |db_config|
        base_database = db_config.database.to_s.sub(/_#{Regexp.escape(worker.to_s)}\z/, "")
        db_config._database = "#{base_database}_#{worker}"
        next unless db_config.database_tasks?

        schema_file = ActiveRecord::Tasks::DatabaseTasks.schema_dump_path(
          db_config,
          db_config.schema_format
        )

        ActiveRecord::Tasks::DatabaseTasks.send(:with_temporary_pool, db_config, clobber: true) do
          ActiveRecord::Tasks::DatabaseTasks.purge(db_config)
          ActiveRecord::Tasks::DatabaseTasks.load_schema(
            db_config,
            db_config.schema_format,
            schema_file
          )
        end
      end
    ensure
      ActiveRecord::Base.establish_connection
      ENV["VERBOSE"] = old_verbose
    end
  end
end

SportsHub::ParallelTestDatabase.install
