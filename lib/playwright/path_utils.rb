require 'pathname'

module Playwright
  module PathUtils
    module_function

    def zip_path?(path)
      path.match?(/\.zip\z/i)
    end

    def har_path(path, remote:)
      # Only Ruby opens a remote HAR archive. Windows and macOS use Unicode
      # filenames, but other Unix systems can use arbitrary bytes.
      return absolute_path(path) unless remote && !File::ALT_SEPARATOR && !RUBY_PLATFORM.include?('darwin')

      path = File.path(path) unless path.is_a?(String)
      return absolute_path(path) unless path.encoding.ascii_compatible? && zip_path?(path.b)

      # Resolve the directory now, even if the caller changes it before export.
      path = path.b
      path.start_with?('/') ? path : File.join(File.absolute_path('.').b, path)
    end

    # Playwright 1.66 and later only accept absolute paths.
    # An empty path means "not set", so it is left alone.
    def absolute_path(path)
      return if path.nil?
      path = File.path(path) unless path.is_a?(String)
      return path if path.empty?

      path = utf8(path)
      if File::ALT_SEPARATOR
        # Resolve only the drive's current directory (C:.) or the current root (\.).
        # Expanding the full path would turn capture.zip/. into a writable ZIP.
        prefix = path[%r{\A(?:[a-z]:|[/\\])(?![/\\])}i]
        if prefix
          base = utf8(File.absolute_path("#{prefix}."))
          return File.join(base, path[prefix.length..-1])
        end
      end

      # Let the filesystem resolve .. after symlinks and preserve trailing separators.
      return path if Pathname.new(path).absolute?

      # Not Dir.pwd, which macOS converts to the locale's encoding.
      File.join(utf8(File.absolute_path('.')), path)
    end

    # Ruby can label raw UTF-8 filesystem bytes with the locale's encoding.
    # For other encodings, honor the caller's encoding even if the bytes look like UTF-8.
    def utf8(name)
      if name.encoding == Encoding::BINARY || name.encoding == Encoding.find('filesystem') || !name.valid_encoding?
        utf8_name = name.dup.force_encoding(Encoding::UTF_8)
        return utf8_name if utf8_name.valid_encoding?
      end
      name.encode(Encoding::UTF_8)
    end
    private_class_method :utf8
  end
end
