# Characterization tests: they pin what bin/zfs-cleanup-snapshots does today.
# The script currently needs two or more positional arguments to clean up
# (usage if ARGV.length < 2); the examples below pass two for that reason.
describe "bin/zfs-cleanup-snapshots" do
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

  it "destroys the zero-sized snapshots but the newest, rechecking sizes after each destroy" do
    result = run_ok("x", "y")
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
    result = run_ok("x", "y", fixtures: fixtures.merge(snapshots: lines))
    expect(destroys(result)).to eq([%w[zfs destroy -d tank@a]])
  end

  it "with -n asks sizes but destroys nothing" do
    result = run_ok("-n", "x", "y")
    expect(destroys(result)).to eq([])
    expect(result.calls).to eq([
      snapshot_query,
      dataset_query,
      %w[zfs get -Hp -o value used tank@a],
    ])
  end

  it "with -P limits both queries to the pool" do
    result = run_ok("-P", "tank", "x", "y")
    expect(result.calls.first(2)).to eq([snapshot_query + %w[tank], dataset_query + %w[-r tank]])
  end

  it "with -v reports each destroy before running it" do
    result = run_ok("-v", "x", "y")
    expect(result.stdout).to eq(
      "Destroying zero-sized snapshot: tank@b\n" \
      "Destroying zero-sized snapshot: tank@a\n"
    )
  end

  it "with -d echoes every command it runs" do
    result = run_ok("-d", "x", "y")
    expect(result.stdout).to eq(
      "zfs list -r -H -t snapshot -o name,used -S name\n" \
      "zfs list -H -t filesystem,volume -o name,type -s name\n" \
      "zfs destroy -d tank@b\n" \
      "zfs get -Hp -o value used tank@a\n" \
      "zfs destroy -d tank@a\n"
    )
  end

  # @@stale_snapshot_size is shared by all threads, so which `zfs get` calls
  # happen varies run to run; only the destroys are stable.
  it "with -p destroys the same snapshots" do
    result = run_ok("-p", "x", "y")
    expect(destroys(result)).to match_array([%w[zfs destroy -d tank@b], %w[zfs destroy -d tank@a]])
  end
end
