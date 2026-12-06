# Characterization tests: they pin what bin/zfs-auto-snapshot does today,
# defects included, by running it against fake zfs, zpool, getconf, mysql and
# psql commands (see ScriptRunner). They are not a statement of intended
# behavior where a comment below says "defect".
describe "bin/zfs-auto-snapshot" do
  it_behaves_like "a script that rejects bad options", "zfs-auto-snapshot", %w[hourly 24], [], arg_option: "-P"

  def new_snap
    "zfs-auto-snap_hourly-2025-12-04-04h00"
  end

  def dataset_query
    %w[zfs list -H -t filesystem,volume
       -o name,type,com.sun:auto-snapshot:hourly,com.sun:auto-snapshot,mounted -s name]
  end

  def snapshot_query
    %w[zfs list -r -H -t snapshot -o name,used -S name]
  end

  def zpool_query
    %w[zpool get -H -p -o name,property,value feature@bookmarks]
  end

  def bookmarks
    ["tank\tfeature@bookmarks\tenabled"]
  end

  # A `zfs list -H` dataset line; "-" is an unset property.
  def ds(name, type: "filesystem", hourly: "-", auto: "true", mounted: "yes")
    [name, type, hourly, auto, mounted].join("\t")
  end

  # A `zfs list -t snapshot` line; interval and day pick the snapshot name.
  def snap(dataset, day, used = 100, interval: "hourly", prefix: "zfs-auto-snap")
    name = "#{dataset}@#{prefix}_#{interval}-2025-12-#{format('%02d', day)}-04h00"
    ["#{name}\t#{used}", name]
  end

  def run_ok(*args, fixtures: {}, stdout: "")
    result = run_script("zfs-auto-snapshot", *args, fixtures: fixtures)
    expect(result.stdout).to eq(stdout) if stdout
    expect(result.stderr).to eq("")
    expect(result.status).to be_success
    result
  end

  def commands(result, command, verb)
    result.calls.select { |c| c[0] == command && c[1] == verb }
  end

  it "prints usage and does nothing with fewer than 2 arguments" do
    result = run_ok("hourly", stdout: nil)
    expect(result.stdout).to start_with("Usage: bin/zfs-auto-snapshot [-dknpuv] <INTERVAL> <KEEP>\n")
    expect(result.calls).to eq([])
  end

  describe "dataset query" do
    it "lists every filesystem and volume with the interval's override property" do
      result = run_ok("hourly", "2")
      expect(result.calls.first).to eq(dataset_query)
    end

    it "limits the dataset and snapshot queries to the pool given with -P" do
      result = run_ok("-P", "tank", "hourly", "2")
      expect(result.calls).to eq([dataset_query + %w[-r tank], snapshot_query + %w[tank]])
    end

    it "passes the -P value to zfs as one argument" do
      result = run_ok("-P", "tank/my data", "hourly", "2")
      expect(result.calls).to eq([dataset_query + ["-r", "tank/my data"], snapshot_query + ["tank/my data"]])
    end
  end

  describe "dataset selection" do
    let(:datasets) do
      [
        ds("tank"),
        ds("tank/off", auto: "false"),
        ds("tank/ovr", hourly: "false"),
        ds("tank/unmounted", mounted: "no"),
        ds("tank/vol", type: "volume", mounted: "-"),
        ds("tank/db", auto: "mysql"),
        ds("tank/pg", auto: "postgresql"),
      ]
    end

    it "snapshots true, mysql and postgresql datasets, postgresql as true, and skips false, overridden and unmounted ones" do
      result = run_ok("hourly", "2", fixtures: { datasets: datasets })
      expect(result.calls).to eq([
        dataset_query,
        zpool_query,
        ["zfs", "snapshot", "tank@#{new_snap}"],
        ["mysql", "-e", "\n  FLUSH LOGS;\n  FLUSH TABLES WITH READ LOCK;\n" \
                        "  SYSTEM zfs snapshot -r tank/db@#{new_snap};\n  UNLOCK TABLES;\n"],
        ["zfs", "snapshot", "-r", "tank/vol@#{new_snap}"],
        ["zfs", "snapshot", "-r", "tank/pg@#{new_snap}"],
        snapshot_query,
      ])
    end

    it "does not wrap a true parent of a postgresql dataset in psql" do
      result = run_ok("hourly", "2", fixtures: { datasets: [ds("tank"), ds("tank/pg", auto: "postgresql")] })
      expect(result.calls).to eq([dataset_query, zpool_query, ["zfs", "snapshot", "-r", "tank@#{new_snap}"], snapshot_query])
    end

    it "keeps the mysql lock for a mysql parent of a postgresql dataset" do
      result = run_ok("hourly", "2", fixtures: { datasets: [ds("tank/db", auto: "mysql"), ds("tank/db/pg", auto: "postgresql")] })
      expect(result.calls).to eq([
        dataset_query,
        ["mysql", "-e", "\n  FLUSH LOGS;\n  FLUSH TABLES WITH READ LOCK;\n" \
                        "  SYSTEM zfs snapshot -r tank/db@#{new_snap};\n  UNLOCK TABLES;\n"],
        snapshot_query,
      ])
    end

    it "makes no snapshot, mysql or psql call when no dataset is eligible" do
      result = run_ok("hourly", "2", fixtures: { datasets: [ds("tank", auto: "false"), ds("tank/x", auto: "-")] })
      expect(result.calls).to eq([dataset_query, snapshot_query])
    end

    it "snapshots a dataset recursively when only a dataset sharing its name prefix is excluded" do
      result = run_ok("hourly", "2", fixtures: { datasets: [ds("tank"), ds("tank/a"), ds("tank/ab", auto: "false")] })
      expect(commands(result, "zfs", "snapshot")).to eq([
        ["zfs", "snapshot", "tank@#{new_snap}"],
        ["zfs", "snapshot", "-r", "tank/a@#{new_snap}"],
      ])
    end

    it "does not snapshot a dataset through mysql when only a dataset sharing its name prefix is mysql" do
      result = run_ok("hourly", "2", fixtures: { datasets: [ds("tank/a"), ds("tank/ab", auto: "mysql")] })
      expect(result.calls.drop(1)).to eq([
        ["mysql", "-e", "\n  FLUSH LOGS;\n  FLUSH TABLES WITH READ LOCK;\n" \
                        "  SYSTEM zfs snapshot -r tank/ab@#{new_snap};\n  UNLOCK TABLES;\n"],
        zpool_query,
        ["zfs", "snapshot", "-r", "tank/a@#{new_snap}"],
        snapshot_query,
      ])
    end

    it "neither snapshots nor expires a dataset with an unrecognized value such as cleanup_only" do
      lines = [3, 2, 1].map { |d| snap("tank/co", d)[0] }
      result = run_ok("hourly", "1", fixtures: { datasets: [ds("tank/co", auto: "cleanup_only")], snapshots: lines })
      expect(result.calls).to eq([dataset_query, snapshot_query])
    end

    it "passes a dataset name containing a space as one argument" do
      name = "tank/my data"
      snapshots = [snap(name, 3)[0], snap(name, 2)[0]]
      result = run_ok("hourly", "1", fixtures: { datasets: [ds(name)], snapshots: snapshots })
      expect(commands(result, "zfs", "snapshot")).to eq([["zfs", "snapshot", "-r", "#{name}@#{new_snap}"]])
      expect(commands(result, "zfs", "destroy")).to eq([["zfs", "destroy", "-d", "tank/my data@zfs-auto-snap_hourly-2025-12-02-04h00"]])
    end
  end

  describe "snapshot creation" do
    let(:three) { [ds("tank/a"), ds("tank/b"), ds("tank/c")] }
    let(:names) { %w[a b c].map { |n| "tank/#{n}@#{new_snap}" } }

    it "creates one snapshot per dataset when zpool reports no bookmarks feature" do
      result = run_ok("hourly", "2", fixtures: { datasets: three })
      expect(result.calls).to eq([
        dataset_query,
        zpool_query,
        ["zfs", "snapshot", "-r", names[0]],
        ["zfs", "snapshot", "-r", names[1]],
        ["zfs", "snapshot", "-r", names[2]],
        snapshot_query,
      ])
    end

    it "creates the same snapshots under -p" do
      result = run_ok("-p", "hourly", "2", fixtures: { datasets: three })
      # The snapshot threads may finish in any order.
      expect(commands(result, "zfs", "snapshot")).to match_array(names.map { |n| ["zfs", "snapshot", "-r", n] })
    end

    it "creates one snapshot command per pool when zpool reports the bookmarks feature" do
      datasets = [ds("tank/a"), ds("tank/b"), ds("other/c")]
      result = run_ok("hourly", "2", fixtures: { datasets: datasets, zpool_features: bookmarks })
      expect(result.calls).to eq([
        dataset_query,
        zpool_query,
        %w[getconf ARG_MAX],
        ["zfs", "snapshot", "-r", names[0], names[1]],
        ["zfs", "snapshot", "-r", "other/c@#{new_snap}"],
        snapshot_query,
      ])
    end

    it "splits a pool's snapshots into chunks that fit ARG_MAX less 1024 bytes of slack" do
      arg_max = 1024 + 2 * names[0].length
      result = run_ok("hourly", "2", fixtures: { datasets: three, zpool_features: bookmarks, arg_max: arg_max })
      expect(commands(result, "zfs", "snapshot")).to eq([
        ["zfs", "snapshot", "-r", names[0], names[1]],
        ["zfs", "snapshot", "-r", names[2]],
      ])
    end

    it "chunks non-recursive snapshots the same way" do
      datasets = three.flat_map { |line| [line, ds("#{line.split("\t")[0]}/x", auto: "false")] }
      arg_max = 1024 + 2 * names[0].length
      result = run_ok("hourly", "2", fixtures: { datasets: datasets, zpool_features: bookmarks, arg_max: arg_max })
      expect(commands(result, "zfs", "snapshot")).to eq([
        ["zfs", "snapshot", names[0], names[1]],
        ["zfs", "snapshot", names[2]],
      ])
    end

    it "makes no getconf call when zpool prints nothing" do
      result = run_ok("hourly", "2", fixtures: { datasets: three })
      expect(result.calls.map(&:first)).to eq(%w[zfs zpool zfs zfs zfs zfs])
    end

    it "names snapshots with the local time by default" do
      result = run_ok("hourly", "2", fixtures: { datasets: [ds("tank")] })
      expect(commands(result, "zfs", "snapshot")).to eq([["zfs", "snapshot", "-r", "tank@zfs-auto-snap_hourly-2025-12-04-04h00"]])
    end

    it "names snapshots with the UTC time and a U suffix under -u" do
      result = run_ok("-u", "hourly", "2", fixtures: { datasets: [ds("tank")] })
      expect(commands(result, "zfs", "snapshot")).to eq([["zfs", "snapshot", "-r", "tank@zfs-auto-snap_hourly-2025-12-04-12h00U"]])
    end

    it "uses the prefix given with -s" do
      result = run_ok("-s", "myprefix", "hourly", "2", fixtures: { datasets: [ds("tank")] })
      expect(commands(result, "zfs", "snapshot")).to eq([["zfs", "snapshot", "-r", "tank@myprefix_hourly-2025-12-04-04h00"]])
    end
  end

  describe "expiry" do
    let(:datasets) { [ds("tank"), ds("tank/off", auto: "false")] }

    it "destroys only the oldest snapshots of the interval beyond KEEP, on included datasets" do
      lines = []
      lines += [4, 3, 2, 1].map { |d| snap("tank", d)[0] }
      lines += [4, 3].map { |d| snap("tank", d, 100, interval: "daily")[0] }
      lines << snap("tank", 4, 100, prefix: "other")[0]
      lines << snap("tank/off", 1)[0]
      result = run_ok("hourly", "2", fixtures: { datasets: datasets, snapshots: lines })
      expect(result.calls).to eq([
        dataset_query,
        zpool_query,
        ["zfs", "snapshot", "tank@#{new_snap}"],
        snapshot_query,
        ["zfs", "destroy", "-d", snap("tank", 2)[1]],
        ["zfs", "destroy", "-d", snap("tank", 1)[1]],
      ])
    end

    it "creates nothing and destroys every snapshot of the interval when KEEP is 0" do
      lines = [snap("tank", 4, 0)[0], snap("tank", 3)[0]]
      result = run_ok("hourly", "0", fixtures: { datasets: datasets, snapshots: lines })
      expect(result.calls).to eq([
        dataset_query,
        snapshot_query,
        ["zfs", "destroy", "-d", snap("tank", 4)[1]],
        ["zfs", "destroy", "-d", snap("tank", 3)[1]],
      ])
    end

    context "with zero-sized snapshots" do
      let(:lines) { [snap("tank", 4, 0)[0], snap("tank", 3, 0)[0], snap("tank", 2, 0)[0], snap("tank", 1, 100)[0]] }

      it "destroys them except the newest, rechecking sizes after the first destroy" do
        result = run_ok("hourly", "2", fixtures: { datasets: datasets, snapshots: lines })
        expect(result.calls.drop(4)).to eq([
          ["zfs", "destroy", "-d", snap("tank", 3)[1]],
          ["zfs", "get", "-Hp", "-o", "value", "used", snap("tank", 2)[1]],
          ["zfs", "destroy", "-d", snap("tank", 2)[1]],
        ])
      end

      it "treats them like any other snapshot under -k" do
        result = run_ok("-k", "hourly", "2", fixtures: { datasets: datasets, snapshots: lines })
        expect(result.calls.drop(4)).to eq([
          ["zfs", "destroy", "-d", snap("tank", 2)[1]],
          ["zfs", "destroy", "-d", snap("tank", 1)[1]],
        ])
      end

      it "keeps a snapshot whose size the recheck reports as non-zero, then expires beyond KEEP" do
        used = { snap("tank", 2)[1] => 4096 }
        result = run_ok("hourly", "2", fixtures: { datasets: datasets, snapshots: lines, used: used })
        expect(result.calls.drop(4)).to eq([
          ["zfs", "destroy", "-d", snap("tank", 3)[1]],
          ["zfs", "get", "-Hp", "-o", "value", "used", snap("tank", 2)[1]],
          ["zfs", "destroy", "-d", snap("tank", 1)[1]],
        ])
      end
    end
  end

  describe "output flags" do
    let(:fixtures) do
      { datasets: [ds("tank")], snapshots: [snap("tank", 3, 0)[0], snap("tank", 2, 0)[0]] }
    end

    it "does not create or destroy anything under -n" do
      result = run_ok("-n", "hourly", "1", fixtures: fixtures)
      expect(result.stdout).to eq("")
      expect(result.calls).to eq([dataset_query, zpool_query, snapshot_query])
    end

    it "shows the commands it runs and zero-sized snapshots it destroys under -v" do
      result = run_ok("-v", "hourly", "1", fixtures: fixtures, stdout: nil)
      expect(result.stdout).to eq(
        "zfs snapshot -r tank@#{new_snap}\n" \
        "Destroying zero-sized snapshot: #{snap("tank", 2)[1]}\n"
      )
    end

    it "shows every command, queries included, under -d" do
      result = run_ok("-d", "hourly", "1", fixtures: fixtures, stdout: nil)
      expect(result.stdout).to eq(
        "zfs list -H -t filesystem,volume -o name,type,com.sun:auto-snapshot:hourly,com.sun:auto-snapshot,mounted -s name\n" \
        "zpool get -H -p -o name,property,value feature@bookmarks 2>/dev/null\n" \
        "zfs snapshot -r tank@#{new_snap}\n" \
        "zfs list -r -H -t snapshot -o name,used -S name\n" \
        "zfs destroy -d #{snap("tank", 2)[1]}\n"
      )
    end
  end
end
