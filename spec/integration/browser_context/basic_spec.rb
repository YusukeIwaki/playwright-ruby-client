require 'spec_helper'

RSpec.describe Playwright::BrowserContext do
  it 'should create new context' do
    expect(browser.contexts).to be_empty
    with_context do |context|
      expect(browser.contexts.count).to eq(1)
      expect(browser.contexts.first).to eq(context)
      expect(browser).to eq(context.browser)
    end
    expect(browser.contexts).to be_empty
  end

  it 'window.open should use parent tab context', sinatra: true do
    with_context do |context|
      page = context.new_page
      page.goto(server_empty_page)
      popup = page.expect_popup do
        page.evaluate('url => window.open(url)', arg: server_empty_page)
      end
      expect(popup.context).to eq(context)
    end
  end

  # it('should isolate localStorage and cookies', async function({browser, server}) {
  #   // Create two incognito contexts.
  #   const context1 = await browser.newContext();
  #   const context2 = await browser.newContext();
  #   expect(context1.pages().length).toBe(0);
  #   expect(context2.pages().length).toBe(0);

  #   // Create a page in first incognito context.
  #   const page1 = await context1.newPage();
  #   await page1.goto(server.EMPTY_PAGE);
  #   await page1.evaluate(() => {
  #     localStorage.setItem('name', 'page1');
  #     document.cookie = 'name=page1';
  #   });

  #   expect(context1.pages().length).toBe(1);
  #   expect(context2.pages().length).toBe(0);

  #   // Create a page in second incognito context.
  #   const page2 = await context2.newPage();
  #   await page2.goto(server.EMPTY_PAGE);
  #   await page2.evaluate(() => {
  #     localStorage.setItem('name', 'page2');
  #     document.cookie = 'name=page2';
  #   });

  #   expect(context1.pages().length).toBe(1);
  #   expect(context2.pages().length).toBe(1);
  #   expect(context1.pages()[0]).toBe(page1);
  #   expect(context2.pages()[0]).toBe(page2);

  #   // Make sure pages don't share localstorage or cookies.
  #   expect(await page1.evaluate(() => localStorage.getItem('name'))).toBe('page1');
  #   expect(await page1.evaluate(() => document.cookie)).toBe('name=page1');
  #   expect(await page2.evaluate(() => localStorage.getItem('name'))).toBe('page2');
  #   expect(await page2.evaluate(() => document.cookie)).toBe('name=page2');

  #   // Cleanup contexts.
  #   await Promise.all([
  #     context1.close(),
  #     context2.close()
  #   ]);
  #   expect(browser.contexts().length).toBe(0);
  # });

  it 'should propagate default viewport to the page' do
    with_context(viewport: { width: 456, height: 789 }) do |context|
      page = context.new_page
      expect(page.viewport_size).to eq({ width: 456, height: 789 })
    end
  end

  it 'should make a copy of default viewport' do
    viewport = { width: 456, height: 789 }
    with_context(viewport: viewport) do |context|
      viewport[:width] = 567
      page = context.new_page
      expect(page.viewport_size).to eq({ width: 456, height: 789 })
    end
  end

  # it('should respect deviceScaleFactor', async ({ browser }) => {
  #   const context = await browser.newContext({ deviceScaleFactor: 3 });
  #   const page = await context.newPage();
  #   expect(await page.evaluate('window.devicePixelRatio')).toBe(3);
  #   await context.close();
  # });

  # it('should not allow deviceScaleFactor with null viewport', async ({ browser }) => {
  #   const error = await browser.newContext({ viewport: null, deviceScaleFactor: 1 }).catch(e => e);
  #   expect(error.message).toContain('"deviceScaleFactor" option is not supported with null "viewport"');
  # });

  # it('should not allow isMobile with null viewport', async ({ browser }) => {
  #   const error = await browser.newContext({ viewport: null, isMobile: true }).catch(e => e);
  #   expect(error.message).toContain('"isMobile" option is not supported with null "viewport"');
  # });

  # it('close() should work for empty context', async ({ browser }) => {
  #   const context = await browser.newContext();
  #   await context.close();
  # });

  # it('close() should abort waitForEvent', async ({ browser }) => {
  #   const context = await browser.newContext();
  #   const promise = context.waitForEvent('page').catch(e => e);
  #   await context.close();
  #   const error = await promise;
  #   expect(error.message).toContain('Context closed');
  # });

  # it('close() should be callable twice', async ({browser}) => {
  #   const context = await browser.newContext();
  #   await Promise.all([
  #     context.close(),
  #     context.close(),
  #   ]);
  #   await context.close();
  # });

  # it('should pass self to close event', async ({browser}) => {
  #   const newContext = await browser.newContext();
  #   const [closedContext] = await Promise.all([
  #     newContext.waitForEvent('close'),
  #     newContext.close()
  #   ]);
  #   expect(closedContext).toBe(newContext);
  # });

  # it('should not report frameless pages on error', async ({browser, server}) => {
  #   const context = await browser.newContext();
  #   const page = await context.newPage();
  #   server.setRoute('/empty.html', (req, res) => {
  #     res.end(`<a href="${server.EMPTY_PAGE}" target="_blank">Click me</a>`);
  #   });
  #   let popup;
  #   context.on('page', p => popup = p);
  #   await page.goto(server.EMPTY_PAGE);
  #   await page.click('"Click me"');
  #   await context.close();
  #   if (popup) {
  #     // This races on Firefox :/
  #     expect(popup.isClosed()).toBeTruthy();
  #     expect(popup.mainFrame()).toBeTruthy();
  #   }
  # });

  # it('should return all of the pages', async ({browser, server}) => {
  #   const context = await browser.newContext();
  #   const page = await context.newPage();
  #   const second = await context.newPage();
  #   const allPages = context.pages();
  #   expect(allPages.length).toBe(2);
  #   expect(allPages).toContain(page);
  #   expect(allPages).toContain(second);
  #   await context.close();
  # });

  # it('should close all belonging pages once closing context', async function({browser}) {
  #   const context = await browser.newContext();
  #   await context.newPage();
  #   expect(context.pages().length).toBe(1);

  #   await context.close();
  #   expect(context.pages().length).toBe(0);
  # });

  # it('should disable javascript', async ({browser, isWebKit}) => {
  #   {
  #     const context = await browser.newContext({ javaScriptEnabled: false });
  #     const page = await context.newPage();
  #     await page.goto('data:text/html, <script>var something = "forbidden"</script>');
  #     let error = null;
  #     await page.evaluate('something').catch(e => error = e);
  #     if (isWebKit)
  #       expect(error.message).toContain('Can\'t find variable: something');
  #     else
  #       expect(error.message).toContain('something is not defined');
  #     await context.close();
  #   }

  #   {
  #     const context = await browser.newContext();
  #     const page = await context.newPage();
  #     await page.goto('data:text/html, <script>var something = "forbidden"</script>');
  #     expect(await page.evaluate('something')).toBe('forbidden');
  #     await context.close();
  #   }
  # });

  # it('should be able to navigate after disabling javascript', async ({browser, server}) => {
  #   const context = await browser.newContext({ javaScriptEnabled: false });
  #   const page = await context.newPage();
  #   await page.goto(server.EMPTY_PAGE);
  #   await context.close();
  # });

  # it('should work with offline option', async ({browser, server}) => {
  #   const context = await browser.newContext({offline: true});
  #   const page = await context.newPage();
  #   let error = null;
  #   await page.goto(server.EMPTY_PAGE).catch(e => error = e);
  #   expect(error).toBeTruthy();
  #   await context.setOffline(false);
  #   const response = await page.goto(server.EMPTY_PAGE);
  #   expect(response.status()).toBe(200);
  #   await context.close();
  # });

  it 'should emulate navigator.onLine' do
    with_context do |context|
      page = context.new_page
      expect(page.evaluate('() => window.navigator.onLine')).to eq(true)
      context.offline = true
      expect(page.evaluate('() => window.navigator.onLine')).to eq(false)
      context.offline = false
      expect(page.evaluate('() => window.navigator.onLine')).to eq(true)
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/browsercontext-basic.spec.ts
RSpec.describe 'browsercontext-basic' do
  it 'BC-084 should locate only visible elements when configured' do
    content = <<~HTML
      <section hidden><button data-testid="save">Save</button></section>
      <section style="display: contents">
        <button data-testid="save" onclick="this.textContent = 'Saved'">Save<span hidden>marker</span></button>
      </section>
      <iframe srcdoc="<button hidden>Save</button><button>Save</button>"></iframe>
    HTML
    with_page do |page|
      page.set_content(content)
      expect(page.get_by_test_id('save').count).to eq(2)
      expect { page.get_by_test_id('save').click }.to raise_error(/strict mode violation/)
    end

    with_context(locateOnlyVisible: true) do |context|
      page = context.new_page
      page.set_content(content)
      save = page.get_by_test_id('save')
      expect(save.count).to eq(1)
      expect(save.all_text_contents).to eq(['Savemarker'])
      expect(save.all.first.text_content).to eq('Savemarker')
      expect(save.first.text_content).to eq('Savemarker')
      expect(save.last.text_content).to eq('Savemarker')
      expect(save.visible.first.count).to eq(1)
      expect(page.locator('section').first.get_by_test_id('save').count).to eq(1)
      expect(page.locator('body').filter(has: save.first.get_by_text('marker')).count).to eq(1)
      expect(page.locator('button >> nth=0').text_content).to eq('Savemarker')
      expect(page.locator('section').get_by_test_id('save').count).to eq(1)
      expect(page.locator('section').locator(save).count).to eq(1)
      expect(save.filter(has: page.get_by_text('marker')).count).to eq(1)
      expect(save.and(page.locator('button')).or(page.locator('missing')).count).to eq(1)
      expect(save.describe('save button').text_content).to eq('Savemarker')
      save.click
      expect(save.text_content).to eq('Saved')
      expect(page.frame_locator('iframe').get_by_text('Save').count).to eq(1)
      expect(page.frame_locator('iframe').first.get_by_text('Save').first.count).to eq(1)
      expect(page.locator('iframe').content_frame.locator(page.get_by_text('Save')).count).to eq(1)
      expect(page.locator('section[hidden]').hidden?).to be(true)
      page.locator('section[hidden]').wait_for(state: 'hidden')
      expect(page.query_selector_all('button').size).to eq(2)
      hidden = save.filter(visible: false)
      expect(hidden.count).to eq(1)
      expect(hidden.first.count).to eq(1)
      expect(hidden.describe('hidden save').first.count).to eq(1)

      page.set_content('<input type="file" hidden>')
      input = page.locator('input').filter(visible: false)
      Dir.mktmpdir do |dir|
        file = File.join(dir, 'file.txt')
        File.write(file, 'contents')
        input.set_input_files(file)
      end
      expect(input.evaluate('input => input.files[0].name')).to eq('file.txt')
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/library/browsercontext-pages.spec.ts
RSpec.describe 'browsercontext-pages' do
  it 'BC-089 should click in a page opened in the background' do
    with_context do |context|
      context.new_page
      context.new_page(background: true) do |page|
        page.set_content(%q{<button onclick="this.textContent = 'clicked'">click me</button>})
        button = page.get_by_role('button')
        button.click
        expect(button.text_content).to eq('clicked')
      end
    end
  end
end
