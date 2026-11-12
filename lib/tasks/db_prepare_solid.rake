namespace :db do
  desc "Create Solid Cache/Queue/Cable tables if missing " \
       "(db:prepare only migrates the primary database; the solid trio " \
       "ship schema-dump files, and db:schema:load:* is blocked in production)"
  task prepare_solid: :environment do
    SolidSchemaBootstrap.new.each_pending_schema do |rel, tables|
      puts "Creating #{tables.size} Solid tables from #{rel}"
      load Rails.root.join(rel)
    end
  rescue SolidSchemaBootstrap::Error => e
    abort e.message
  end
end
