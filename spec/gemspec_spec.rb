require "rubygems"

describe "zfstools.gemspec" do
  let(:root) { File.expand_path("..", __dir__) }
  let(:spec) { Dir.chdir(root) { Gem::Specification.load("zfstools.gemspec") } }

  it "ships the three scripts as executables" do
    expect(spec.executables).to eq(%w[zfs-auto-snapshot zfs-cleanup-snapshots zfs-snapshot-mysql])
  end

  it "includes every tracked file of bin, lib and docs" do
    tracked = IO.popen(["git", "-C", root, "ls-files", "bin", "lib", "docs"], &:read).split("\n")
    expect(tracked).not_to be_empty
    expect(spec.files).to include(*tracked)
  end

  it "includes the README, the changelog and the license" do
    expect(spec.files).to include("README.md", "CHANGELOG.md", "LICENSE.txt")
  end

  it "includes only bin, lib, docs, the README, the changelog and the license" do
    stray = spec.files.reject { |f| f.start_with?("bin/", "lib/", "docs/") || %w[README.md CHANGELOG.md LICENSE.txt].include?(f) }
    expect(stray).to eq([])
  end

  it "depends at runtime only on getoptlong" do
    expect(spec.runtime_dependencies.map(&:name)).to eq(["getoptlong"])
  end

  it "is BSD-2-Clause licensed" do
    expect(spec.license).to eq("BSD-2-Clause")
  end

  it "takes its version from VERSION" do
    expect(spec.version.to_s).to eq(File.read(File.join(root, "VERSION")).strip)
  end
end
