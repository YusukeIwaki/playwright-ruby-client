# Rules for issues and pull requests in playwright-ruby-client

[hisho](https://github.com/YusukeIwaki/hisho) does a first-pass check of new issues and pull requests here.
It applies the general [AI policy](https://github.com/YusukeIwaki/hisho/blob/main/AI_POLICY.md) and, on top of it, the rules below.

This gem is a faithful port of the upstream Node.js Playwright client. Staying close to upstream matters more here than local improvements.

- Behaviour, options, APIs and tests that upstream does not have are very rarely accepted, however reasonable they look.
- A good report shows a difference from upstream: "this works in Node.js Playwright and behaves differently in the Ruby client", with the upstream version and, where possible, the upstream code or test it corresponds to.
- Problems that only exist because of the Ruby side (threads, encodings, Ruby versions, the transport to the driver) are in scope, as long as the reporter met them in real use and can show how.
- Small improvements are welcome even without a story behind them, including fixes to flaky specs and CI housekeeping: things the maintainer simply has not got round to.
- Small is about what a change can break, not about how many lines it has. A change is small when it leaves alone what people using the gem run, or changes it in a way anyone can check at a glance. A few lines that change how the driver is started, how messages are sent or how threads are handled are not small. A long change that only adds documentation or ports upstream specs can be.
- A change that is not small in that sense needs more, whatever it is about, specs and CI included. One of these two is enough:
  - It ports something upstream already has, and the issue it comes from shows that the author is following upstream faithfully. Nobody asks how such a port has done in a real project, and it does not have to be complete: gaps can be filled in later.
  - It comes out of use in a real project, and the author can say how it has held up there.
- Version upgrades to follow a new Playwright release are done by the maintainer.
