# Preloaded into the script under test (ruby -r) so snapshot names are
# reproducible. Only active when ZFSTOOLS_TEST_NOW (epoch seconds) is set.
if ENV["ZFSTOOLS_TEST_NOW"]
  Time.singleton_class.prepend(Module.new do
    def now(**options)
      Time.at(Integer(ENV["ZFSTOOLS_TEST_NOW"]), **options)
    end
  end)
end
