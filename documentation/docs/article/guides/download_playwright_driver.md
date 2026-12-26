---
sidebar_position: 1
---

# Install Playwright CLI

`playwright-ruby-client` doesn't include Playwright. Install Node.js and the compatible `playwright-core` npm package in advance, then pass its CLI path to `Playwright.create`.

The npm package version must match `Playwright::COMPATIBLE_PLAYWRIGHT_VERSION`. Using an unversioned `npx playwright` command can install an incompatible version.

:::note

Also the article [Playwright on Alpine Linux](./playwright_on_alpine_linux) would be helpful if you plan to

- Build a browser server/container like Selenium Grid
- Run automation scripts on Alpine Linux

:::

## Using `npm install`

```shell
$ export PLAYWRIGHT_CLI_VERSION=$(bundle exec ruby -e 'require "playwright/version"; puts Playwright::COMPATIBLE_PLAYWRIGHT_VERSION')
$ npm install "playwright-core@$PLAYWRIGHT_CLI_VERSION"
$ ./node_modules/.bin/playwright-core install
```

Then use the installed CLI when creating the Ruby client:

```ruby
Playwright.create(playwright_cli_executable_path: './node_modules/.bin/playwright-core') do |playwright|
  # ...
end
```

## Configuring the driver environment

Use `env:` on `Playwright.create` to configure the local Node.js driver. For example, to add a trusted certificate authority for the driver's HTTPS connections:

```ruby
Playwright.create(
  playwright_cli_executable_path: './node_modules/.bin/playwright-core',
  env: { 'NODE_EXTRA_CA_CERTS' => '/path/to/ca.pem' }
) do |playwright|
  # ...
end
```

The driver inherits the Ruby process's environment by default. Entries in `env:` add or override variables in the driver's environment, and a `nil` value removes an inherited variable. The Ruby process keeps its own `ENV`. Browsers and other child processes started by the driver may inherit these variables.

Supply `env:` from trusted application configuration. Environment variables such as `NODE_OPTIONS` can change which code the driver loads at startup. If users can configure driver settings, allow only the keys and values needed for that feature.
