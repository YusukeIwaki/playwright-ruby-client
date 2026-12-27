module Playwright
  # Apply the context default only at query boundaries. Intermediate nodes
  # (including display:contents parents) need not themselves be visible.
  module VisibleSelector
    module_function

    def restrict(selector, restrict_result: true)
      result = []
      explicit = false
      parts(selector).each do |part|
        engine, separator, body = part.partition('=')
        case engine.strip.sub(/\A\*/, '')
        when 'nth'
          result << 'visible=true' unless explicit || result.empty?
          explicit = true
        when 'internal:describe'
          # Descriptions do not change the previous visibility constraint.
        when 'visible'
          explicit = true
        when 'internal:has', 'internal:has-not', 'internal:and', 'internal:or', 'internal:chain',
             'left-of', 'right-of', 'above', 'below', 'near'
          explicit = false
          part = engine + separator + nested(body)
        else
          explicit = false
        end
        result << part
      end
      result << 'visible=true' if restrict_result && !explicit
      result.join(' >> ')
    end

    def nested(body)
      inner, distance = JSON.parse("[#{body}]")
      return body unless inner.is_a?(String)

      restricted = restrict(inner, restrict_result: false)
      return body if restricted == inner

      [restricted.to_json, distance].compact.join(', ')
    rescue JSON::ParserError
      body # Let the driver report malformed selectors.
    end

    # Like parseSelectorString, ignore escaped and quoted >> separators.
    def parts(selector)
      return [selector] unless selector.include?('>>')

      parts = []
      quote = nil
      start = 0
      index = 0
      while index < selector.length
        char = selector[index]
        if char == '\\'
          index += 1
        elsif char == quote
          quote = nil
        elsif !quote && %q{"'`}.include?(char) && !selector[start...index].match?(/\A\s*text\s*=.+/)
          quote = char
        elsif !quote && selector[index, 2] == '>>'
          parts << selector[start...index].strip
          index += 1
          start = index + 1
        end
        index += 1
      end
      parts << selector[start..-1].strip
    end
  end
end
