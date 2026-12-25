require 'spec_helper'
require 'tmpdir'

RSpec.describe Playwright::PathUtils do
  describe '.absolute_path' do
    # Ruby also uses this encoding for the names of files and directories.
    def with_default_external(encoding)
      original_encoding = Encoding.default_external
      original_verbose = $VERBOSE
      $VERBOSE = nil
      Encoding.default_external = encoding
      yield
    ensure
      Encoding.default_external = original_encoding
      $VERBOSE = original_verbose
    end

    it 'should resolve a relative path against the current directory' do
      Dir.mktmpdir do |dir|
        Dir.chdir(dir) do
          expect(described_class.absolute_path('trace.zip')).to eq(File.join(Dir.pwd, 'trace.zip'))
        end
      end
    end

    it 'should not resolve .. in a relative path, because it may follow a symlink' do
      expect(described_class.absolute_path('link/../trace.zip')).to end_with('/link/../trace.zip')
    end

    it 'should keep the slash at the end of an absolute path' do
      expect(described_class.absolute_path('/dir/trace.zip/')).to eq('/dir/trace.zip/')
    end

    it 'should leave an empty path alone' do
      expect(described_class.absolute_path('')).to eq('')
    end

    it 'should leave nil alone' do
      expect(described_class.absolute_path(nil)).to be_nil
    end

    [
      [Encoding::US_ASCII, '日本', 'trace.zip'.encode(Encoding::US_ASCII)],
      [Encoding::US_ASCII, '日本', '記録.zip'],
      [Encoding::ISO_8859_1, '日本', 'trace.zip'],
      # On macOS, Dir.pwd converts 图片 to GBK bytes that are valid UTF-8 for another name.
      [Encoding::GBK, '图片', 'trace.zip'],
    ].each do |encoding, directory, filename|
      it "should resolve #{directory}/#{filename} when the locale is #{encoding}" do
        Dir.mktmpdir do |tmpdir|
          dir = File.join(tmpdir, directory)
          Dir.mkdir(dir)
          path = Dir.chdir(dir) do
            with_default_external(encoding) { described_class.absolute_path(filename) }
          end

          expect(path).to end_with("/#{directory}/#{filename}")
          expect(JSON.parse(JSON.generate([path]))).to eq([path])
        end
      end
    end

    it 'should accept an absolute path when the current directory has been deleted' do
      dir = Dir.mktmpdir
      path = Dir.chdir(dir) do
        Dir.rmdir(dir)
        described_class.absolute_path('/trace.zip')
      end
      expect(path).to eq('/trace.zip')
    end
  end
end
