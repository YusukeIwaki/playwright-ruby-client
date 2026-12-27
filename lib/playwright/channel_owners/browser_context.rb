module Playwright
  # @ref https://github.com/microsoft/playwright-python/blob/master/playwright/_impl/_browser_context.py
  define_channel_owner :BrowserContext do
    include Utils::ClearCookiesParameters

    include Utils::PrepareBrowserContextOptions

    attr_accessor :browser
    attr_writer :owner_page, :options
    attr_reader :clock, :tracing, :request, :credentials

    private def after_initialize
      @options = @initializer['options']
      @pages = Set.new
      @routes = []
      @routes_mutex = Mutex.new
      @bindings = {}
      @timeout_settings = TimeoutSettings.new
      @service_workers = Set.new
      @owner_page = nil

      @tracing = ChannelOwners::Tracing.from(@initializer['tracing'])
      @request = ChannelOwners::APIRequestContext.from(@initializer['requestContext'])
      @request.send(:_update_timeout_settings, @timeout_settings)
      @clock = ClockImpl.new(self)
      @credentials = CredentialsImpl.new(self)

      @channel.on('bindingCall', ->(params) { on_binding(ChannelOwners::BindingCall.from(params['binding'])) })
      @channel.once('close', ->(_) { on_close })
      @channel.on('page', ->(params) { on_page(ChannelOwners::Page.from(params['page']) )})
      @channel.on('route', ->(params) { on_route(ChannelOwners::Route.from(params['route'])) })
      @channel.on('serviceWorker', ->(params) {
        on_service_worker(ChannelOwners::Worker.from(params['worker']))
      })
      @channel.on('console', ->(params) {
        on_console_message(ConsoleMessageImpl.new(params, ChannelOwners::Page.from_nullable(params['page']), ChannelOwners::Worker.from_nullable(params['worker'])))
      })
      @channel.on('pageError', ->(params) {
        on_page_error(
          Error.parse(params.dig('error', 'error') || params['error']),
          ChannelOwners::Page.from_nullable(params['page']),
          params['location'],
        )
      })
      @channel.on('dialog', ->(params) {
        on_dialog(ChannelOwners::Dialog.from(params['dialog']))
      })
      @channel.on('dialogClosed', ->(params) {
        dialog = ChannelOwners::Dialog.from(params['dialog'])
        emit(Events::BrowserContext::DialogClosed, dialog)
        dialog.page&.emit(Events::Page::DialogClosed, dialog)
      })
      @channel.on('request', ->(params) {
        on_request(
          ChannelOwners::Request.from(params['request']),
          ChannelOwners::Page.from_nullable(params['page']),
        )
      })
      @channel.on('requestFailed', ->(params) {
        on_request_failed(
          ChannelOwners::Request.from(params['request']),
          params['responseEndTiming'],
          params['failureText'],
          ChannelOwners::Page.from_nullable(params['page']),
        )
      })
      @channel.on('requestFinished', method(:on_request_finished))
      @channel.on('response', ->(params) {
        on_response(
          ChannelOwners::Response.from(params['response']),
          ChannelOwners::Page.from_nullable(params['page']),
        )
      })

      @closed_promise = Concurrent::Promises.resolvable_future
      @close_reason = nil
      set_event_to_subscription_mapping({
        Events::BrowserContext::Console => 'console',
        Events::BrowserContext::Dialog => 'dialog',
        Events::BrowserContext::DialogClosed => 'dialogClosed',
        Events::BrowserContext::Request => "request",
        Events::BrowserContext::Response => "response",
        Events::BrowserContext::RequestFinished => "requestFinished",
        Events::BrowserContext::RequestFailed => "requestFailed",
      })

      @close_was_called = false
    end

    private def initialize_har_from_options(record_har_path:, record_har_content:, record_har_omit_content:, record_har_url_filter:, record_har_mode:)
      return unless record_har_path

      default_policy = record_har_path.match?(/\.zip\z/i) ? 'attach' : 'embed'
      content_policy = record_har_content || (record_har_omit_content ? 'omit' : default_policy)
      @tracing.send(:record_into_har, record_har_path, nil,
        url: record_har_url_filter,
        update_content: content_policy,
        update_mode: record_har_mode || 'full',
      )
    end

    private def update_options(context_options:, browser_options:)
      @options = context_options
      @tracing.send(:update_traces_dir, browser_options[:tracesDir])
      @request.tracing.send(:update_traces_dir, browser_options[:tracesDir])
    end

    private def on_page(page)
      @pages << page
      emit(Events::BrowserContext::Page, page)
      page.send(:emit_popup_event_from_browser_context)
    end

    private def on_route(route)
      route.send(:update_context, self)

      # It is not desired to use PlaywrightApi.wrap directly.
      # However it is a little difficult to define wrapper for `handler` parameter in generate_api.
      # Just a workaround...
      Concurrent::Promises.future(PlaywrightApi.wrap(route)) do |wrapped_route|
        routes, handlers = @routes_mutex.synchronize { [@routes, @routes.dup] }
        handled = handlers.any? do |handler_entry|
          next false unless handler_entry.match?(route.request.url)

          last_invocation = false
          reserved = @routes_mutex.synchronize do
            next false unless routes.equal?(@routes) && routes.include?(handler_entry)

            last_invocation = handler_entry.reserve_invocation
            routes.delete(handler_entry) if last_invocation
            true
          end
          next false unless reserved

          promise = Concurrent::Promises.resolvable_future
          route.send(:set_handling_future, promise)
          result = handler_entry.handle(wrapped_route, promise)

          # The last invocation still needs interception until it has handled its request.
          # If unroute_all replaced the list, it owns the interception update.
          if last_invocation
            @routes_mutex.synchronize do
              async_update_interception_patterns if routes.equal?(@routes) && routes.empty?
            end
          end
          result
        end

        unless handled
          # Disabling interception may already have continued this request.
          route.send(:async_continue_route, internal: true).rescue do |err|
            puts err, err.backtrace unless err.message.include?('Route is already handled')
          end
        end
      end.rescue do |err|
        puts err, err.backtrace
      end
    end

    private def on_binding(binding_call)
      func = @bindings[binding_call.name]
      if func
        binding_call.call_async(func)
      end
    end

    private def on_request_failed(request, response_end_timing, failure_text, page)
      request.send(:update_failure_text, failure_text)
      request.send(:update_response_end_timing, response_end_timing)
      emit(Events::BrowserContext::RequestFailed, request)
      page&.emit(Events::Page::RequestFailed, request)
    end

    private def on_request_finished(params)
      request = ChannelOwners::Request.from(params['request'])
      response = ChannelOwners::Response.from_nullable(params['response'])
      page = ChannelOwners::Page.from_nullable(params['page'])

      request.send(:update_response_end_timing, params['responseEndTiming'])
      emit(Events::BrowserContext::RequestFinished, request)
      page&.emit(Events::Page::RequestFinished, request)
      response&.send(:mark_as_finished)
    end

    private def on_console_message(message)
      if (worker = message.worker)
        worker.emit(Events::Worker::Console, message)
      end
      if (page = message.page)
        page.emit(Events::Page::Console, message)
      end
      if worker && @service_workers.include?(worker)
        scope = service_worker_scope(worker)
        @pages.each do |candidate|
          candidate.emit(Events::Page::Console, message) if scope && candidate.url.start_with?(scope)
        end
      end
      emit(Events::BrowserContext::Console, message)
    end

    private def service_worker_scope(worker)
      URI.join(worker.url, '.').to_s
    rescue URI::Error
      nil
    end

    private def on_dialog(dialog)
      consumed_by_context = emit(Events::BrowserContext::Dialog, dialog)
      if (page = dialog.page)
        consumed_by_page = page.emit(Events::Page::Dialog, dialog)
      end

      if !consumed_by_context && !consumed_by_page
        if dialog.type == 'beforeunload'
          dialog.accept_async
        else
          dialog.dismiss
        end
      end
    end

    private def on_page_error(error, page, location)
      emit(Events::BrowserContext::WebError, WebError.new(error, page, location))
      if page
        page.emit(Events::Page::PageError, error)
      end
    end

    private def on_request(request, page)
      emit(Events::BrowserContext::Request, request)
      page&.emit(Events::Page::Request, request)
    end

    private def on_response(response, page)
      emit(Events::BrowserContext::Response, response)
      page&.emit(Events::Page::Response, response)
    end

    private def on_service_worker(worker)
      worker.context = self
      @service_workers << worker
      emit(Events::BrowserContext::ServiceWorker, worker)
    end

    def background_pages
      puts '[WARNING] BrowserContext#background_pages is deprecated. Returns an empty list.'
      []
    end

    def service_workers
      @service_workers.to_a
    end

    def new_cdp_session(page)
      target = page.is_a?(ChannelOwners::Frame) ? { frame: page.channel } : { page: page.channel }
      resp = @channel.send_message_to_server('newCDPSession', **target)
      ChannelOwners::CDPSession.from(resp)
    end

    def set_default_navigation_timeout(timeout)
      @timeout_settings.default_navigation_timeout = timeout
    end

    def set_default_timeout(timeout)
      @timeout_settings.default_timeout = timeout
    end

    def locate_only_visible?
      @options && (@options[:locateOnlyVisible] || @options['locateOnlyVisible'])
    end

    def pages
      @pages.to_a
    end

    # @returns [Playwright::Page]
    def new_page(background: nil, &block)
      raise 'Please use browser.new_context' if @owner_page
      resp = @channel.send_message_to_server('newPage', { background: background }.compact)
      page = ChannelOwners::Page.from(resp)
      return page unless block

      begin
        block.call(page)
      ensure
        page.close
      end
    end

    def set_http_credentials(httpCredentials)
      params = { httpCredentials: prepare_http_credentials(httpCredentials) }.compact
      @channel.send_message_to_server('setHTTPCredentials', params)
      nil
    end

    def cookies(urls: nil)
      target_urls =
        if urls.nil?
          []
        elsif urls.is_a?(Enumerable)
          urls
        else
          [urls]
        end
      @channel.send_message_to_server('cookies', urls: target_urls)
    end

    def add_cookies(cookies)
      @channel.send_message_to_server('addCookies', cookies: cookies)
    end

    def clear_cookies(domain: nil, name: nil, path: nil)
      @channel.send_message_to_server('clearCookies', clear_cookies_params(domain: domain, name: name, path: path))
    end

    def grant_permissions(permissions, origin: nil)
      params = {
        permissions: permissions,
        origin: origin,
      }.compact
      @channel.send_message_to_server('grantPermissions', params)
    end

    def clear_permissions
      @channel.send_message_to_server('clearPermissions')
    end

    def set_geolocation(geolocation)
      @channel.send_message_to_server('setGeolocation', geolocation: geolocation)
    end

    def set_extra_http_headers(headers)
      @channel.send_message_to_server('setExtraHTTPHeaders',
        headers: HttpHeaders.new(headers).as_serialized)
    end

    def set_offline(offline)
      @channel.send_message_to_server('setOffline', offline: offline)
    end

    def add_init_script(path: nil, script: nil)
      source =
        if path
          JavaScript::SourceUrl.new(File.read(path), path).to_s
        elsif script
          script
        else
          raise ArgumentError.new('Either path or script parameter must be specified')
        end

      result = @channel.send_message_to_server_result('addInitScript', source: source)
      ChannelOwners::Disposable.from(result['disposable'])
    end

    def expose_binding(name, callback)
      if @pages.any? { |page| page.send(:has_bindings?, name) }
        raise ArgumentError.new("Function \"#{name}\" has been already registered in one of the pages")
      end
      if @bindings.key?(name)
        raise ArgumentError.new("Function \"#{name}\" has been already registered")
      end
      @bindings[name] = callback
      result = @channel.send_message_to_server_result('exposeBinding', name: name)
      ChannelOwners::Disposable.from(result['disposable'])
    end

    def expose_function(name, callback)
      expose_binding(name, ->(_source, *args) { callback.call(*args) })
    end

    def route(url, handler, times: nil)
      entry = RouteHandler.new(url, base_url, handler, times)
      @routes_mutex.synchronize { @routes.unshift(entry) }
      update_interception_patterns
      DisposableStub.new { unroute(url, handler: handler) }
    end

    def unroute_all(behavior: nil)
      removed = @routes_mutex.synchronize do
        current = @routes
        @routes = []
        current
      end
      removed.each { |handler| handler.stop(behavior) }
      update_interception_patterns
    end

    def unroute(url, handler: nil)
      @routes_mutex.synchronize do
        @routes.reject! do |handler_entry|
          handler_entry.same_value?(url: url, handler: handler)
        end
      end
      update_interception_patterns
    end

    def route_from_har(har, notFound: nil, update: nil, updateContent: nil, updateMode: nil, url: nil)
      if update
        @tracing.send(:record_into_har, har, nil, url: url, update_content: updateContent, update_mode: updateMode)
        return
      end

      router = HarRouter.create(
        @connection.local_utils,
        har.to_s,
        notFound || "abort",
        url_match: url,
      )
      router.add_context_route(self)
    end

    private def async_update_interception_patterns
      patterns = RouteHandler.prepare_interception_patterns(@routes)
      @channel.async_send_message_to_server('setNetworkInterceptionPatterns', patterns: patterns)
    end

    private def update_interception_patterns
      update = @routes_mutex.synchronize { async_update_interception_patterns }
      update.value!
      nil
    end

    def expect_event(event, predicate: nil, timeout: nil, &block)
      waiter = Waiter.new(self, wait_name: "browser_context.expect_event(#{event})")
      timeout_value = timeout || @timeout_settings.timeout
      waiter.reject_on_timeout(timeout_value, "Timeout #{timeout}ms exceeded while waiting for event \"#{event}\"")
      unless event == Events::BrowserContext::Close
        waiter.reject_on_event(self, Events::BrowserContext::Close, TargetClosedError.new)
      end
      waiter.wait_for_event(self, event, predicate: predicate)

      block&.call

      waiter.result.value!
    end

    private def on_close
      if @browser
        @browser.send(:remove_context, self)
        @browser.browser_type.send(:playwright_selectors_browser_contexts).delete(self)
      end
      @tracing.send(:reset_stack_counter)
      @request.tracing.send(:reset_stack_counter)
      emit(Events::BrowserContext::Close)
      @closed_promise.fulfill(true)
    end

    def close(reason: nil)
      return if @close_was_called
      @close_was_called = true
      @close_reason = reason
      @request.dispose(reason: reason)
      har_error = nil
      begin
        @tracing.send(:export_all_hars)
      rescue => error
        har_error = error
      end
      @channel.send_message_to_server('close', { reason: reason }.compact)
      @closed_promise.value!
      raise har_error if har_error
      nil
    end

    # REMARK: enable_debug_console is playwright-ruby-client specific method.
    def enable_debug_console!
      # Ruby is not supported in Playwright officially,
      # and causes error:
      #
      #  Error:
      #  ===============================
      #  Unsupported language: 'ruby'
      #  ===============================
      #
      # So, launch inspector as Python app.
      # NOTE: This should be used only for Page#pause at this moment.
      @channel.send_message_to_server('showRecorder', language: :python)
      @debug_console_enabled = true
    end

    class DebugConsoleNotEnabledError < StandardError
      def initialize
        super('Debug console should be enabled in advance, by calling `browser_context.enable_debug_console!`')
      end
    end

    def pause
      unless @debug_console_enabled
        raise DebugConsoleNotEnabledError.new
      end
      @channel.send_message_to_server('pause')
    end

    def storage_state(path: nil, indexedDB: nil, opfs: nil, credentials: nil)
      params = {
        indexedDB: indexedDB,
        opfs: opfs,
        credentials: credentials,
      }.compact
      @channel.send_message_to_server_result('storageState', params).tap do |result|
        if path
          File.open(path, 'w') do |f|
            f.write(JSON.dump(result))
          end
        end
      end
    end

    private def effective_close_reason
      @close_reason || @browser&.send(:close_reason)
    end

    def expect_console_message(predicate: nil, timeout: nil, &block)
      expect_event(Events::BrowserContext::Console, predicate: predicate, timeout: timeout, &block)
    end

    def expect_page(predicate: nil, timeout: nil, &block)
      expect_event(Events::BrowserContext::Page, predicate: predicate, timeout: timeout, &block)
    end

    # called from Page#on_close with send(:remove_page, page), so keep private
    private def remove_page(page)
      @pages.delete(page)
    end

    private def remove_service_worker(worker)
      @service_workers.delete(worker)
    end

    # called from Page with send(:_timeout_settings), so keep private.
    private def _timeout_settings
      @timeout_settings
    end

    def set_storage_state(storageState)
      payload = case storageState
                when String
                  begin
                    JSON.parse(File.read(storageState))
                  rescue => e
                    raise ::Playwright::Error.new(message: "Failed to read storage state from '#{storageState}': #{e.message}")
                  end
                else
                  storageState
                end
      @channel.send_message_to_server('setStorageState', storageState: payload)
    end

    def closed?
      @close_was_called
    end

    private def has_record_video_option?
      @options.key?(:recordVideo)
    end

    private def base_url
      @options[:baseURL]
    end

    # called from InputFiles
    # @param filepath [string]
    # @return [WritableStream, Array<WritableStream>]
    private def create_temp_files(local_directory, files)
      if local_directory
        params = {
          rootDirName: File.basename(local_directory),
          items: files.map do |filepath|
            {
              name: Pathname.new(filepath).relative_path_from(Pathname.new(local_directory)).to_s,
              lastModifiedMs: File.mtime(filepath).to_i * 1000,
            }
          end
        }
      else
        params = {
          items: files.map do |filepath|
            {
              name: File.basename(filepath),
              lastModifiedMs: File.mtime(filepath).to_i * 1000,
            }
          end
        }
      end

      result = @channel.send_message_to_server_result('createTempFiles', params)

      [
        ChannelOwners::WritableStream.from_nullable(result['rootDir']),
        result['writableStreams'].map do |s|
          ChannelOwners::WritableStream.from(s)
        end,
      ]
    end

    private def clock_fast_forward(ticks_params)
      @channel.send_message_to_server('clockFastForward', ticks_params)
    end

    private def clock_install(time_params)
      @channel.send_message_to_server('clockInstall', time_params)
    end

    private def clock_pause_at(time_params)
      @channel.send_message_to_server('clockPauseAt', time_params)
    end

    private def clock_resume
      @channel.send_message_to_server('clockResume')
    end

    private def clock_run_for(ticks_params)
      @channel.send_message_to_server('clockRunFor', ticks_params)
    end

    private def clock_set_fixed_time(time_params)
      @channel.send_message_to_server('clockSetFixedTime', time_params)
    end

    private def clock_set_system_time(time_params)
      @channel.send_message_to_server('clockSetSystemTime', time_params)
    end

    private def register_selector_engine(selector_engine)
      @channel.send_message_to_server('registerSelectorEngine', { selectorEngine: selector_engine })
    end

    private def set_test_id_attribute_name(test_id_attribute_name)
      @channel.send_message_to_server('setTestIdAttributeName', { testIdAttributeName: test_id_attribute_name })
      ::Playwright::LocatorUtils.instance_variable_set(:@test_id_attribute_name, test_id_attribute_name)
    end
  end
end
