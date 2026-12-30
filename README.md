# Computer Use Pro

CUP is an experimental macOS computer-use plugin. Its controller tracks task revisions, rejects stale actions and blocks uncertain retries. This repository contains the plugin, a host adapter and synthetic evaluations. It does not ship a desktop application.

The [LeapAshore macOS client](https://github.com/MortyYJT/LeapAshore/tree/main/macos/LeapAshore) lives in the product repository alongside the Web app and API. The released client does not load this plugin.

## Run the offline tests

Use Node.js 22 or later and Python 3.10+ on macOS or Linux. The controller tests require no account, model, microphone or desktop permissions.

```sh
npm ci
npm test
python3 -B -m unittest discover -s tests -p 'test_*.py'
./node_modules/.bin/playwright-core install chromium --only-shell
npm run bench -- 1 .local/ci
node bench/verify.js .local/ci --controller-only
```

Each browser round uses 31 scenarios and two layouts. Some scenarios require a stop. The verifier checks the source digest, event order, individual outcomes and aggregate counts. This is a synthetic controller test, not a desktop task success rate.

## Repository

- [Core](src/) and [tests](tests/) cover action checks, task revisions, form state and usage accounting.
- [Adapters](adapters/) contains the LeapAshore sandbox integration. Its application records and permission protocol belong to a test harness.
- [Runtime](runtime/) contains an optional MiniSkydive experiment and a macOS Vision helper. The experiment observes a headless page, selects one of two targets and uses scripted form filling. It cannot take arbitrary instructions or operate the user's desktop.
- [Evaluation notes](docs/验证计划.md) separate proposed scenarios from measured results. [Current handoff](docs/交接-2026-12-30-LeapAshore.md) explains the repository split.

The optional protocol and MiniSkydive suites need a LeapAshore API environment, Docker, model assets and an Apple Silicon Mac. See the [integration guide](docs/LeapAshore-本机委托.md). They never run against production data. The old Hermes experiments and native demo are only in Git history.

## License

Original code is licensed under MIT. [MiniSkydive](https://github.com/MiG-NJU/MiniSkydive/tree/f64c0325d63e551028caa061f39ce9ee43fbe7ef) is an optional external dependency under Apache-2.0. No upstream runtime checkout, model weights, school documents, credentials or Mac app binaries are distributed here. External data and model licenses apply separately.
