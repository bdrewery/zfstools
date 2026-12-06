Gem::Specification.new do |s|
  s.name = "zfstools"
  s.version = File.read(File.join(__dir__, "VERSION")).strip
  s.authors = ["Bryan Drewery"]
  s.email = "bryan@shatow.net"
  s.homepage = "https://github.com/bdrewery/zfstools"
  s.license = "BSD-2-Clause"
  s.summary = "Various scripts for administrating ZFS."
  s.description = "ZFS admin scripts, such as automatic snapshots, mysql snapshotting, scrubbing, etc."

  s.files = Dir["bin/*", "lib/**/*.rb", "docs/*.md", "README.md", "CHANGELOG.md", "LICENSE.txt"]
  s.bindir = "bin"
  s.executables = ["zfs-auto-snapshot", "zfs-cleanup-snapshots", "zfs-snapshot-mysql"]
  s.require_paths = ["lib"]

  s.add_dependency "getoptlong"
end
