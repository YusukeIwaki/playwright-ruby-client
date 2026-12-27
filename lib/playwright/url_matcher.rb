module Playwright
  class UrlMatcher
    # @param url [String|Regexp]
    # @param base_url [String|nil]
    def initialize(url, base_url:)
      @url = url
      @base_url = base_url
      @pattern = compile_glob(joined_url) if @url.is_a?(String)
    end

    def as_pattern
      case @url
      when String
        { glob: @url }
      when Regexp
        regex = JavaScript::Regex.new(@url)
        { regexSource: regex.source, regexFlags: regex.flag }
      else
        nil
      end
    end

    def match?(target_url)
      case @url
      when String
        @pattern.match?(target_url)
      when Regexp
        @url.match?(target_url)
      else
        false
      end
    end

    private def joined_url
      return @url if @url.start_with?('*', 'about:', 'data:', 'chrome:', 'edge:', 'file:')

      glob = @url.gsub('\\?', '?')
      return normalize_literal_url(glob) unless @base_url && !glob.include?('://')

      # Avoid interpreting escaped glob delimiters as URI syntax during resolution.
      tokens = []
      relative = glob.gsub(/[{}\\*]/) { |char| tokens << char; "__pw_glob_#{tokens.size - 1}__" }
      resolved = URI.join(normalize_literal_url(@base_url), percent_encode_literal_characters(relative))
      resolved.to_s.gsub(/__pw_glob_(\d+)__/) { |token| tokens[Regexp.last_match(1).to_i] || token }
    end

    private def normalize_literal_url(url)
      match = url.match(/\A([a-z][a-z0-9+.*-]*):\/\/([^\/?#]*)(.*)\z/i)
      return percent_encode_literal_characters(url) unless match

      scheme = match[1].downcase
      authority = match[2]
      suffix = match[3]
      suffix = "/#{suffix}" if !suffix.start_with?('/') && (scheme.include?('*') || %w[http https ws wss].include?(scheme))

      before, separator, after = authority.rpartition('@')
      if separator.empty?
        userinfo = nil
        host_port = authority
      else
        userinfo = before
        host_port = after
      end

      if host_port.start_with?('[')
        host = host_port
        port = nil
      else
        host, separator, candidate_port = host_port.rpartition(':')
        if separator.empty? || candidate_port !~ /\A\d+\z/
          host = host_port
          port = nil
        else
          port = candidate_port
        end
        host = host.split('.').map { |label| punycode_label(label.downcase) }.join('.')
      end

      port = nil if (scheme == 'http' && port == '80') || (scheme == 'https' && port == '443')
      normalized_authority = String.new
      normalized_authority << "#{userinfo}@" if userinfo
      normalized_authority << host
      normalized_authority << ":#{port}" if port
      "#{scheme}://#{normalized_authority}#{suffix}"
    end

    private def percent_encode_literal_characters(value)
      value.each_char.map do |char|
        if [' ', '"', '<', '>'].include?(char)
          format('%%%02X', char.ord)
        elsif char.ascii_only?
          char
        else
          char.encode(Encoding::UTF_8).bytes.map { |byte| format('%%%02X', byte) }.join
        end
      end.join
    end

    # RFC 3492 Punycode encoder for the non-ASCII URL host labels normalized by WHATWG URL.
    private def punycode_label(label)
      return label if label.ascii_only?

      codepoints = label.codepoints
      output = codepoints.select { |codepoint| codepoint < 0x80 }.map(&:chr).join
      basic_length = output.length
      output << '-' if basic_length > 0

      handled = basic_length
      n = 128
      delta = 0
      bias = 72
      while handled < codepoints.length
        next_codepoint = codepoints.select { |codepoint| codepoint >= n }.min
        delta += (next_codepoint - n) * (handled + 1)
        n = next_codepoint

        codepoints.each do |codepoint|
          delta += 1 if codepoint < n
          next unless codepoint == n

          q = delta
          k = 36
          loop do
            threshold = if k <= bias
                          1
                        elsif k >= bias + 26
                          26
                        else
                          k - bias
                        end
            break if q < threshold

            output << punycode_digit(threshold + ((q - threshold) % (36 - threshold)))
            q = (q - threshold) / (36 - threshold)
            k += 36
          end
          output << punycode_digit(q)
          bias = adapt_punycode_bias(delta, handled + 1, handled == basic_length)
          delta = 0
          handled += 1
        end
        delta += 1
        n += 1
      end
      "xn--#{output}"
    end

    private def punycode_digit(value)
      value < 26 ? (value + 97).chr : (value - 26 + 48).chr
    end

    private def adapt_punycode_bias(delta, points, first_time)
      delta = first_time ? delta / 700 : delta / 2
      delta += delta / points
      k = 0
      while delta > 455
        delta /= 35
        k += 36
      end
      k + ((36 * delta) / (delta + 38))
    end

    # Playwright globs treat ? and [] literally. A single star cannot
    # cross path separators, while a double star can match entire segments.
    private def compile_glob(glob)
      pattern = String.new
      in_group = false
      previous = nil
      glob.scan(/\\.|\*{2,}\/?|./m) do |token|
        case token
        when '*'
          pattern << '[^/]*'
        when /\A\*{2,}\//
          pattern << (previous == '/' ? '(?:.+/)?' : '.*/')
        when /\A\*{2,}/
          pattern << '.*'
        when '{'
          raise ArgumentError, "Invalid glob pattern #{@url.inspect}: nested '{' is not supported" if in_group

          in_group = true
          pattern << '(?:'
        when '}'
          raise ArgumentError, "Invalid glob pattern #{@url.inspect}: unmatched '}'" unless in_group

          in_group = false
          pattern << ')'
        when ','
          pattern << (in_group ? '|' : ',')
        else
          char = token[-1]
          encoded = percent_encode_literal_characters(char)
          literal = Regexp.escape(char)
          pattern << (encoded == char ? literal : "(?:#{literal}|#{encoded})")
        end
        previous = token
      end
      raise ArgumentError, "Invalid glob pattern #{@url.inspect}: unmatched '{'" if in_group

      Regexp.new("\\A#{pattern}\\z")
    end
  end
end
