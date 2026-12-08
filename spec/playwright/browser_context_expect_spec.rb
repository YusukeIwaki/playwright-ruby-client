require 'spec_helper'

RSpec.describe Playwright::ChannelOwners::BrowserContext do
  let(:context) do
    described_class.allocate.tap do |ctx|
      # Same signature as the real #expect_event, which accepts keywords only.
      ctx.define_singleton_method(:expect_event) do |event, predicate: nil, timeout: nil, &block|
        [event, predicate, timeout]
      end
    end
  end

  describe '#expect_page' do
    it 'forwards predicate and timeout to #expect_event as keywords' do
      expect(context.expect_page(timeout: 4000) {}).to eq([Playwright::Events::BrowserContext::Page, nil, 4000])
    end
  end

  describe '#expect_console_message' do
    it 'forwards predicate and timeout to #expect_event as keywords' do
      expect(context.expect_console_message(timeout: 4000) {}).to eq([Playwright::Events::BrowserContext::Console, nil, 4000])
    end
  end
end
