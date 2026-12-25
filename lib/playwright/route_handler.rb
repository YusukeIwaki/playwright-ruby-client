module Playwright
  class RouteHandler
    # @param url [String]
    # @param base_url [String|nil]
    # @param handler [Proc]
    # @param times [Integer|nil]
    def initialize(url, base_url, handler, times)
      @url_value = url
      @url_matcher = UrlMatcher.new(url, base_url: base_url)
      @handler = handler
      @mutex = Mutex.new
      @idle = ConditionVariable.new
      @active = 0
      @ignore_errors = false
      @remaining = times
    end

    def as_pattern
      @url_matcher.as_pattern
    end

    def match?(url)
      @url_matcher.match?(url)
    end

    # Reserve an invocation while the owner still holds the route list lock.
    def reserve_invocation
      @mutex.synchronize do
        @active += 1
        return false unless @remaining

        @remaining -= 1
        @remaining <= 0
      end
    end

    def handle(route, handled)
      begin
        @handler.call(route, route.request)
        handled.value!
      rescue => err
        if @mutex.synchronize { @ignore_errors }
          return handled.fulfilled? && handled.value!
        end
        raise unless handled.fulfilled?

        puts err, err.backtrace
        handled.value!
      ensure
        @mutex.synchronize do
          @active -= 1
          @idle.broadcast if @active.zero?
        end
      end
    end

    def stop(behavior)
      @mutex.synchronize do
        @ignore_errors = behavior == 'ignoreErrors'
        @idle.wait(@mutex) while behavior == 'wait' && @active > 0
      end
    end

    def same_value?(url:, handler: nil)
      if handler
        @url_value == url && @handler == handler
      else
        @url_value == url
      end
    end

    def self.prepare_interception_patterns(handlers)
      handlers.map(&:as_pattern).compact
    end
  end
end
