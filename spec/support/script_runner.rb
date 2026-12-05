require "open3"
require "rbconfig"
require "tmpdir"

# Runs a script from bin/ as a child process against fake zfs, zpool, getconf,
# mysql and psql commands (spec/fixtures/fakebin) and a frozen clock, so
# specs can assert the exact commands the script issues.
module ScriptRunner
  REPO_ROOT = File.expand_path("../..", __dir__)
  FAKEBIN = File.join(REPO_ROOT, "spec", "fixtures", "fakebin")
  FREEZE_TIME = File.join(REPO_ROOT, "spec", "fixtures", "freeze_time.rb")
  # 2025-12-04 12:00:00 UTC, which is 04:00 in America/Los_Angeles.
  NOW = 1764849600

  # stdout, stderr and status (Process::Status) of the run, and calls: every
  # fake invoked, in order, each as [command, *argv].
  Result = Struct.new(:stdout, :stderr, :status, :calls)

  # Run bin/<name> with args under env -i semantics (only PATH, HOME, TZ, LANG,
  # BUNDLE_GEMFILE and the fake-control variables are set).
  #
  # fixtures (each optional; an absent one makes the fake behave as a host
  # without it, and an absent :datasets or :snapshots lists nothing):
  #   :datasets        Array of "name\ttype\t<props...>" lines (or a String),
  #                    printed by `zfs list -t filesystem,volume`
  #   :snapshots       Array of "name\tused" lines (or a String), newest first,
  #                    printed by `zfs list -t snapshot`
  #   :zpool_features  Array of "pool\tproperty\tvalue" lines (or a String),
  #                    printed by `zpool get`; absent means zpool exits 1
  #   :arg_max         Integer printed by `getconf ARG_MAX` (default 262144)
  #   :used            Hash snapshot name => bytes for `zfs get ... used`
  #                    (default 0)
  def run_script(name, *args, fixtures: {})
    Dir.mktmpdir("zfstools-spec-") do |dir|
      fixture_dir = File.join(dir, "fixtures")
      home = File.join(dir, "home")
      log = File.join(dir, "calls.log")
      [fixture_dir, home].each { |d| Dir.mkdir(d) }
      File.write(log, "")
      write_fixtures(fixture_dir, fixtures)

      env = {
        "PATH" => [FAKEBIN, ENV["PATH"]].compact.join(File::PATH_SEPARATOR),
        "HOME" => home,
        "TZ" => "America/Los_Angeles",
        "LANG" => "C",
        "BUNDLE_GEMFILE" => File.join(REPO_ROOT, "Gemfile"),
        "ZFSTOOLS_TEST_FIXTURES" => fixture_dir,
        "ZFSTOOLS_TEST_LOG" => log,
        "ZFSTOOLS_TEST_NOW" => NOW.to_s,
      }
      cmd = [RbConfig.ruby, "-rbundler/setup", "-r#{FREEZE_TIME}", "bin/#{name}", *args]
      stdout, stderr, status = Open3.capture3(env, *cmd, chdir: REPO_ROOT, unsetenv_others: true)
      Result.new(stdout, stderr, status, parse_calls(File.binread(log)))
    end
  end

  private

  def write_fixtures(dir, fixtures)
    lines = lambda { |v| Array(v).map { |line| "#{line}\n" }.join }
    File.write(File.join(dir, "datasets"), lines.call(fixtures[:datasets]))
    File.write(File.join(dir, "snapshots"), lines.call(fixtures[:snapshots]))
    File.write(File.join(dir, "zpool_features"), lines.call(fixtures[:zpool_features])) if fixtures[:zpool_features]
    File.write(File.join(dir, "arg_max"), "#{fixtures[:arg_max]}\n") if fixtures[:arg_max]
    if fixtures[:used]
      File.write(File.join(dir, "used"), fixtures[:used].map { |n, b| "#{n}\t#{b}\n" }.join)
    end
  end

  def parse_calls(raw)
    raw.force_encoding(Encoding::UTF_8).split("\x1e").map { |record| record.split("\x1f", -1) }
  end
end
