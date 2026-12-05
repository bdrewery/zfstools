# Shared examples: a script given an option it does not accept, an option
# without its required argument, or an argument to an option that takes none,
# prints a one-line error and then its usage on stderr, nothing on stdout,
# exits 1, and runs nothing.
#
# script      - name of the script in bin/
# positional  - positional arguments the script would otherwise run with
# usage_args  - arguments that make the script print its usage on stdout
# arg_option  - an option that requires an argument, if the script has one
RSpec.shared_examples "a script that rejects bad options" do |script, positional, usage_args, arg_option: nil|
  let(:usage) { run_script(script, *usage_args).stdout }

  def expect_rejected(result, script)
    expect(usage).to start_with("Usage: bin/#{script} ")
    expect(result.stderr).to end_with(usage)
    expect(result.stderr.lines.length).to eq(usage.lines.length + 1)
    expect(result.stdout).to eq("")
    expect(result.status.exitstatus).to eq(1)
    expect(result.calls).to eq([])
  end

  %w[-h --help -x --bogus --dry-run=x].each do |option|
    it "with #{option} prints an error and the usage and exits 1" do
      expect_rejected(run_script(script, option, *positional), script)
    end
  end

  if arg_option
    it "with #{arg_option} lacking its argument prints an error and the usage and exits 1" do
      expect_rejected(run_script(script, *positional, arg_option), script)
    end
  end
end
