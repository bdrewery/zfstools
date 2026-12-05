# Characterization tests: they pin what bin/zfs-cleanup-snapshots does. As in
# v0.3.6, it takes options only and cleans up with no positional arguments;
# any positional argument prints usage (usage if ARGV.length > 0).
describe "bin/zfs-cleanup-snapshots" do
  it_behaves_like "a script that rejects bad options", "zfs-cleanup-snapshots", [], %w[x], arg_option: "-P"

  let(:datasets) { ["tank\tfilesystem"] }
  # Newest first, as `zfs list -S name` prints them; all unused.
  let(:snapshots) { %w[c b a].map { |n| "tank@#{n}\t0" } }
  let(:fixtures) { { datasets: datasets, snapshots: snapshots } }

  def snapshot_query
    %w[zfs list -r -H -t snapshot -o name,used -S name]
  end

  def dataset_query
    %w[zfs list -H -t filesystem,volume -o name,type -s name]
  end

  def run_ok(*args, fixtures: self.fixtures)
    result = run_script("zfs-cleanup-snapshots", *args, fixtures: fixtures)
    expect(result.stderr).to eq("")
    expect(result.status).to be_success
    result
  end

  def destroys(result)
    result.calls.select { |c| c[0] == "zfs" && c[1] == "destroy" }
  end

  it "prints usage, exits 0 and does nothing with one positional argument" do
    result = run_ok("x")
    expect(result.stdout).to start_with("Usage: bin/zfs-cleanup-snapshots [-dnv]\n")
    expect(result.calls).to eq([])
  end

  it "prints usage, exits 0 and does nothing with two positional arguments" do
    result = run_ok("x", "y")
    expect(result.stdout).to start_with("Usage: bin/zfs-cleanup-snapshots [-dnv]\n")
    expect(result.calls).to eq([])
  end

  context "with several datasets and a snapshot that has data" do
    let(:datasets) { ["tank\tfilesystem", "tank/x\tfilesystem"] }
    let(:snapshots) do
      %w[tank@c tank@b tank@zfs-auto-snap_hourly-1 tank@a tank/x@e tank/x@d].map { |n| "#{n}\t0" }
    end

    it "cleans up with no arguments, keeping the newest zero-sized snapshot of each dataset and any the recheck finds holding data" do
      result = run_ok(fixtures: fixtures.merge(used: { "tank@a" => 4096 }))
      expect(result.stdout).to eq("")
      expect(result.calls).to eq([
        snapshot_query,
        dataset_query,
        %w[zfs destroy -d tank@b],
        %w[zfs get -Hp -o value used tank@a],
        %w[zfs get -Hp -o value used tank/x@d],
        %w[zfs destroy -d tank/x@d],
      ])
    end
  end

  it "destroys the zero-sized snapshots but the newest, rechecking sizes after each destroy" do
    result = run_ok
    expect(result.stdout).to eq("")
    expect(result.calls).to eq([
      snapshot_query,
      dataset_query,
      %w[zfs destroy -d tank@b],
      %w[zfs get -Hp -o value used tank@a],
      %w[zfs destroy -d tank@a],
    ])
  end

  it "keeps snapshots of the script's own prefix and those with data" do
    lines = ["tank@zfs-auto-snap_hourly-2025-12-04-04h00\t0", "tank@c\t0", "tank@b\t5", "tank@a\t0"]
    result = run_ok(fixtures: fixtures.merge(snapshots: lines))
    expect(destroys(result)).to eq([%w[zfs destroy -d tank@a]])
  end

  it "with -n asks sizes but destroys nothing" do
    result = run_ok("-n")
    expect(destroys(result)).to eq([])
    expect(result.calls).to eq([
      snapshot_query,
      dataset_query,
      %w[zfs get -Hp -o value used tank@a],
    ])
  end

  it "with -P limits both queries to the pool" do
    result = run_ok("-P", "tank")
    expect(result.calls.first(2)).to eq([snapshot_query + %w[tank], dataset_query + %w[-r tank]])
  end

  it "with -v reports each destroy before running it" do
    result = run_ok("-v")
    expect(result.stdout).to eq(
      "Destroying zero-sized snapshot: tank@b\n" \
      "Destroying zero-sized snapshot: tank@a\n"
    )
  end

  it "with -d echoes every command it runs" do
    result = run_ok("-d")
    expect(result.stdout).to eq(
      "zfs list -r -H -t snapshot -o name,used -S name\n" \
      "zfs list -H -t filesystem,volume -o name,type -s name\n" \
      "zfs destroy -d tank@b\n" \
      "zfs get -Hp -o value used tank@a\n" \
      "zfs destroy -d tank@a\n"
    )
  end

  # Only the destroys are compared: @@stale_snapshot_size is shared by all
  # threads, so the `zfs get` calls would vary run to run if datasets were added.
  it "with -p destroys the same snapshots" do
    result = run_ok("-p")
    expect(destroys(result)).to match_array([%w[zfs destroy -d tank@b], %w[zfs destroy -d tank@a]])
  end
end
