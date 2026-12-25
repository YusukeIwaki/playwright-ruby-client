require 'spec_helper'

RSpec.describe 'Browser' do
  it 'should return browserType' do
    expect(browser.browser_type).to eq(browser_type)
  end

  # https://github.com/microsoft/playwright/blob/v1.60.0/tests/library/browser.spec.ts
  it 'should fire context event on newContext' do
    events = []
    browser.on('context', ->(context) { events << context })
    context = browser.new_context
    expect(events).to eq([context])
    context.close
  end

  it 'should release closed contexts' do
    children = browser.instance_variable_get(:@impl).instance_variable_get(:@objects)
    browser.new_context.close
    expect { 3.times { browser.new_context.close } }.not_to change { children.size }
  end
end
