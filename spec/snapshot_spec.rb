require File.expand_path(File.dirname(__FILE__) + '/spec_helper')

describe Zfs::Snapshot do
  describe ".run" do
    it "reports a command that cannot be started on stderr and returns nil" do
      result = :unset
      expect { result = Zfs::Snapshot.run(["zfstools-spec-no-such-command", "x"]) }
        .to output("zfstools-spec-no-such-command: could not be run\n").to_stderr
      expect(result).to be_nil
    end
  end

  describe ".create" do
    it "snapshots and stops the backup even when PG_START_BACKUP fails" do
      start = ["psql", "-c", "SELECT PG_START_BACKUP('zfs-auto-snapshot');", "postgres"]
      snap = ["zfs", "snapshot", "tank/pg@x"]
      stop = ["psql", "-c", "SELECT PG_STOP_BACKUP();", "postgres"]
      allow(Zfs::Snapshot).to receive(:run).with(start).and_return(false)
      allow(Zfs::Snapshot).to receive(:run).with(snap).and_return(false)
      allow(Zfs::Snapshot).to receive(:run).with(stop).and_return(true)

      expect(Zfs::Snapshot.create("tank/pg@x", 'db' => 'postgresql')).to be(true)

      expect(Zfs::Snapshot).to have_received(:run).with(start).ordered
      expect(Zfs::Snapshot).to have_received(:run).with(snap).ordered
      expect(Zfs::Snapshot).to have_received(:run).with(stop).ordered
    end
  end
end
