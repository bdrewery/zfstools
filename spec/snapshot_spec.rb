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
end
