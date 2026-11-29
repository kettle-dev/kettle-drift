# frozen_string_literal: true

require "tmpdir"
require "kettle/drift"

RSpec.describe Kettle::Drift::LockFile do
  it "round-trips serialized duplicate results" do
    Dir.mktmpdir do |dir|
      lock_path = File.join(dir, ".kettle-drift.lock")
      lock_file = described_class.new(lock_path)

      lock_file.write_results(
        {
          "alpha\nbeta" => [
            {file: File.join(dir, "lib/demo.rb"), lines: [4, 8]}
          ]
        },
        project_root: dir
      )

      expect(lock_file.read_results).to eq(
        "alpha\nbeta" => [
          {file: "lib/demo.rb", lines: [4, 8]}
        ]
      )
    end
  end

  it "returns nil when the lock file does not exist" do
    Dir.mktmpdir do |dir|
      expect(described_class.new(File.join(dir, ".kettle-drift.lock")).read_results).to be_nil
    end
  end

  it "deletes an existing lock file" do
    Dir.mktmpdir do |dir|
      lock_path = File.join(dir, ".kettle-drift.lock")
      File.write(lock_path, "{}\n")

      described_class.new(lock_path).delete

      expect(File).not_to exist(lock_path)
    end
  end

  it "migrates legacy .kettle-drift.lock to .kettle/drift.lock and removes stale legacy when canonical exists" do
    Dir.mktmpdir do |dir|
      legacy = File.join(dir, ".kettle-drift.lock")
      target = File.join(dir, ".kettle/drift.lock")
      File.write(legacy, "{\"a\":[]}\n")

      res = Kettle::Drift.migrate_lockfile!(project_root: dir)
      expect(res[:migrated]).to be(true)
      expect(File).to exist(target)
      expect(File).not_to exist(legacy)
      expect(File.read(target)).to eq("{\"a\":[]}\n")

      # When both exist, canonical wins and dead legacy is deleted
      File.write(legacy, "{\"stale\":[]}\n")
      res2 = Kettle::Drift.migrate_lockfile!(project_root: dir)
      expect(res2[:migrated]).to be(true)
      expect(File).not_to exist(legacy)
      expect(File.read(target)).to eq("{\"a\":[]}\n")

      expect(Kettle::Drift.migrate_lockfile!(project_root: dir)[:migrated]).to be(false)
    end
  end

  it "migrates the lockfile through the kettle-jem plugin hook and records file changes" do
    Dir.mktmpdir do |dir|
      legacy = File.join(dir, ".kettle-drift.lock")
      File.write(legacy, "{\"a\":[]}\n")
      recorded = []
      helpers = double("helpers")
      allow(helpers).to receive(:record_template_result) { |path, action| recorded << [File.basename(path), action] }
      context = double("context", project_root: dir, helpers: helpers, out: double("out", report_detail: nil))

      Kettle::Drift::Plugin.migrate_lockfile(context)

      expect(recorded).to eq([["drift.lock", :replace], [".kettle-drift.lock", :delete]])
      expect(File).to exist(File.join(dir, ".kettle/drift.lock"))
      expect(File).not_to exist(legacy)
    end
  end
end
