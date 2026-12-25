require 'spec_helper'

RSpec.describe 'default browser context' do
  # https://github.com/microsoft/playwright/blob/v1.63.0/tests/library/defaultbrowsercontext-1.spec.ts
  it 'should support httpCredentials option', sinatra: true do
    skip 'Persistent contexts require a local browser type' if remote?
    sinatra.use Rack::Auth::Basic do |username, password|
      username == 'user' && password == 'pass'
    end
    Dir.mktmpdir do |dir|
      browser_type.launch_persistent_context(dir, httpCredentials: { username: 'user', password: 'pass' }) do |context|
        expect(context.pages.first.goto("#{server_prefix}/playground.html").status).to eq(200)
      end
    end
  end

  # https://github.com/microsoft/playwright/blob/master/tests/defaultbrowsercontext-2.spec.ts
  it 'should accept userDataDir' do
    Dir.mktmpdir do |tmpdir|
      browser_type.launch_persistent_context(tmpdir) do |context|
        expect(Dir.glob(File.join(tmpdir, '*/**'))).not_to be_empty
      end
      expect(Dir.glob(File.join(tmpdir, '*/**'))).not_to be_empty
    end
  end

  it 'should restore state from userDataDir', sinatra: true do
    Dir.mktmpdir do |tmpdir|
      browser_type.launch_persistent_context(tmpdir) do |context|
        page = context.new_page
        page.goto(server_empty_page)
        page.evaluate("() => localStorage.hey = 'hello'")
      end

      browser_type.launch_persistent_context(tmpdir) do |context|
        page = context.new_page
        page.goto(server_empty_page)
        expect(page.evaluate("() => localStorage.hey")).to eq('hello')
      end
    end

    Dir.mktmpdir do |tmpdir|
      browser_type.launch_persistent_context(tmpdir) do |context|
        page = context.new_page
        page.goto(server_empty_page)
        expect(page.evaluate("() => localStorage.hey")).not_to eq('hello')
      end
    end
  end

  it 'should resolve a relative tracesDir against the current directory' do
    skip 'Persistent contexts require a local browser type' if remote?
    Dir.mktmpdir do |dir|
      context = Dir.chdir(dir) do
        browser_type.launch_persistent_context(File.join(dir, 'user-data'), tracesDir: 'traces')
      end
      begin
        context.tracing.start(name: 'name1')
        context.tracing.stop_chunk(path: File.join(dir, 'trace1.zip'))
        expect(File.exist?(File.join(dir, 'traces', 'name1.trace'))).to eq(true)
      ensure
        context.close
      end
    end
  end

  it 'should not save trace files in the current directory when tracesDir is empty' do
    skip 'Persistent contexts require a local browser type' if remote?
    Dir.mktmpdir do |dir|
      context = Dir.chdir(dir) do
        browser_type.launch_persistent_context(File.join(dir, 'user-data'), tracesDir: '')
      end
      begin
        context.tracing.start(name: 'name1')
        context.tracing.stop_chunk
        expect(Dir.children(dir)).to eq(['user-data'])
      ensure
        context.close
      end
    end
  end
end
