require 'enumerator'
require 'shellwords'
require 'zfstools/features'

module Zfs
  class Snapshot
    @@stale_snapshot_size = false
    attr_reader :name
    def initialize(name, used=nil)
      @name = name
      @used = used
    end

    def used
      if @used.nil? or @@stale_snapshot_size
        cmd = ["zfs", "get", "-Hp", "-o", "value", "used", @name]
        puts cmd.shelljoin if $debug
        @used = IO.popen(cmd, &:read).to_i
      end
      @used
    end

    def is_zero?
      if @used != 0
        return false
      end
      used == 0
    end

    ### List all snapshots
    def self.list(dataset=nil, options={})
      snapshots = []
      flags=[]
      flags += ["-d", "1"] if dataset and !options['recursive']
      flags << "-r" if options['recursive']
      cmd = ["zfs", "list", *flags, "-H", "-t", "snapshot", "-o", "name,used", "-S", "name"]
      cmd << dataset if dataset
      puts cmd.shelljoin if $debug
      IO.popen cmd do |io|
        io.readlines.each do |line|
          snapshot_name,used = line.chomp.split("\t")
          snapshots << self.new(snapshot_name, used.to_i)
        end
      end
      snapshots
    end

    ### Create a snapshot
    def self.create(snapshot, options = {})
      flags=[]
      flags << "-r" if options['recursive']
      cmd = ["zfs", "snapshot", *flags, *Array(snapshot)]
      cmds = [cmd]
      display = cmd.shelljoin

      if options['db']
        case options['db']
        when 'mysql'
          sql_query=<<-EOF.gsub(/^ {10}/, '')

            FLUSH LOGS;
            FLUSH TABLES WITH READ LOCK;
            SYSTEM #{cmd.shelljoin};
            UNLOCK TABLES;
          EOF
          cmds = [["mysql", "-e", sql_query]]
          display = %Q[mysql -e "#{sql_query}"]
        when 'postgresql'
          sql_pre_query = "SELECT PG_START_BACKUP('zfs-auto-snapshot');"
          sql_post_query = "SELECT PG_STOP_BACKUP();"
          cmds = [["psql", "-c", sql_pre_query, "postgres"], cmd, ["psql", "-c", sql_post_query, "postgres"]]
          display = %Q[(psql -c "#{sql_pre_query}" postgres ; #{cmd.shelljoin} ) ; psql -c "#{sql_post_query}" postgres]
        end
      end

      puts display if $debug || $verbose
      cmds.map { |c| run(c) }.last unless $dry_run
    end

    # Run a command given in array form.
    #
    # @param cmd [Array<String>] the command and its arguments
    # @return [Boolean, nil] what Kernel#system returns; nil when cmd could
    #   not be started, which is also reported on stderr, since system
    #   reports nothing then
    def self.run(cmd)
      ok = system(*cmd)
      warn "#{cmd.first}: could not be run" if ok.nil?
      ok
    end

    def self.create_many(snapshot_name, datasets, options={})
      if not options['single']
        # If any of the datasets contain a db it needs to be split out
        db_datasets = []
        datasets.reject! do |dataset|
          if dataset.db
            db_datasets << dataset
            true
          end
        end
        # Create db snapshots individually
        self.create_many(snapshot_name, db_datasets, options.merge({'single' => true}))
      end

      return if datasets.empty?

      if not options['single'] and Zfs::Features.has_multi_snap
        snapshots = []
        max_length = 0
        datasets.each do |dataset|
          snapshot = "#{dataset.name}@#{snapshot_name}"
          max_length = [snapshot.length, max_length].max
          snapshots << snapshot
        end
        # XXX: The ARG_MAX checks are not ideal here but there is
        # not yet a reason to generalize it to elsewhere.
        # Etc::sysconf https://bugs.ruby-lang.org/issues/9842 would be nice.
        if not defined?($arg_max)
          begin
            $arg_max = `getconf ARG_MAX`.chomp.to_i
          rescue Errno::ENOENT
            $arg_max = 4096
          end
          # Env slack
          $arg_max = $arg_max - 1024
        end
        # Lazy chunking
        chunks = $arg_max / max_length
        # Group by pool
        pooled_snapshots = snapshots.group_by { |snapshot| snapshot.split('@')[0].split('/')[0] }
        pooled_snapshots.each do |pool, snapshots|
          snapshots.each_slice(chunks) do |snapshots_chunk|
            self.create(snapshots_chunk, options)
          end
        end
      else
        # Have to brute force.
        threads = []
        datasets.each do |dataset|
          threads << Thread.new do
            self.create("#{dataset.name}@#{snapshot_name}",
                        'recursive' => options['recursive'] || false,
                        'db' => dataset.db)
          end
          threads.last.join unless $use_threads
        end
        threads.each { |th| th.join }
      end
    end

    ### Destroy a snapshot
    def destroy(options = {})
      # If destroying a snapshot, need to flag all other snapshot sizes as stale
      # so they will be relooked up.
      @@stale_snapshot_size = true
      # Default to deferred snapshot destroying
      flags=["-d"]
      flags << "-r" if options['recursive']
      cmd = ["zfs", "destroy", *flags, @name]
      puts cmd.shelljoin if $debug
      Snapshot.run(cmd) unless $dry_run
    end

  end
end
