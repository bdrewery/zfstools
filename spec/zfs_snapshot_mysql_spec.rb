# Characterization tests: they pin what bin/zfs-snapshot-mysql does today.
describe "bin/zfs-snapshot-mysql" do
  it_behaves_like "a script that rejects bad options", "zfs-snapshot-mysql", %w[tank/db], []

  let(:query) do
    "\n  FLUSH LOGS;\n  FLUSH TABLES WITH READ LOCK;\n" \
      "  SYSTEM zfs snapshot -r tank/db@2025-12-04T04:00:00;\n  UNLOCK TABLES;\n"
  end

  def run_ok(*args)
    result = run_script("zfs-snapshot-mysql", *args)
    expect(result.stderr).to eq("")
    expect(result.status).to be_success
    result
  end

  it "prints usage and does nothing without a dataset" do
    result = run_ok
    expect(result.stdout).to start_with("Usage: bin/zfs-snapshot-mysql [-dnv] DATASET\n")
    expect(result.calls).to eq([])
  end

  it "flushes, locks, snapshots recursively and unlocks in one mysql call" do
    result = run_ok("tank/db")
    expect(result.stdout).to eq("")
    expect(result.calls).to eq([["mysql", "-e", query]])
  end

  it "escapes the snapshot name once for the shell mysql's SYSTEM runs" do
    result = run_ok("tank/my db")
    expect(result.calls).to eq([["mysql", "-e", query.sub("tank/db", 'tank/my\ db')]])
  end

  it "with -n does not call mysql" do
    result = run_ok("-n", "tank/db")
    expect(result.calls).to eq([])
  end

  it "with -v prints the mysql command" do
    result = run_ok("-v", "tank/db")
    expect(result.stdout).to eq(%(mysql -e "#{query}"\n))
  end

  it "with -d prints the mysql command" do
    result = run_ok("-d", "tank/db")
    expect(result.stdout).to eq(%(mysql -e "#{query}"\n))
  end
end
