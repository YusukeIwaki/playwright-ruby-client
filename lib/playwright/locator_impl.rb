require_relative './visible_selector'
require 'json'
require_relative './locator_utils'

module Playwright
  define_api_implementation :LocatorImpl do
    include LocatorUtils

    def initialize(frame:, selector:, has: nil, hasNot: nil, hasNotText: nil, hasText: nil, visible: nil, locator_code: nil)
      @frame = frame
      @locator_code = locator_code
      selector_scopes = [selector]

      if hasText
        selector_scopes << "internal:has-text=#{escape_for_text_selector(hasText, false)}"
      end

      if has
        unless same_frame?(has)
          raise DifferentFrameError.new('has')
        end
        selector_scopes << "internal:has=#{has.send(:selector_json)}"
      end

      if hasNotText
        selector_scopes << "internal:has-not-text=#{escape_for_text_selector(hasNotText, false)}"
      end

      if hasNot
        unless same_frame?(hasNot)
          raise DifferentFrameError.new('hasNot')
        end
        selector_scopes << "internal:has-not=#{hasNot.send(:selector_json)}"
      end

      if [true, false].include?(visible)
        selector_scopes << "visible=#{visible}"
      end

      @selector = selector_scopes.join(' >> ')
    end

    def to_s
      custom_description = description
      return custom_description if custom_description
      return @locator_code if @locator_code

      local_utils = @frame.instance_variable_get(:@connection).local_utils
      return "Locator@#{@selector}" unless local_utils

      local_utils.as_locator_description(@selector)
    end

    def within(locator)
      locator.locator(self)
    end

    private def to_protocol
      {
        frame: @frame.channel,
        selector: selector_for_query,
      }
    end

    class DifferentFrameError < StandardError
      def initialize(method_name)
        super("Inner \"#{method_name}\" locator must belong to the same frame.")
      end
    end

    private def same_frame?(other)
      @frame == other.instance_variable_get(:@frame)
    end

    private def selector_for_query
      return @selector unless page.context.locate_only_visible?

      @visible_selector ||= VisibleSelector.restrict(@selector)
    end

    private def selector_json
      @selector.to_json
    end

    private def _timeout(timeout)
      @frame.send(:_timeout, timeout)
    end

    private def with_element(timeout: nil, &block)
      timeout_or_default = _timeout(timeout)
      start_time = Time.now

      handle = @frame.wait_for_selector(selector_for_query, strict: true, state: 'attached', timeout: timeout_or_default)
      unless handle
        raise "Could not resolve #{selector_for_query} to DOM Element"
      end

      call_options = {
        timeout: (timeout_or_default - (Time.now - start_time) * 1000).to_i,
      }

      begin
        block.call(handle, call_options)
      ensure
        handle.dispose
      end
    end

    def page
      @frame.page
    end

    def bounding_box(timeout: nil)
      with_element(timeout: timeout) do |handle|
        handle.bounding_box
      end
    end

    def check(
          force: nil,
          noWaitAfter: nil,
          position: nil,
          scroll: nil,
          timeout: nil,
          trial: nil)

      @frame.check(selector_for_query,
        strict: true,
        force: force,
        noWaitAfter: noWaitAfter,
        position: position,
        scroll: scroll,
        timeout: timeout,
        trial: trial)
    end

    def click(
          button: nil,
          clickCount: nil,
          delay: nil,
          force: nil,
          modifiers: nil,
          noWaitAfter: nil,
          position: nil,
          scroll: nil,
          timeout: nil,
          trial: nil,
          steps: nil)

      @frame.click(selector_for_query,
        strict: true,
        button: button,
        clickCount: clickCount,
        delay: delay,
        force: force,
        modifiers: modifiers,
        noWaitAfter: noWaitAfter,
        position: position,
        scroll: scroll,
        timeout: timeout,
        trial: trial,
        steps: steps)
    end

    def dblclick(
          button: nil,
          delay: nil,
          force: nil,
          modifiers: nil,
          noWaitAfter: nil,
          position: nil,
          scroll: nil,
          timeout: nil,
          trial: nil,
          steps: nil)

      @frame.dblclick(selector_for_query,
        strict: true,
        button: button,
        delay: delay,
        force: force,
        modifiers: modifiers,
        noWaitAfter: noWaitAfter,
        position: position,
        scroll: scroll,
        timeout: timeout,
        trial: trial,
        steps: steps)
    end

    def dispatch_event(type, eventInit: nil, timeout: nil)
      @frame.dispatch_event(selector_for_query, type, strict: true, eventInit: eventInit, timeout: timeout)
    end

    def drag_to(target,
          force: nil,
          noWaitAfter: nil,
          scroll: nil,
          sourcePosition: nil,
          targetPosition: nil,
          timeout: nil,
          trial: nil,
          steps: nil)

      @frame.drag_and_drop(
        selector_for_query,
        target.send(:selector_for_query),
        force: force,
        noWaitAfter: noWaitAfter,
        scroll: scroll,
        sourcePosition: sourcePosition,
        targetPosition: targetPosition,
        timeout: timeout,
        trial: trial,
        strict: true,
        steps: steps,
      )
    end

    def evaluate(expression, arg: nil, timeout: nil)
      with_element(timeout: timeout) do |handle|
        handle.evaluate(expression, arg: arg)
      end
    end

    def evaluate_all(expression, arg: nil)
      @frame.eval_on_selector_all(selector_for_query, expression, arg: arg)
    end

    def evaluate_handle(expression, arg: nil, timeout: nil)
      with_element(timeout: timeout) do |handle|
        handle.evaluate_handle(expression, arg: arg)
      end
    end

    def fill(value, force: nil, noWaitAfter: nil, timeout: nil)
      @frame.fill(selector_for_query, value, strict: true, force: force, noWaitAfter: noWaitAfter, timeout: timeout)
    end

    def clear(force: nil, noWaitAfter: nil, timeout: nil)
      @frame.fill(selector_for_query, '', strict: true, force: force, noWaitAfter: noWaitAfter, timeout: timeout)
    end

    def locator(
      selector,
      has: nil,
      hasNot: nil,
      hasNotText: nil,
      hasText: nil)
      if selector.is_a?(LocatorImpl)
        raise ArgumentError, 'Locators must belong to the same frame.' unless same_frame?(selector)

        selector = "internal:chain=#{selector.send(:selector_json)}"
      end
      LocatorImpl.new(
        frame: @frame,
        selector: "#{@selector} >> #{selector}",
        has: has,
        hasNot: hasNot,
        hasNotText: hasNotText,
        hasText: hasText)
    end

    def frame_locator(selector)
      FrameLocatorImpl.new(
        frame: @frame,
        frame_selector: "#{@selector} >> #{selector}",
      )
    end

    def element_handle(timeout: nil)
      @frame.wait_for_selector(selector_for_query, strict: true, state: 'attached', timeout: timeout)
    end

    def element_handles
      @frame.query_selector_all(selector_for_query)
    end

    def content_frame
      FrameLocatorImpl.new(
        frame: @frame,
        frame_selector: @selector,
      )
    end

    def describe(description)
      LocatorImpl.new(
        frame: @frame,
        selector: "#{@selector} >> internal:describe=#{description.to_json}",
      )
    end

    def description
      if @selector =~ / >> internal:describe=("(?:[^"\\]|\\.)*")$/
        begin
          description = JSON.parse($1)
          if description.is_a?(String)
            return description
          end
        rescue JSON::ParserError
        end
      end

      nil
    end

    def filter(has: nil, hasNot: nil, hasNotText: nil, hasText: nil, visible: nil)
      LocatorImpl.new(
        frame: @frame,
        selector: @selector,
        has: has,
        hasNot: hasNot,
        hasNotText: hasNotText,
        hasText: hasText,
        visible: visible,
      )
    end

    def visible
      filter(visible: true)
    end

    def first
      LocatorImpl.new(
        frame: @frame,
        selector: "#{@selector} >> nth=0",
      )
    end

    def last
      LocatorImpl.new(
        frame: @frame,
        selector: "#{@selector} >> nth=-1",
      )
    end

    def nth(index)
      LocatorImpl.new(
        frame: @frame,
        selector: "#{@selector} >> nth=#{index}",
      )
    end

    def and(locator)
      unless same_frame?(locator)
        raise DifferentFrameError.new('and')
      end
      LocatorImpl.new(
        frame: @frame,
        selector: "#{@selector} >> internal:and=#{locator.send(:selector_json)}",
      )
    end

    def or(locator)
      unless same_frame?(locator)
        raise DifferentFrameError.new('or')
      end
      LocatorImpl.new(
        frame: @frame,
        selector: "#{@selector} >> internal:or=#{locator.send(:selector_json)}",
      )
    end

    def focus(timeout: nil)
      @frame.focus(selector_for_query, strict: true, timeout: timeout)
    end

    def blur(timeout: nil)
      params = {
        selector: selector_for_query,
        strict: true,
        timeout: _timeout(timeout),
      }.compact
      @frame.channel.send_message_to_server('blur', params)
    end

    def all
      count.times.map { |i| nth(i) }
    end

    def count
      @frame.eval_on_selector_all(selector_for_query, 'ee => ee.length')
    end

    def get_attribute(name, timeout: nil)
      @frame.get_attribute(selector_for_query, name, strict: true, timeout: timeout)
    end

    def resolve_selector
      @frame.channel.send_message_to_server('resolveSelector', { selector: selector_for_query })
    end

    def hover(
          force: nil,
          modifiers: nil,
          noWaitAfter: nil,
          position: nil,
          scroll: nil,
          timeout: nil,
          trial: nil)
      @frame.hover(selector_for_query,
        strict: true,
        force: force,
        modifiers: modifiers,
        noWaitAfter: noWaitAfter,
        position: position,
        scroll: scroll,
        timeout: timeout,
        trial: trial)
    end

    def inner_html(timeout: nil)
      @frame.inner_html(selector_for_query, strict: true, timeout: timeout)
    end

    def inner_text(timeout: nil)
      @frame.inner_text(selector_for_query, strict: true, timeout: timeout)
    end

    def input_value(timeout: nil)
      @frame.input_value(selector_for_query, strict: true, timeout: timeout)
    end

    %i[checked? disabled? editable? enabled? hidden? visible?].each do |method_name|
      define_method(method_name) do |timeout: nil|
        @frame.public_send(method_name, selector_for_query, strict: true, timeout: timeout)
      end
    end

    def press(key, delay: nil, noWaitAfter: nil, timeout: nil)
      @frame.press(selector_for_query, key, strict: true, noWaitAfter: noWaitAfter, timeout: timeout)
    end

    def screenshot(
          animations: nil,
          caret: nil,
          mask: nil,
          maskColor: nil,
          omitBackground: nil,
          path: nil,
          quality: nil,
          scale: nil,
          style: nil,
          timeout: nil,
          type: nil)

      with_element(timeout: timeout) do |handle, options|
        handle.screenshot(
          animations: animations,
          caret: caret,
          mask: mask,
          maskColor: maskColor,
          omitBackground: omitBackground,
          path: path,
          quality: quality,
          scale: scale,
          style: style,
          timeout: options[:timeout],
          type: type)
      end
    end

    def aria_snapshot(boxes: nil, depth: nil, mode: nil, timeout: nil)
      capture_aria_snapshot('ariaSnapshot', boxes: boxes, depth: depth, mode: mode, timeout: timeout)
    end

    def aria_snapshot_json(boxes: nil, depth: nil, mode: nil, timeout: nil)
      capture_aria_snapshot('ariaSnapshotJSON', boxes: boxes, depth: depth, mode: mode, timeout: timeout)
    end

    private def capture_aria_snapshot(method, boxes: nil, depth: nil, mode: nil, timeout: nil)
      params = {
        selector: selector_for_query,
        timeout: _timeout(timeout),
      }
      params[:boxes] = boxes unless boxes.nil?
      params[:depth] = depth if depth
      params[:mode] = mode if mode
      result = @frame.channel.send_message_to_server_result(method, params.compact)
      result['snapshot']
    end

    def normalize
      result = @frame.channel.send_message_to_server_result('resolveSelector', { selector: selector_for_query, sdkLanguage: 'python' })
      LocatorImpl.new(
        frame: @frame,
        selector: result['resolvedSelector'],
        locator_code: result['locatorCode'],
      )
    end

    def scroll_into_view_if_needed(timeout: nil)
      with_element(timeout: timeout) do |handle, options|
        handle.scroll_into_view_if_needed(timeout: options[:timeout])
      end
    end

    def select_option(
          element: nil,
          index: nil,
          value: nil,
          label: nil,
          force: nil,
          noWaitAfter: nil,
          timeout: nil)

      @frame.select_option(selector_for_query,
        strict: true,
        element: element,
        index: index,
        value: value,
        label: label,
        force: force,
        noWaitAfter: noWaitAfter,
        timeout: timeout)
    end

    def select_text(force: nil, timeout: nil)
      with_element(timeout: timeout) do |handle, options|
        handle.select_text(force: force, timeout: options[:timeout])
      end
    end

    def set_input_files(files, noWaitAfter: nil, timeout: nil)
      @frame.set_input_files(selector_for_query, files, strict: true, noWaitAfter: noWaitAfter, timeout: timeout)
    end

    def drop(payload, position: nil, timeout: nil)
      @frame.drop(selector_for_query,
        payload,
        strict: true,
        position: position,
        timeout: timeout)
    end

    def tap_point(
          force: nil,
          modifiers: nil,
          noWaitAfter: nil,
          position: nil,
          scroll: nil,
          timeout: nil,
          trial: nil)
      @frame.tap_point(selector_for_query,
        strict: true,
        force: force,
        modifiers: modifiers,
        noWaitAfter: noWaitAfter,
        position: position,
        scroll: scroll,
        timeout: timeout,
        trial: trial)
    end

    def text_content(timeout: nil)
      @frame.text_content(selector_for_query, strict: true, timeout: timeout)
    end

    def type(text, delay: nil, noWaitAfter: nil, timeout: nil)
      @frame.type(selector_for_query, text, strict: true, delay: delay, noWaitAfter: noWaitAfter, timeout: timeout)
    end

    def press_sequentially(text, delay: nil, noWaitAfter: nil, timeout: nil)
      type(text, delay: delay, noWaitAfter: noWaitAfter, timeout: timeout)
    end

    def uncheck(
          force: nil,
          noWaitAfter: nil,
          position: nil,
          scroll: nil,
          timeout: nil,
          trial: nil)
      @frame.uncheck(selector_for_query,
        strict: true,
        force: force,
        noWaitAfter: noWaitAfter,
        position: position,
        scroll: scroll,
        timeout: timeout,
        trial: trial)
    end

    def wait_for_function(expression, arg: nil, timeout: nil)
      @frame.channel.send_message_to_server(
        'waitForFunction',
        selector: selector_for_query,
        strict: true,
        expression: expression,
        isFunction: true,
        arg: JavaScript::ValueSerializer.new(arg).serialize,
        timeout: _timeout(timeout),
      )
      nil
    end

    def wait_for(state: nil, timeout: nil)
      @frame.wait_for_selector(selector_for_query, strict: true, state: state, timeout: timeout)
    end

    def set_checked(checked, **options)
      if checked
        check(**options)
      else
        uncheck(**options)
      end
    end

    def all_inner_texts
      @frame.eval_on_selector_all(selector_for_query, 'ee => ee.map(e => e.innerText)')
    end

    def all_text_contents
      @frame.eval_on_selector_all(selector_for_query, "ee => ee.map(e => e.textContent || '')")
    end

    def highlight(style: nil)
      @frame.highlight(selector_for_query, style: style)
      DisposableStub.new { hide_highlight }
    end

    def hide_highlight
      @frame.hide_highlight(selector_for_query)
    end

    def _assertions(timeout, is_not, message)
      LocatorAssertionsImpl.new(self, timeout, is_not, message)
    end

    def expect(expression, options, title)
      @frame.expect(selector_for_query, expression, options, title)
    end
  end
end
