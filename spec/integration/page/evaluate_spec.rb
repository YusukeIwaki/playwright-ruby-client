require 'spec_helper'
# https://github.com/microsoft/playwright/blob/main/tests/page/page-evaluate.spec.ts

RSpec.describe 'Page#evaluate' do
  it 'should transfer arrays' do
    with_page do |page|
      result = page.evaluate('a => a', arg: [1, 2, 3])
      expect(result).to eq([1, 2, 3])
    end
  end

  it 'should transfer arrays as arrays, not objects' do
    with_page do |page|
      result = page.evaluate('a => Array.isArray(a)', arg: [1, 2, 3])
      expect(result).to eq(true)
    end
  end

  it 'should transfer typed arrays' do
    with_page do |page|
      typed_arrays_str = <<~JAVASCRIPT
      new Int8Array([1, 2, 3])
      new Uint8Array([1, 2, 3])
      new Uint8ClampedArray([1, 2, 3])
      new Int16Array([1, 2, 3])
      new Uint16Array([1, 2, 3])
      new Int32Array([1, 2, 3])
      new Uint32Array([1, 2, 3])
      new Float32Array([1.1, 2.2, 3.3])
      new Float64Array([1.1, 2.2, 3.3])
      new BigInt64Array([1n, 2n, 3n])
      new BigUint64Array([1n, 2n, 3n])
      JAVASCRIPT
      typed_arrays_str = typed_arrays_str.strip.split("\n")

      typed_arrays = page.evaluate(<<~JAVASCRIPT)
      () => ([
        new Int8Array([1, 2, 3]),
        new Uint8Array([1, 2, 3]),
        new Uint8ClampedArray([1, 2, 3]),
        new Int16Array([1, 2, 3]),
        new Uint16Array([1, 2, 3]),
        new Int32Array([1, 2, 3]),
        new Uint32Array([1, 2, 3]),
        new Float32Array([1.1, 2.2, 3.3]),
        new Float64Array([1.1, 2.2, 3.3]),
        new BigInt64Array([1n, 2n, 3n]),
        new BigUint64Array([1n, 2n, 3n])
      ])
      JAVASCRIPT

      typed_arrays.zip(typed_arrays_str).each do |typed_array, typed_array_str|
        expect(page.evaluate("() => #{typed_array_str}")).to eq(typed_array)
      end
    end
  end

  it 'should transfer bigint' do
    with_page do |page|
      expect(page.evaluate('() => 42n')).to eq(42)
      expect(page.evaluate('(a) => a', arg: 9007199254740991)).to eq(9007199254740991)
      expect(page.evaluate('(a) => a', arg: 9007199254740992)).to eq(9007199254740992)
    end
  end

  it 'EV-047 should return undefined for non-serializable objects' do
    with_page do |page|
      expect(page.evaluate('() => function() {}')).to be_nil
      expect(page.evaluate('() => [function() {}, 1]')).to eq([nil, 1])
      expect(page.evaluate('() => ({ f: function() {}, n: 1 })')).to eq('f' => nil, 'n' => 1)
    end
  end

  it 'should alias Window, Document and Node' do
    with_page do |page|
      expect(page.evaluate('() => window')).to eq('ref: <Window>')
      expect(page.evaluate('() => document')).to eq('ref: <Document>')
      expect(page.evaluate('() => document.body')).to eq('ref: <Node>')
    end
  end

  it 'should serialize circular object' do
    with_page do |page|
      a = {}
      a['b'] = a
      result = page.evaluate('(x) => x', arg: a)
      expect(result['b']).to eq(result)
    end
  end

  it 'should work for circular object' do
    with_page do |page|
      result = page.evaluate <<~JAVASCRIPT
      () => {
        const a = {};
        a.b = a;
        return a;
      };
      JAVASCRIPT
      expect(result['b']).to eq(result)
    end
  end

  it 'should evaluate exception' do
    with_page do |page|
      err = page.evaluate(<<~JAVASCRIPT)
        () => {
          function innerFunction() {
            const e = new Error('error message');
            e.name = 'foobar';
            return e;
          }
          return innerFunction();
        }
      JAVASCRIPT

      expect(err).to be_a(Playwright::Error)
      expect(err.message).to eq('error message')
      expect(err.name).to eq('foobar')
      expect(err.stack.join("\n")).to include('innerFunction')
    end
  end

  it 'should pass exception argument' do
    with_page do |page|
      err = page.evaluate(<<~JAVASCRIPT)
        () => {
          function innerFunction() {
            const e = new Error('error message');
            e.name = 'foobar';
            return e;
          }
          return innerFunction();
        }
      JAVASCRIPT

      js = <<~JAVASCRIPT
        e => {
          return { message: e.message, name: e.name, stack: e.stack };
        }
      JAVASCRIPT
      received = page.evaluate(js, arg: err)

      expect(received['message']).to eq('error message')
      expect(received['name']).to eq('foobar')
      expect(received['stack']).to include('innerFunction')
    end
  end

  it 'should evaluate date' do
    with_page do |page|
      result = page.evaluate('() => new Date("2017-09-26T00:00:00.000Z")')
      expect(result).to be_a(Time)
      expect(result).to eq(Time.parse('2017-09-26 00:00:00 UTC'))
    end
  end

  it 'should jsonValue() date' do
    with_page do |page|
      result_handle = page.evaluate_handle('() => new Date("2017-09-26T00:00:00.000Z")')
      date = result_handle.json_value
      expect(date).to be_a(Time)
      expect(date).to eq(Time.parse('2017-09-26 00:00:00 UTC'))
    end
  end

  it 'should evaluate url' do
    with_page do |page|
      result = page.evaluate("() => ({ url: new URL('https://example.com') })")
      expect(result['url']).to be_a(URI)
      expect(result['url']).to eq(URI('https://example.com'))
    end
  end

  it 'should roundtrip url' do
    with_page do |page|
      url = URI('https://example.com/search?q=123')
      result = page.evaluate('url => url', arg: url)
      expect(result).to eq(url)
    end
  end

  it 'should jsonValue() url' do
    with_page do |page|
      result_handle = page.evaluate_handle("() => ({ url: new URL('https://example.com/search?q=123') })")
      result = result_handle.json_value
      expect(result['url']).to be_a(URI)
      expect(result['url']).to eq(URI('https://example.com/search?q=123'))
    end
  end

  it 'should not use toJSON when evaluating' do
    with_page do |page|
      result = page.evaluate("() => ({ toJSON: () => 'string', data: 'data' })")
      expect(result['data']).to eq('data')
      expect(result['toJSON']).to eq({})
    end
  end
end

# https://github.com/microsoft/playwright/blob/main/tests/page/page-evaluate.spec.ts
RSpec.describe 'page-evaluate' do
  it 'EV-138 should pass a deeply nested argument' do
    argument = 100.times.reduce(0) { |value, _| { children: [value] } }
    expected = '{"children":[' * 100 + '0' + ']}' * 100
    with_page do |page|
      expect(page.evaluate('value => JSON.stringify(value)', arg: argument)).to eq(expected)
    end
  end

  it 'EV-049 should throw for too deep reference chain 2' do
    skip 'Chromium-only limitation' unless chromium?
    with_page do |page|
      expect {
        page.evaluate(<<~JS, arg: 400)
          depth => {
            let node = {};
            for (let i = 0; i < depth; i++)
              node = { child: node };
            return node;
          }
        JS
      }.to raise_error(/Cannot serialize result: object reference chain is too long/)
    end
  end
end
