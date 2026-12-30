# Rules for issues and pull requests in playwright-ruby-client

[hisho](https://github.com/YusukeIwaki/hisho) does a first-pass check of new issues and pull requests here.
It applies the general [AI policy](https://github.com/YusukeIwaki/hisho/blob/main/AI_POLICY.md) and, on top of it, the rules below.

This gem is a faithful port of the upstream Node.js Playwright client. Staying close to upstream matters more here than local improvements.

- Behaviour, options, APIs and tests that upstream does not have are very rarely accepted, however reasonable they look.
- A good report shows a difference from upstream: "this works in Node.js Playwright and behaves differently in the Ruby client", with the upstream version and, where possible, the upstream code or test it corresponds to.
- Problems that only exist because of the Ruby side (threads, encodings, Ruby versions, the transport to the driver) are in scope, as long as the reporter met them in real use and can show how.
- Small improvements are welcome even without a story behind them, including fixes to flaky specs and CI housekeeping: things the maintainer would do if he had remembered to.
- A change that touches a lot of code is different. It is only taken when it comes out of use in a real project and the author can say how it has held up there. This applies to every kind of change, not only to specs and CI.
- Version upgrades to follow a new Playwright release are done by the maintainer.
